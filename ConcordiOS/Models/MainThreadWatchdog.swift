import Foundation

// MARK: - Main-thread watchdog (v0.2.102, CPU sampling v0.2.103, stack sampling v0.2.169)
//
// The DNS sheet freeze (v0.2.99-v0.2.101) was diagnosed from code
// alone three times and the diagnosis was wrong three times — and
// the user cannot produce a hang report / sysdiagnose, so the app
// now watches its own main thread. A background thread pings the
// main queue every 0.5s; if the main thread does not run the ping
// within ~2s, the stall is recorded (timestamp + the last noted
// user action) in UserDefaults and surfaced in the log export, so
// a future freeze leaves exact evidence: when it stalled and what
// the user last did.
//
// v0.2.103: the stall line also carries the main thread's CPU %
// over the stall window, sampled via thread_info /
// THREAD_BASIC_INFO on the main thread's Mach port (captured in
// start()). That settles spin vs block on the next occurrence: a
// layout/state feedback loop spins at ~100% of one core, while a
// deadlock/semaphore block sits at ~0%.
//
// v0.2.169: the stall line ALSO carries the main thread's call
// stack, sampled at the moment the stall is detected. The 168
// VPN-start freeze (19:27:50, CPU 0%) proved the watchdog's
// original limit: it could time a block and rule out a spin, but
// it could not name the call that parked the thread — and static
// auditing of the start path found no provable sync block (the
// five coreQueue.sync sites were excluded by experiment, the
// On-Demand read-back loop had zero log hits). Sampling uses the
// same Mach port: the background thread suspends the (already
// unresponsive) main thread, reads its PC and link register
// with thread_get_state, and resolves both addresses to
// image+offset with dladdr. (The frame-pointer walk was
// dropped: the vm_read_overwrite it needed is not importable
// in Swift, and PC + LR already name the stuck call and its
// caller.) The suspend window is a single state read, always
// paired with a resume (defer), and every Mach call
// is checked — a failed sample just leaves the stall line
// without a stack, never a crash. The stack is stored under its
// own key (latest stall only) and appended to the same export
// section as the stall lines.
//
// v0.2.170: the stack goes deeper, and the LR is PAC-stripped.
// 169's stack had two frames, both in libswiftCore, and the LR
// was an unstripped arm64e PAC pointer (0xe3e1d0192f373a8) that
// dladdr resolved to garbage — it could not name the stuck
// call. The frame-pointer walk needs vm_read_overwrite and
// the strip needs ptrauth_strip, neither of which Swift can
// call, so both live in a small C helper
// (Models/MainThreadStackWalk.c, via the bridging header).
// The walk returns up to 8 PAC-stripped return addresses;
// the first is the current frame's LR (= __lr, stripped).
// (171: 170's strip never actually worked — see below.)
//
// v0.2.171: the strip is manual masking, not ptrauth_strip.
// 170's strip was a no-op in the shipped binary: the app
// builds for arm64, not arm64e, and on an arm64 target the
// builtin compiles to an identity function, so the 170 log's
// #1 LR (0x423489819d6994c8) still carried its full PAC
// signature and the frame-pointer walk died after one frame.
// Building the app as arm64e instead is not an option: the
// Rust staticlibs are built for aarch64-apple-ios (arm64)
// and the linker refuses arm64 objects in an arm64e binary,
// and Rust has no stable aarch64e-apple-ios target. So the C
// helper now masks the pointer to the 39-bit iOS user-space
// address (0x0000007FFFFFFFFF) — the PAC lives above it —
// which is a no-op on pointers that were never signed. The
// two observed LRs verify on the host: 0xe3e1d0192f373a8 ->
// 0x192f373a8 and 0x423489819d6994c8 -> 0x19d6994c8, both in
// the dyld shared cache (0x180000000+). Also new in 171: the
// stall sample now includes the other threads' stacks — the
// main thread is usually the one WAITING on a lock, and the
// thread HOLDING it is another thread entirely. Each other
// thread is suspended only while its own state is read (PC +
// up to 3 walked LRs), capped at 128 threads (v0.2.172: 16 was
// too small — the 171 log showed 16 sampled plus "(more threads
// not sampled)"), and the export labels each thread's stack separately.
// Also new in 170: a ~250 ms "jank line" tier — the 0.27–1.45 s
// freezes in the 169 video are all below the 2 s stall
// threshold, so the stall lines never see the bulk of the
// jank — in its own 16-line buffer, so jank lines can never
// push stall lines out of their 32-line buffer. And the ping
// loop runs at .utility instead of .background: two stall
// lines showed detection delays of 14 s and 71 s, meaning the
// background-QoS thread itself was starved.

