import Foundation
import os // v0.2.179 (S3): OSAllocatedUnfairLock lives in the os module — Foundation alone does not bring it into scope (CI #436: "cannot find 'OSAllocatedUnfairLock' in scope").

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

// v0.2.179 (S1–S4): the sampler itself is hardened, because on
// 178 it produced NOTHING — no stack, no stage, no timeout, no
// CPU line — twice. The sampler shares locks with the thread it
// suspends (dyld lock via dladdr, task_threads' thread table,
// UserDefaults' internal lock), so suspending the main thread
// can freeze the sampler too. S1: raw addresses only in the
// sampler, dladdr moved to export time. S2: the other-thread
// pass gets the same 2 s timeout as the CPU snapshot. S3: stage
// markers go to an append-only file (O_APPEND), and the rescue
// reads the stage through its own unfair lock, never state.lock.
// S4: "sampling started" is the first line in the file, before
// any Mach call. The 179 release must NOT claim the freeze is
// fixed — only that the next freeze will bring evidence.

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
    }
    private static let state = State()

    /// v0.2.179 (S3): the sampling stage, guarded by its own
    /// unfair lock — NOT state.lock. The sampler writes it while
    /// the main thread is suspended; the 5 s rescue reads it
    /// from another thread. Sharing state.lock between the two
    /// meant the rescuer could block on the same lock the
    /// sampler holds, and the 178 diagnosis could not rule
    /// that out. The lock is held only for a string assignment
    /// or read — never across a Mach call, a file write, or a
    /// UserDefaults write.
    private struct SampleStageState {
        var stage = ""
        var lines: [String] = []
        var aborted = false
        /// v0.2.181 (E3): a sample is in flight (set at entry of
        /// sampleMainThreadStack, cleared on every exit via defer)
        /// — a manual sample and a stall sample must never run
        /// concurrently: both suspend the main thread, and a
        /// second suspend/resume pair would corrupt the first
        /// sample's resume accounting.
        var sampling = false
        /// v0.2.181 (E4): the graded failure of the latest
        /// sample (nil = it succeeded). Set at each failure
        /// exit and by the 5 s rescue on timeout; the ping loop
        /// records it into the stall lines after the sample
        /// returns, so a sampler failure is visible in the
        /// export's stall section, not only in the trace file.
        var failure: String?
    }
    private static let stageState = OSAllocatedUnfairLock(initialState: SampleStageState())

    private static func sampleStage() -> String {
        stageState.withLock { $0.stage }
    }

    private static func sampleStageLines() -> [String] {
        stageState.withLock { $0.lines }
    }

    private static func sampleAborted() -> Bool {
        stageState.withLock { $0.aborted }
    }

    private static func setSampleAborted() {
        stageState.withLock { $0.aborted = true }
    }

    private static func resetSampleStage() {
        stageState.withLock {
            $0.stage = "start"
            $0.lines = []
            $0.aborted = false
            $0.failure = nil
        }
    }

    /// v0.2.181 (E2): the app version, stamped on every
    /// stall/jank/trace line so an export names the build it
    /// came from (the 179 freeze could not be attributed to
    /// 178 or 179 — no version appeared in any log record).
    private static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    /// v0.2.181 (E4): records the graded failure of the
    /// current sample (stage lock — the rescue thread sets
    /// this too, never state.lock).
    private static func setSampleFailure(_ failure: String) {
        stageState.withLock { $0.failure = failure }
    }

    /// Reads and clears the latest sample failure (for the
    /// ping loop to record into the stall lines).
    private static func takeSampleFailure() -> String? {
        stageState.withLock {
            let failure = $0.failure
            $0.failure = nil
            return failure
        }
    }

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
        // v0.2.181 (E1): startup probe — the trace file's first
        // line carries the version + pid, and a failed open/write
        // is reported (with errno) instead of silently dropped:
        // a trace file the app cannot write is itself evidence,
        // and the 178/179 sampler failures proved a silent
        // write path hides exactly the failures that matter.
        // record() is safe here (main thread, launch — nothing
        // suspended yet).
        if let probeErrno = appendSamplingTrace("watchdog started v\(appVersion) pid \(ProcessInfo.processInfo.processIdentifier)") {
            record("watchdog trace file unavailable at startup (errno \(probeErrno)) — sampling stages will not be on disk")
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
                // v0.2.181 (E4): a failed sample is reported in
                // the stall lines (graded), so the export shows
                // WHY there is no stack — a missing stack with no
                // reason was the 178/179 failure mode. The main
                // thread is resumed by now (or force-resumed by
                // the rescue), so record() is safe here.
                if let failure = takeSampleFailure() {
                    record("watchdog sampling failed [\(failure)]")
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
    /// the C helper, records the addresses RAW (no dladdr —
    /// v0.2.179, S1), and resumes the thread. Called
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
    /// v0.2.179 (S3/S4): the rescue reads the stage through
    /// the stage lock (never state.lock) and writes its
    /// timeout line to the trace FILE (never UserDefaults);
    /// the first line in the file ("sampling started") is
    /// written before any Mach call, and "sampling done"
    /// (with a reason) at every exit.
    /// v0.2.181 (E3): manual sampling trigger — runs the sampler
    /// once outside a stall, from the Developer page test section,
    /// so the sampler can be proven alive without waiting for a
    /// freeze. MUST be called from a BACKGROUND thread: the
    /// sampler suspends the main thread, so calling it from the
    /// main thread would suspend the caller itself. Returns the
    /// sampled stack text, or nil when the sample failed or one
    /// is already running (the reason is in the trace file and,
    /// for a failure, in the export's stall lines via E4).
    static func manualSample() -> String? {
        sampleMainThreadStack(pingSentAt: Date(), manual: true)
    }

    private static func sampleMainThreadStack(pingSentAt: Date, manual: Bool = false) -> String? {
        // v0.2.181 (E3): never run two samples concurrently — both
        // suspend the main thread, and a second suspend/resume
        // pair would corrupt the first sample's resume
        // accounting. The stage lock is a userspace unfair lock
        // the main thread never holds, so taking it here cannot
        // block on the suspended main thread (unlike state.lock
        // in the 178 diagnosis — the sampler must not share a
        // lock with its victim).
        let alreadySampling = stageState.withLock { state in
            if state.sampling { return true }
            state.sampling = true
            return false
        }
        guard !alreadySampling else {
            appendSamplingTrace("sampling skipped: another sample is already running")
            return nil
        }
        defer { stageState.withLock { $0.sampling = false } }
        // v0.2.179 (S4): the sampler's own first words go to
        // the FILE before any Mach call, any lock, any dladdr —
        // if the sampler dies on its first step, the export
        // still proves it started, and the last stage line in
        // the file names where it died.
        appendSamplingTrace(manual ? "manual sampling started (Developer page test)" : "sampling started (ping sent \(timeString(pingSentAt)))")
        state.lock.lock()
        let thread = state.mainThread
        state.lock.unlock()
        guard let thread else {
            // v0.2.181 (E4): graded failure — the sampler never
            // got a thread to sample.
            setSampleFailure("no-port: no main thread port captured at start()")
            appendSamplingTrace("sampling done: no main thread port")
            return nil
        }
        resetSampleStage()
        // v0.2.179 (S3): the rescue reads the stage through
        // the stage lock, never state.lock — the sampler and
        // its rescue no longer share a lock or a write path.
        // The thread port is captured here, not re-read inside
        // the rescue, for the same reason.
        DispatchQueue.global(qos: .utility).async {
            Thread.sleep(forTimeInterval: 5)
            let stage = sampleStage()
            guard !sampleAborted(), stage != "done" else { return }
            // Re-check immediately before acting — the normal
            // path sets "done" before its resume, so a sample
            // that finished in the gap above is not reported
            // as a timeout.
            let stage2 = sampleStage()
            guard !sampleAborted(), stage2 != "done" else { return }
            thread_resume(thread)
            setSampleAborted()
            setSampleStage("TIMEOUT at \(stage2)")
            // v0.2.181 (E4): the timeout is a graded failure,
            // not just a trace line — the ping loop records it
            // into the stall lines after the sample returns.
            setSampleFailure("timeout: sampler stuck at stage \(stage2) for 5s (main thread force-resumed)")
            // v0.2.179 (S3): the timeout line goes to the FILE,
            // not UserDefaults — record() shares the UD write
            // path with the (possibly suspended) main thread.
            appendSamplingTrace("watchdog sampling timed out at stage \(stage2) after 5s — main thread force-resumed; sampled stack (if any) is partial")
        }
        let suspendKR = thread_suspend(thread)
        setSampleStage("suspend kr=\(suspendKR)")
        guard suspendKR == KERN_SUCCESS else {
            // v0.2.181 (E4): graded failure — thread_suspend
            // itself refused.
            setSampleFailure("suspend-failed: thread_suspend kr=\(suspendKR)")
            appendSamplingTrace("sampling done: suspend failed kr=\(suspendKR)")
            return nil
        }
        // No defer resume: the rescue thread may already have
        // resumed it — resume exactly once, and only when the
        // rescue did not (a second resume is a harmless Mach
        // no-op, but there is no reason to rely on that).
        var resumed = false
        func resumeOnce() {
            guard !resumed else { return }
            resumed = true
            if !sampleAborted() { thread_resume(thread) }
        }
        guard let stack = threadStackAddresses(thread) else {
            setSampleStage("get_state failed")
            // v0.2.181 (E4): graded failure — the state read
            // (thread_get_state / frame-pointer walk) failed.
            setSampleFailure("get-state-failed: thread_get_state or frame-pointer walk failed")
            resumeOnce()
            if !sampleAborted() { setSampleStage("done") }
            appendSamplingTrace("sampling done: get_state failed")
            return nil
        }
        // The rescue may have fired mid-sample: return the
        // partial text (with the TIMEOUT marker) instead of a
        // stack read off a thread that is running again.
        let aborted = sampleAborted()
        let stageLines = sampleStageLines()
        // v0.2.181 (E2): the stack header carries the version,
        // like the stall lines.
        var lines: [String] = ["[\(timeString(Date())) v\(appVersion)] main-thread stack at stall (ping sent \(timeString(pingSentAt))):"]
        lines.append("  stages: \(stageLines.joined(separator: "; "))")
        // v0.2.172: the raw frame pointer and how far the walk
        // got (see threadStackAddresses).
        lines.append("  fp=0x\(String(stack.rawFP, radix: 16)) walked=\(stack.walkedSteps) frames")
        // v0.2.179 (S1): raw addresses only — NO dladdr here.
        // dladdr takes the dyld lock, and the suspended main
        // thread may be holding it (lazy binding); resolving
        // here is what most likely froze the 178 sampler with
        // zero output. Symbolication happens at export time
        // (lastStackTextForExport), when nothing is suspended.
        for (index, address) in stack.addresses.enumerated() {
            lines.append("  #\(index) 0x\(String(address, radix: 16))")
        }
        if aborted {
            lines.append("  (sampling aborted by the 5s rescue — stack may be partial)")
        }
        resumeOnce()
        if !aborted { setSampleStage("done") }
        appendSamplingTrace("sampling done")
        return lines.joined(separator: "\n")
    }

    /// v0.2.174 (D1): appends one sampling-stage marker
    /// (suspend return, get_state return, walk steps) to the
    /// current sample's stage list, and keeps the latest as
    /// `sampleStage` for the rescue thread.
    /// v0.2.179 (S3): every marker ALSO goes to the
    /// append-only trace FILE (O_APPEND, LaunchHeartbeat
    /// pattern), so a sampler that dies mid-step still leaves
    /// its last stage on disk. The file write is synchronous
    /// and outside the stage lock: a few syscalls on a file
    /// the main thread never touches, so it cannot block on
    /// any lock the suspended main thread might hold.
    private static func setSampleStage(_ stage: String) {
        stageState.withLock {
            $0.stage = stage
            $0.lines.append(stage)
        }
        appendSamplingTrace("stage: \(stage)")
    }

    /// Samples the other threads' stacks at a stall (v0.2.171).
    /// The main thread is usually the one WAITING on a lock;
    /// the thread HOLDING it is another thread entirely, and
    /// the main-thread stack alone can never show it. Called
    /// from the ping loop AFTER the main-thread stack is
    /// recorded and the main thread is resumed (v0.2.174, D1)
    /// — so these stacks are from a slightly later moment than
    /// the main stack, and a hang in this pass can no longer
    /// lose the main stack. The C helper suspends each other
    /// thread only while its own state is read, caps the work
    /// at 16 threads x 4 frames (PC + up to 3 walked LRs),
    /// and marks truncation with a trailing 0 record. Returns
    /// the formatted lines, or nil when nothing was sampled.
    ///
    /// v0.2.179 (S2): the C call runs on its own thread with
    /// a 2 s timeout, same pattern as snapshotThreadCpu —
    /// task_threads with no timeout is the 177 suspect, and on
    /// 178 the flow may have died in it with no trace at all.
    /// On timeout the returned lines carry the TIMEOUT marker
    /// instead of stacks; the C call is monolithic, so partial
    /// per-thread results are not available mid-call — the
    /// marker is the evidence. The worker thread keeps running
    /// in the background and its result is dropped.
    private static func sampleOtherThreadStacks(excluding mainThread: thread_t) -> [String]? {
        final class OtherThreadsBox: @unchecked Sendable {
            var value: [String]?
        }
        let box = OtherThreadsBox()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            let result = sampleOtherThreadStacksRaw(excluding: mainThread)
            state.lock.lock()
            box.value = result
            state.lock.unlock()
            group.leave()
        }
        guard group.wait(timeout: .now() + 2.0) == .success else {
            setSampleStage("other-threads TIMEOUT")
            return ["  other threads at stall: TIMEOUT after 2s (task_threads hung)"]
        }
        state.lock.lock()
        let value = box.value
        state.lock.unlock()
        return value
    }

    /// The raw other-thread sample (no timeout): the C
    /// helper's task_threads + per-thread suspend/read/resume.
    /// Callers use sampleOtherThreadStacks() instead — never
    /// this directly. Addresses are RAW (v0.2.179, S1):
    /// symbolication happens at export time.
    private static func sampleOtherThreadStacksRaw(excluding mainThread: thread_t) -> [String]? {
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
                // v0.2.179 (S1): raw address — see
                // sampleMainThreadStack; no dladdr in the
                // sampler.
                lines.append("    #\(frame) 0x\(String(values[index + 1 + frame], radix: 16))")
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
    ///
    /// v0.2.179 (S1): EXPORT TIME ONLY — never call this from
    /// the sampler path. dladdr takes the dyld lock, and the
    /// suspended main thread may be holding it; resolving
    /// inside the sampler is what most likely froze the 178
    /// sampler with zero output. The only caller is
    /// symbolicateStackText (via lastStackTextForExport),
    /// which runs when the user exports the log and nothing
    /// is suspended.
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
    /// v0.2.181 (E2): the line carries the app version — an export
    /// must name the build it came from.
    private static func record(_ line: String) {
        var lines = UserDefaults.standard.string(forKey: storageKey)
            .map { $0.split(separator: "\n").map(String.init) } ?? []
        lines.append("[\(timeString(Date())) v\(appVersion)] \(line)")
        if lines.count > maxLines {
            lines.removeFirst(lines.count - maxLines)
        }
        UserDefaults.standard.set(lines.joined(separator: "\n"), forKey: storageKey)
    }

    /// Appends one jank line (last maxJankLines kept), same
    /// pattern as record() but its own key — jank lines can
    /// never push stall lines out of their buffer.
    /// v0.2.181 (E2): version-stamped, like record().
    private static func recordJank(_ line: String) {
        var lines = UserDefaults.standard.string(forKey: jankStorageKey)
            .map { $0.split(separator: "\n").map(String.init) } ?? []
        lines.append("[\(timeString(Date())) v\(appVersion)] \(line)")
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

    // MARK: - Sampling trace file (v0.2.179, S3/S4)

    /// Append-only trace of the sampler's own steps, in the App
    /// Group next to launch-heartbeat.log (same O_APPEND
    /// pattern as LaunchHeartbeat). UserDefaults is NOT used
    /// here: its internal lock may be held by the suspended
    /// main thread, and the 178 sampler proved a trace that
    /// shares a write path with its victim can die silently.
    /// Synchronous — the line must be on disk before the next
    /// step runs — and lock-free (no lock is held across the
    /// write; the stage lock is released before this is
    /// called). Included in the log export, so the next freeze
    /// ships the sampler's last words.
    private static let samplingTraceFileName = "watchdog-sampling.log"
    private static let maxSamplingTraceLines = 120

    /// Appends one line to the sampling trace file. Returns nil
    /// on success, the errno of the first failed step otherwise
    /// (v0.2.181, E1 — the errno used to be silently dropped by
    /// the `guard ... else { return }` exits, so a trace file
    /// the app could not write hid exactly the failures that
    /// matter; callers that can report it do).
    /// v0.2.181 (E2): the line carries the app version.
    @discardableResult
    private static func appendSamplingTrace(_ line: String) -> Int32? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID) else { return ENOTDIR }
        let url = container.appendingPathComponent(samplingTraceFileName)
        let text = "[\(timeString(Date())) v\(appVersion)] \(line)\n"
        guard let data = text.data(using: .utf8) else { return EINVAL }
        let fd = open(url.path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o644)
        guard fd >= 0 else { return errno }
        defer { close(fd) }
        let written = data.withUnsafeBytes { write(fd, $0.baseAddress!, $0.count) }
        guard written == data.count else { return errno }
        trimSamplingTraceIfNeeded(url: url)
        return nil
    }

    /// Best-effort ring trim, same pattern as
    /// LaunchHeartbeat.trimIfNeeded: when the file grows past
    /// ~4x the cap, rewrite it with the last maxLines lines.
    private static func trimSamplingTraceIfNeeded(url: URL) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber, size.intValue > maxSamplingTraceLines * 64 else { return }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        guard lines.count > maxSamplingTraceLines else { return }
        let kept = lines.suffix(maxSamplingTraceLines).joined(separator: "\n") + "\n"
        try? kept.write(to: url, atomically: true, encoding: .utf8)
    }

    /// The sampling trace (last maxSamplingTraceLines lines),
    /// for the log export.
    static func lastSamplingTraceText() -> String? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID),
              let text = try? String(contentsOf: container.appendingPathComponent(samplingTraceFileName), encoding: .utf8),
              !text.isEmpty else { return nil }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        return lines.suffix(maxSamplingTraceLines).joined(separator: "\n")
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

    /// The stack sampled at the newest stall, with its raw
    /// addresses resolved to image+offset at EXPORT time
    /// (v0.2.179, S1). The sampler records raw addresses only:
    /// dladdr takes the dyld lock, and the suspended main
    /// thread may be holding it — resolving inside the sampler
    /// is what most likely froze the 178 sampler with zero
    /// output. At export time nothing is suspended, so dladdr
    /// is safe here. Only frame lines ("  #N 0x..." /
    /// "    #N 0x...") carry code addresses; the fp= line is
    /// a stack address and is left alone.
    static func lastStackTextForExport() -> String? {
        guard let text = lastStackText(), !text.isEmpty else { return nil }
        return symbolicateStackText(text)
    }

    /// Resolves the hex address at the end of each frame line
    /// ("  #N 0x..." / "    #N 0x...") via dladdr; every other
    /// line passes through unchanged.
    private static func symbolicateStackText(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { rawLine in
            let line = String(rawLine)
            guard let hexRange = line.range(of: #"0x[0-9a-fA-F]+$"#, options: .regularExpression),
                  line[line.startIndex..<hexRange.lowerBound]
                    .trimmingCharacters(in: .whitespaces).hasPrefix("#"),
                  let address = UInt64(line[hexRange].dropFirst(2), radix: 16) else {
                return line
            }
            return line.replacingCharacters(in: hexRange, with: symbolicated(address))
        }.joined(separator: "\n")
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