enum MainThreadWatchdog {
    private static let storageKey = "concord.mainThreadWatchdog"
    /// Latest sampled stack, one per stall (overwritten each
    /// time); the stall lines above keep the history, this key
    /// keeps the one stack that belongs to the newest stall.
    private static let stackStorageKey = "concord.mainThreadWatchdog.stack"
    private static let maxLines = 32
    /// Jank lines (v0.2.170): pongs slower than ~250 ms, in
    /// their own buffer so they can never push stall lines
    /// out of the 32-line buffer above.
    private static let jankStorageKey = "concord.mainThreadWatchdog.jank"
    private static let maxJankLines = 16
    /// Ping interval, stall threshold, and jank threshold.
    private static let pingInterval: TimeInterval = 0.5
    private static let stallThreshold: TimeInterval = 2.0
    private static let jankThreshold: TimeInterval = 0.25

    /// Mutable state, guarded by its own lock: the ping loop runs
    /// on a background thread while start / noteAction run on the
    /// main thread. @unchecked Sendable because every access goes
    /// through the lock — no DispatchSemaphore anywhere (the app
    /// has none; this keeps the Swift 6 Sendable story simple).
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var started = false
        var lastAction: String?
        var lastActionAt: Date?
        var pingPending = false
        var pingSentAt = Date()
        /// The main thread's Mach port, captured in start() (see
        /// there). The ping loop samples its CPU time from the
        /// background thread — never via the main queue, so
        /// sampling still works while the main thread is stuck.
        var mainThread: thread_t?
        /// v0.2.174 (D2): the main thread's stable kernel
        /// thread_id (THREAD_IDENTIFIER_INFO via the C helper) —
        /// the key that names it in a per-thread CPU snapshot.
        /// Port names are re-allocated by task_threads on every
        /// call and cannot be matched across snapshots.
        var mainThreadID: UInt64?
        /// v0.2.174 (D1): sampling-stage markers. The sampler
        /// records each stage as it passes it (suspend return,
        /// get_state return, walk steps) so a hung sample still
        /// says where it died; the rescue thread reads these
        /// under the same lock.
        var sampleStage: String = ""
        var sampleStageLines: [String] = []
        var sampleAborted = false
    }
    private static let state = State()

    /// Starts the background ping loop. Idempotent; call once from
    /// the app entry point (main thread).
    static func start() {
        state.lock.lock()
        defer { state.lock.unlock() }
        guard !state.started else { return }
        state.started = true
        // v0.2.103: keep the main thread's Mach port so the ping
        // loop can sample its CPU time (thread_info /
        // THREAD_BASIC_INFO) without ever touching the main queue.
        // mach_thread_self() returns a send right to the CALLING
        // thread, so this capture must run on the main thread;
        // the fallback covers a non-main caller by capturing
        // asynchronously instead (sampling is then unavailable
        // until the capture lands). The main thread lives for the
        // whole process, so the port stays valid for the app's
        // lifetime and needs no deallocation.
        if Thread.isMainThread {
            state.mainThread = mach_thread_self()
            // v0.2.174 (D2): stable identity for the CPU
            // snapshot — see the State comment.
            if let main = state.mainThread {
                let id = concord_thread_identifier(main)
                if id != 0 { state.mainThreadID = id }
            }
        } else {
            DispatchQueue.main.async {
                state.lock.lock()
                state.mainThread = mach_thread_self()
                if let main = state.mainThread {
                    let id = concord_thread_identifier(main)
                    if id != 0 { state.mainThreadID = id }
                }
                state.lock.unlock()
            }
        }
        // v0.2.170: .utility, not .background — two stall lines
        // showed detection delays of 14 s and 71 s, i.e. the
        // background-QoS ping thread itself was starved.
        DispatchQueue.global(qos: .utility).async {
            pingLoop()
        }
    }

    /// Notes a user action for the next stall line. Call from
    /// main-thread UI code only.
    static func noteAction(_ action: String) {
        state.lock.lock()
        defer { state.lock.unlock() }
        state.lastAction = action
        state.lastActionAt = Date()
    }

    private static func lastActionDescription() -> String {
        state.lock.lock()
        defer { state.lock.unlock() }
        guard let action = state.lastAction else { return "—" }
        return "\(action) at \(timeString(state.lastActionAt ?? Date()))"
    }

    /// Sends a ping, waits for the pong, and records a stall when
    /// the main thread does not answer within the threshold. One
    /// freeze yields one stall line (the loop waits for the pong
    /// before resuming), plus a recovery line when the main thread
    /// comes back.
    private static func pingLoop() {
        while true {
            // v0.2.172: foreground guard — when the app is
            // backgrounded the process can be suspended for
            // minutes; a ping sent then would "stall" for the
            // whole suspension and record a bogus ~95 s jank
            // line on return (00:17:48 on 171: ping sent
            // 00:16:13, process suspended, not a freeze). Do not
            // send pings while backgrounded, and abandon any
            // ping already in flight (see `abandoned` below).
            if !TunnelManager.shared.isAppForeground {
                state.lock.lock()
                state.pingPending = false
                state.lock.unlock()
                Thread.sleep(forTimeInterval: pingInterval)
                continue
            }
            // v0.2.178 (R1): the baselines are taken BEFORE
            // sentAt is captured. The CPU snapshot now waits up
            // to 2 s on a timeout (see snapshotThreadCpu), and a
            // slow snapshot must not eat into the stall window —
            // otherwise the ping would look 2 s late the moment
            // it is dispatched and record a false stall. The
            // baselines sit ~ms before sentAt, so the CPU%
            // denominators are unaffected.
            // v0.2.103: baseline main-thread CPU time just before
            // the ping goes out, so the stall line can report how
            // much CPU the main thread burned while it was
            // unresponsive — a spin (layout/state feedback loop)
            // shows ~100% of one core over the stall window, a
            // block (deadlock/semaphore) shows ~0%.
            let cpuBefore = mainThreadCpuSeconds()
            // v0.2.174 (D2): same moment, all threads — the
            // baseline the stall-time snapshot is diffed
            // against, so the stall line can name the thread
            // that is actually burning CPU.
            let cpuBaseline = snapshotThreadCpu()
            let sentAt = Date()
            state.lock.lock()
            state.pingPending = true
            state.pingSentAt = sentAt
            state.lock.unlock()
            DispatchQueue.main.async {
                state.lock.lock()
                state.pingPending = false
                state.lock.unlock()
            }
            var stalled = false
            var abandoned = false
            while true {
                Thread.sleep(forTimeInterval: 0.1)
                // v0.2.172: backgrounded mid-ping — abandon it
                // (see the loop-head guard): the delay from here
                // is suspension, not a stall, and must not be
                // recorded as either a stall or a jank line.
                if !TunnelManager.shared.isAppForeground {
                    abandoned = true
                    break
                }
                state.lock.lock()
                let pending = state.pingPending
                let sent = state.pingSentAt
                state.lock.unlock()
                if !pending { break }
                if Date().timeIntervalSince(sent) > stallThreshold {
                    stalled = true
                    break
                }
            }
            if abandoned {
                state.lock.lock()
                state.pingPending = false
                state.lock.unlock()
                Thread.sleep(forTimeInterval: pingInterval)
                continue
            }
            if stalled {
                // v0.2.172: record the stall line FIRST, then
                // sample the stack. Twice (170, and 00:14:41 on
                // 171) the stack landed in UserDefaults but the
                // line did not — the process was killed between
                // the two writes, and a stack without its line
                // is orphaned (no stall timestamp / CPU %). The
                // line-building calls (lastActionDescription,
                // cpuDescription) take state.lock, but that is
                // safe here: the main thread is NOT suspended
                // yet, so if it is parked in noteAction holding
                // the lock it releases it in microseconds. The
                // sample below takes the lock only briefly to
                // read the main-thread port, BEFORE suspending
                // (see sampleMainThreadStack) — the lock is never
                // taken while the main thread is suspended.
                record("main thread stalled >\(Int(stallThreshold))s (ping sent \(timeString(sentAt)); last action: \(lastActionDescription()); \(cpuDescription(cpuBefore: cpuBefore, since: sentAt)))")
                // v0.2.178 (R1): the main stack is sampled and
                // recorded FIRST, before the D2 CPU snapshot.
                // On 177 the flow died inside the snapshot
                // (task_threads, no timeout, no stage marker)
                // and never reached the sampler, so the stall
                // left no stack at all. The CPU snapshot now
                // runs last and has its own 2 s timeout — if it
                // hangs, only the CPU line is lost. Sampling
                // first is safe for the CPU numbers: they are
                // cumulative counters, so a suspend in between
                // only pauses accumulation, and the wall
                // denominator is measured when the description
                // is built.
                if let stack = sampleMainThreadStack(pingSentAt: sentAt) {
                    recordStack(stack)
                }
                state.lock.lock()
                let mainPort = state.mainThread
                state.lock.unlock()
                if let mainPort,
                   let other = sampleOtherThreadStacks(excluding: mainPort) {
                    appendStack(other.joined(separator: "\n"))
                }
                // v0.2.174 (D2): which thread is burning CPU.
                // Runs last (see above); on a snapshot timeout
                // this records "snapshot hung" instead of the
                // CPU line.
                record(threadCpuDescription(baseline: cpuBaseline, sentAt: sentAt))
                while true {
                    Thread.sleep(forTimeInterval: 0.5)
                    state.lock.lock()
                    let pending = state.pingPending
                    state.lock.unlock()
                    if !pending { break }
                }
                record("main thread recovered at \(timeString(Date()))")
            } else {
                // v0.2.170: jank line — the pong came back, but
                // late. The 0.27–1.45 s freezes in the 169 video
                // are all below the 2 s stall threshold, so the
                // stall lines never see the bulk of the jank. A
                // pong slower than ~250 ms gets one line
                // (delay + last action); no suspend, no sampling.
                let delay = Date().timeIntervalSince(sentAt)
                if delay > jankThreshold {
                    recordJank("main thread jank \(Int(delay * 1000))ms (ping sent \(timeString(sentAt)); last action: \(lastActionDescription()))")
                }
            }
            Thread.sleep(forTimeInterval: pingInterval)
        }
    }

    /// Main-thread CPU time (user + system, seconds) via
    /// thread_info / THREAD_BASIC_INFO on the port captured in
    /// start(). Same withMemoryRebound idiom as the task_info
    /// call in DashboardView.readAppMemoryBytes — no extra import
    /// and no C helper needed: the Mach APIs come in through
    /// Foundation/Darwin. Nil when the port is not captured yet
    /// or thread_info fails, so callers report "n/a" instead of a
    /// bogus number.
    private static func mainThreadCpuSeconds() -> Double? {
        state.lock.lock()
        let thread = state.mainThread
        state.lock.unlock()
        guard let thread else { return nil }
        var info = thread_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_info(thread, thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let user = Double(info.user_time.seconds) + Double(info.user_time.microseconds) / 1_000_000
        let system = Double(info.system_time.seconds) + Double(info.system_time.microseconds) / 1_000_000
        return user + system
    }

    /// "main thread CPU 98% during stall" — the share of one core
    /// the main thread burned between the ping going out and the
    /// stall being detected. ~100% means it was spinning,
    /// ~0% means it was blocked. "main thread CPU n/a" when the
    /// port is not captured yet or a sample failed.
    private static func cpuDescription(cpuBefore: Double?, since sentAt: Date) -> String {
        guard let cpuBefore,
              let cpuNow = mainThreadCpuSeconds() else { return "main thread CPU n/a" }
        let wall = Date().timeIntervalSince(sentAt)
        guard wall > 0 else { return "main thread CPU n/a" }
        let percent = max(0, (cpuNow - cpuBefore) / wall * 100)
        return String(format: "main thread CPU %.0f%% during stall", percent)
    }

    // MARK: - Stack sampling (v0.2.169, deepened v0.2.170)

    /// Suspends the main thread, reads its PC and link register
    /// with thread_get_state plus the frame-pointer chain via
    /// the C helper, resolves every address to image+offset
    /// with dladdr, and resumes the thread. Called
    /// only from the ping loop after a stall is detected, with
    /// no lock held. Returns nil when the port is not captured
    /// or any Mach step fails — the caller then records the
    /// stall line without a stack. The suspend is brief (one
    /// state read plus a short frame-pointer walk, a few
    /// microseconds of reads) and always paired with a resume,
    /// so even a false-positive stall (app backgrounded) costs
    /// the main thread a sub-millisecond pause at most.
    ///
    /// v0.2.174 (D1): staged and self-rescuing, main thread
    /// ONLY — the other threads are sampled separately by the
    /// caller, AFTER this stack is recorded. The 172 export's
    /// two stalls left NO stack at all: the main stack and the
    /// other-thread stacks were built into ONE string and
    /// recorded together, so a hang anywhere in the chain lost
    /// both. Every stage is marked (suspend return, get_state
    /// return, walk steps — see setSampleStage) and included
    /// in the returned text, so a hung sample still says where
    /// it died. A rescue thread fires 5 s after sampling
    /// starts: if sampling has not finished by then it
    /// force-resumes the main thread and records the stuck
    /// stage, so the sampler can never leave the main thread
    /// suspended forever. The stage is set to "done" BEFORE
    /// the normal resume, so the rescue can only fire while
    /// the thread is actually suspended for sampling.
    /// v0.2.178: the rescue guards ONLY a hung sampler. It
    /// cannot rescue a main-thread deadlock — thread_resume
    /// just lets the thread keep waiting on its own lock —
    /// and on 177 it never fired at all, because the flow
    /// died in the CPU snapshot before reaching the sampler
    /// (R1 moves the stack sample ahead of the snapshot so
    /// the rescue at least gets a chance to fire).
    private static func sampleMainThreadStack(pingSentAt: Date) -> String? {
        state.lock.lock()
        let thread = state.mainThread
        state.lock.unlock()
        guard let thread else { return nil }
        state.lock.lock()
        state.sampleStage = "start"
        state.sampleStageLines = []
        state.sampleAborted = false
        state.lock.unlock()
        DispatchQueue.global(qos: .utility).async {
            Thread.sleep(forTimeInterval: 5)
            state.lock.lock()
            let stage = state.sampleStage
            let aborted = state.sampleAborted
            let main = state.mainThread
            state.lock.unlock()
            guard !aborted, stage != "done", let main else { return }
            // Re-check under the lock immediately before
            // acting — the normal path sets "done" before its
            // resume, so a sample that finished in the gap
            // above is not reported as a timeout.
            state.lock.lock()
            let stage2 = state.sampleStage
            let aborted2 = state.sampleAborted
            state.lock.unlock()
            guard !aborted2, stage2 != "done" else { return }
            thread_resume(main)
            state.lock.lock()
            state.sampleAborted = true
            state.sampleStage = "TIMEOUT at \(stage2)"
            state.sampleStageLines.append("TIMEOUT at \(stage2) after 5s — main thread force-resumed")
            state.lock.unlock()
            record("watchdog sampling timed out at stage \(stage2) after 5s — main thread force-resumed; sampled stack (if any) is partial")
        }
        let suspendKR = thread_suspend(thread)
        setSampleStage("suspend kr=\(suspendKR)")
        guard suspendKR == KERN_SUCCESS else { return nil }
        // No defer resume: the rescue thread may already have
        // resumed it — resume exactly once, and only when the
        // rescue did not (a second resume is a harmless Mach
        // no-op, but there is no reason to rely on that).
        var resumed = false
        func resumeOnce() {
            guard !resumed else { return }
            resumed = true
            state.lock.lock()
            let aborted = state.sampleAborted
            state.lock.unlock()
            if !aborted { thread_resume(thread) }
        }
        guard let stack = threadStackAddresses(thread) else {
            setSampleStage("get_state failed")
            resumeOnce()
            state.lock.lock()
            let aborted = state.sampleAborted
            state.lock.unlock()
            if !aborted { setSampleStage("done") }
            return nil
        }
        // The rescue may have fired mid-sample: return the
        // partial text (with the TIMEOUT marker) instead of a
        // stack read off a thread that is running again.
        state.lock.lock()
        let aborted = state.sampleAborted
        let stageLines = state.sampleStageLines
        state.lock.unlock()
        var lines: [String] = ["[\(timeString(Date()))] main-thread stack at stall (ping sent \(timeString(pingSentAt))):"]
        lines.append("  stages: \(stageLines.joined(separator: "; "))")
        // v0.2.172: the raw frame pointer and how far the walk
        // got (see threadStackAddresses).
        lines.append("  fp=0x\(String(stack.rawFP, radix: 16)) walked=\(stack.walkedSteps) frames")
        for (index, address) in stack.addresses.enumerated() {
            lines.append("  #\(index) \(symbolicated(address))")
        }
        if aborted {
            lines.append("  (sampling aborted by the 5s rescue — stack may be partial)")
        }
        resumeOnce()
        if !aborted { setSampleStage("done") }
        return lines.joined(separator: "\n")
    }

    /// v0.2.174 (D1): appends one sampling-stage marker
    /// (suspend return, get_state return, walk steps) to the
    /// current sample's stage list, and keeps the latest as
    /// `sampleStage` for the rescue thread. Lock-guarded; safe
    /// to call from the ping thread and from the sampler.
    private static func setSampleStage(_ stage: String) {
        state.lock.lock()
        state.sampleStage = stage
        state.sampleStageLines.append(stage)
        state.lock.unlock()
    }

    /// Samples the other threads' stacks at a stall (v0.2.171).
    /// The main thread is usually the one WAITING on a lock;
    /// the thread HOLDING it is another thread entirely, and
    /// the main-thread stack alone can never show it. Called
    /// from sampleMainThreadStack while the main thread is
    /// still suspended, so all stacks are from the same frozen
    /// moment. The C helper suspends each other thread only
    /// while its own state is read, caps the work at 16
    /// threads x 4 frames (PC + up to 3 walked LRs), and marks
    /// truncation with a trailing 0 record. Returns the
    /// formatted lines, or nil when nothing was sampled.
    private static func sampleOtherThreadStacks(excluding mainThread: thread_t) -> [String]? {
        // v0.2.174 (D1): back to 16. 172 raised this to 128
        // because the 171 log showed 16 sampled plus "(more
        // threads not sampled)" — but sampling 128 threads
        // (suspend + get_state + walk each) is slow and raises
        // the odds of the sampler itself hanging mid-sample,
        // which is exactly the failure that left the 172 stalls
        // stackless. The lock holder is among the first threads
        // in practice; the trailing-0 sentinel still reports
        // when the cap truncates.
        let maxThreads = 16
        let maxFrames = 4
        // Per thread the C helper writes [count, pc, lr...]:
        // at most 1 + 1 + 4 values; +1 for the truncation
        // sentinel.
        let capacity = maxThreads * (1 + 1 + maxFrames) + 1
        var buffer = [UInt64](repeating: 0, count: capacity)
        let written = buffer.withUnsafeMutableBufferPointer { ptr -> Int32 in
            guard let base = ptr.baseAddress else { return 0 }
            return concord_sample_other_threads(mach_task_self_, mainThread, base, Int32(capacity), Int32(maxThreads), Int32(maxFrames))
        }
        guard written > 0 else { return nil }
        let values = Array(buffer.prefix(Int(written)))
        var lines: [String] = ["  other threads at stall:"]
        var index = 0
        var threadNumber = 0
        while index < values.count {
            let rawCount = values[index]
            // A real record starts with a count in 1...5
            // (PC + up to 4 LRs); 0 is the truncation
            // sentinel; anything else is not a record.
            guard rawCount <= UInt64(maxFrames + 1) else { break }
            let count = Int(rawCount)
            if count == 0 {
                lines.append("  (more threads not sampled)")
                break
            }
            // The record occupies values[index ... index+count]
            // (the count itself plus that many addresses).
            guard index + count < values.count else { break }
            threadNumber += 1
            lines.append("  -- thread #\(threadNumber):")
            for frame in 0..<count {
                lines.append("    #\(frame) \(symbolicated(values[index + 1 + frame]))")
            }
            index += 1 + count
        }
        guard threadNumber > 0 else { return nil }
        // v0.2.174 (D1): the sampled count is itself a stage
        // marker — the export shows how far the other-thread
        // pass got before it returned.
        lines[0] = "  other threads at stall: \(threadNumber) sampled"
        return lines
    }

    /// The main thread's PC and link register, straight out of
    /// the thread state, plus the frame-pointer chain walked by
    /// the C helper (v0.2.170). arm64: __pc is the stuck
    /// instruction, __lr is its caller; the walk (x29 chain)
    /// returns the deeper return addresses, current frame first.
    /// x86_64 has no link register in the state, so only __rip
    /// plus the walk (rbp chain) is reported. The thread must
    /// already be suspended by the caller.
    /// Returns the stuck addresses plus the raw frame pointer
    /// and how far the walk got (v0.2.172): when the walk dies
    /// after 1 frame the fp tells whether a chain was even there
    /// (0 = no frame pointer kept by the stuck frame — Swift's
    /// optimiser often omits it).
    private static func threadStackAddresses(_ thread: thread_t) -> (addresses: [UInt64], rawFP: UInt64, walkedSteps: Int)? {
#if arch(arm64)
        var tstate = arm_thread_state64_t()
        var count = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &tstate) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_get_state(thread, thread_state_flavor_t(ARM_THREAD_STATE64), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        // v0.2.174 (D1): stage marker for the rescue thread.
        setSampleStage("get_state kr=0")
        var addresses: [UInt64] = [tstate.__pc]
        // v0.2.170: the C helper walks the frame-pointer chain
        // (Swift cannot call vm_read_overwrite) and strips
        // the PAC from every LR (v0.2.171: by manual masking,
        // not ptrauth_strip — the builtin is a no-op on the
        // arm64 target). The walk's first address is the
        // current frame's LR — the same value as __lr, already
        // stripped. When the walk finds nothing (no frame
        // pointer, unreadable stack), fall back to the 169
        // behaviour: [PC, LR], with the LR stripped in C
        // first — 169's unstripped LR dladdr'd to garbage
        // (0xe3e1d0192f373a8 → +0xe3e1d00003c33a8).
        var walkedSteps = 0
        if let walked = walkFramePointers(fp: tstate.__fp, maxFrames: 8), !walked.isEmpty {
            addresses.append(contentsOf: walked)
            walkedSteps = walked.count
        } else if tstate.__lr != 0 {
            addresses.append(concord_ptrauth_strip_lr(tstate.__lr))
        }
        // v0.2.174 (D1): stage marker for the rescue thread.
        setSampleStage("walk walked=\(walkedSteps)")
        return (addresses, tstate.__fp, walkedSteps)
#elseif arch(x86_64)
        var tstate = x86_thread_state64_t()
        var count = mach_msg_type_number_t(MemoryLayout<x86_thread_state64_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &tstate) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_get_state(thread, thread_state_flavor_t(x86_THREAD_STATE64), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        // v0.2.174 (D1): stage marker for the rescue thread.
        setSampleStage("get_state kr=0")
        var addresses: [UInt64] = [tstate.__rip]
        var walkedSteps = 0
        if let walked = walkFramePointers(fp: tstate.__rbp, maxFrames: 8) {
            addresses.append(contentsOf: walked)
            walkedSteps = walked.count
        }
        // v0.2.174 (D1): stage marker for the rescue thread.
        setSampleStage("walk walked=\(walkedSteps)")
        return (addresses, tstate.__rbp, walkedSteps)
#else
        return nil
#endif
    }

    /// Walks the suspended thread's frame-pointer chain through
    /// the C helper (v0.2.170). Returns the PAC-stripped return
    /// addresses, current frame first, up to maxFrames; nil when
    /// the walk finds nothing. The task port is mach_task_self_()
    /// (same process, so the C helper can read the stack with
    /// vm_read_overwrite); one send right per stall is the
    /// same pattern PacketTunnelProvider already uses per
    /// diagnostics write.
    private static func walkFramePointers(fp: UInt64, maxFrames: Int) -> [UInt64]? {
        guard fp != 0 else { return nil }
        var buffer = [UInt64](repeating: 0, count: maxFrames)
        let count = buffer.withUnsafeMutableBufferPointer { ptr -> Int32 in
            guard let base = ptr.baseAddress else { return 0 }
            return concord_stack_walk_fp(mach_task_self_, fp, base, Int32(maxFrames))
        }
        guard count > 0 else { return nil }
        return Array(buffer.prefix(Int(count)))
    }

    /// "0x1a2b3c4 FlClash+0x12345 (symbol+0x10)" — the image
    /// name plus the offset from the image base is the
    /// authoritative part (it can be symbolicated later against
    /// the build's dSYM); the dladdr symbol name is a bonus that
    /// may be absent or approximate on a stripped release binary.
    private static func symbolicated(_ address: UInt64) -> String {
        let hex = String(format: "0x%llx", address)
        guard address != 0 else { return "\(hex) (null)" }
        var info = Dl_info()
        guard dladdr(UnsafeRawPointer(bitPattern: UInt(address)), &info) != 0,
              let fname = info.dli_fname,
              let fbase = info.dli_fbase else {
            return hex
        }
        let image = String(cString: fname).split(separator: "/").last.map(String.init) ?? String(cString: fname)
        let offset = address - UInt64(UInt(bitPattern: fbase))
        var text = "\(hex) \(image)+0x\(String(offset, radix: 16))"
        if let sname = info.dli_sname,
           let saddr = info.dli_saddr {
            let symbol = String(cString: sname)
            let symbolOffset = address - UInt64(UInt(bitPattern: saddr))
            text += " (\(symbol)+0x\(String(symbolOffset, radix: 16)))"
        }
        return text
    }

    /// Appends one timestamped line (last maxLines kept), same pattern
    /// as ZombieProbeDiagnostics.
    private static func record(_ line: String) {
        var lines = UserDefaults.standard.string(forKey: storageKey)
            .map { $0.split(separator: "\n").map(String.init) } ?? []
        lines.append("[\(timeString(Date()))] \(line)")
        if lines.count > maxLines {
            lines.removeFirst(lines.count - maxLines)
        }
        UserDefaults.standard.set(lines.joined(separator: "\n"), forKey: storageKey)
    }

    /// Appends one jank line (last maxJankLines kept), same
    /// pattern as record() but its own key — jank lines can
    /// never push stall lines out of their buffer.
    private static func recordJank(_ line: String) {
        var lines = UserDefaults.standard.string(forKey: jankStorageKey)
            .map { $0.split(separator: "\n").map(String.init) } ?? []
        lines.append("[\(timeString(Date()))] \(line)")
        if lines.count > maxJankLines {
            lines.removeFirst(lines.count - maxJankLines)
        }
        UserDefaults.standard.set(lines.joined(separator: "\n"), forKey: jankStorageKey)
    }

    /// Stores the latest sampled stack (overwrites the previous
    /// one); the stall lines above keep the history, this key
    /// keeps the stack that belongs to the newest stall.
    private static func recordStack(_ stack: String) {
        UserDefaults.standard.set(stack, forKey: stackStorageKey)
    }

    /// Appends text to the stored stack (v0.2.174, D1): the
    /// other-thread stacks land after the main-thread stack was
    /// already recorded, so a hang in the second pass can no
    /// longer lose the first.
    private static func appendStack(_ text: String) {
        let existing = UserDefaults.standard.string(forKey: stackStorageKey) ?? ""
        UserDefaults.standard.set(existing.isEmpty ? text : existing + "\n" + text, forKey: stackStorageKey)
    }

    // MARK: - Per-thread CPU (v0.2.174, D2)

    /// One per-thread CPU snapshot: [thread_id: cumulative
    /// user+system seconds], keyed by the stable kernel
    /// thread_id (see the C helper — port names are
    /// re-allocated by task_threads on every call and cannot
    /// be matched across snapshots). Nothing is suspended, so
    /// this can run while the main thread is stuck. The ping
    /// loop takes one at ping-send time; at a stall it takes
    /// another and diffs them.
    ///
    /// v0.2.178 (R1): the snapshot runs on its own thread
    /// with a 2 s timeout and returns nil on timeout. The 177
    /// stall died inside `concord_snapshot_thread_cpu`
    /// (task_threads, no timeout, no stage marker) called
    /// synchronously from the ping loop — the loop never
    /// reached the stack sampler and the stall left no stack.
    /// On timeout the snapshot thread keeps running in the
    /// background and its buffer is dropped when it returns;
    /// the caller records a "snapshot hung" line instead of
    /// the CPU line and moves on. The result crosses threads
    /// through a lock-guarded box, never a bare captured var.
    /// Returns an empty dictionary when the C call itself
    /// returns nothing (no threads sampled).
    private static func snapshotThreadCpu() -> [UInt64: Double]? {
        final class SnapshotBox: @unchecked Sendable {
            var value: [UInt64: Double]?
        }
        let box = SnapshotBox()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            let snap = snapshotThreadCpuRaw()
            state.lock.lock()
            box.value = snap
            state.lock.unlock()
            group.leave()
        }
        guard group.wait(timeout: .now() + 2.0) == .success else { return nil }
        state.lock.lock()
        let value = box.value
        state.lock.unlock()
        return value
    }

    /// The raw snapshot (no timeout): the C helper's
    /// task_threads + per-thread thread_info. Callers use
    /// snapshotThreadCpu() instead — never this directly.
    private static func snapshotThreadCpuRaw() -> [UInt64: Double] {
        // 64 threads per snapshot; 2 values per thread.
        let maxThreads = 64
        var buffer = [UInt64](repeating: 0, count: maxThreads * 2)
        let written = buffer.withUnsafeMutableBufferPointer { ptr -> Int32 in
            guard let base = ptr.baseAddress else { return 0 }
            return concord_snapshot_thread_cpu(mach_task_self_, base, Int32(maxThreads * 2))
        }
        guard written > 0 else { return [:] }
        var result: [UInt64: Double] = [:]
        var i = 0
        while i + 1 < Int(written) {
            let tid = buffer[i]
            if tid != 0 {
                result[tid] = Double(buffer[i + 1]) / 1_000_000
            }
            i += 2
        }
        return result
    }

    /// "thread CPU at stall: process 143% over 2.0s; main 1%;
    /// hottest: #1234 62%, #5678 31%" — the per-thread CPU%
    /// over the ping-to-stall window, from the baseline taken
    /// at ping-send time. A spin shows one thread near 100%
    /// (of one core — the process total can exceed 100% on a
    /// multi-core device); a block shows every thread near 0%.
    /// Threads born or dead inside the window have no baseline
    /// and are skipped. "n/a" when the snapshot failed.
    private static func threadCpuDescription(baseline: [UInt64: Double]?, sentAt: Date) -> String {
        let wall = Date().timeIntervalSince(sentAt)
        guard wall > 0 else { return "thread CPU at stall: n/a" }
        guard let baseline, !baseline.isEmpty else { return "thread CPU at stall: no baseline" }
        // v0.2.178 (R1): the snapshot itself can hang (177) —
        // nil means the 2 s timeout fired, not an empty task.
        guard let now = snapshotThreadCpu() else { return "thread CPU at stall: snapshot hung (2s timeout)" }
        guard !now.isEmpty else { return "thread CPU at stall: n/a" }
        var deltas: [(tid: UInt64, pct: Double)] = []
        var totalPct = 0.0
        for (tid, seconds) in now {
            guard let before = baseline[tid] else { continue }
            let pct = max(0, (seconds - before) / wall * 100)
            deltas.append((tid: tid, pct: pct))
            totalPct += pct
        }
        deltas.sort { $0.pct > $1.pct }
        var parts: [String] = [String(format: "process %.0f%% over %.1fs", totalPct, wall)]
        state.lock.lock()
        let mainID = state.mainThreadID
        state.lock.unlock()
        if let mainID, let main = deltas.first(where: { $0.tid == mainID }) {
            parts.append(String(format: "main %.0f%%", main.pct))
        }
        let top = deltas.prefix(5).map { String(format: "#%llu %.0f%%", $0.tid, $0.pct) }
        if !top.isEmpty {
            parts.append("hottest: " + top.joined(separator: ", "))
        }
        return "thread CPU at stall: " + parts.joined(separator: "; ")
    }

    static func lastDiagnosticText() -> String? {
        guard let text = UserDefaults.standard.string(forKey: storageKey),
              !text.isEmpty else { return nil }
        return text
    }

    /// The jank lines (pongs slower than ~250 ms), if any.
    static func lastJankText() -> String? {
        guard let text = UserDefaults.standard.string(forKey: jankStorageKey),
              !text.isEmpty else { return nil }
        return text
    }

    /// The stack sampled at the newest stall, if any.
    static func lastStackText() -> String? {
        guard let text = UserDefaults.standard.string(forKey: stackStorageKey),
              !text.isEmpty else { return nil }
        return text
    }

    private static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        // v0.2.169: the date is part of the line — HH:mm:ss alone
        // made stalls from different days indistinguishable (the
        // 08:08/09:15 lines in the 168 export were out of order
        // for exactly this reason).
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }
}
