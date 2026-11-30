import Foundation

// MARK: - Combine diagnostics (v0.2.181, D2 + D3)
//
// Two counters for the freeze's prime suspect — Combine reentrant
// publishing — and for the service sheet's 1024-evaluations-in-11s
// storm (179 log, 16:38). Neither changes any behaviour: they
// only observe, count, and surface in the log export. Nothing
// here runs on the watchdog's sampling path, so a frozen sampler
// cannot take these counters down with it.

// MARK: D2 — Combine reentrancy counter

/// A @Published write that happens while another @Published
/// write's objectWillChange notification is still being delivered
/// (a Combine send nested inside another send) is the 168–171
/// deadlock shape: the subscriber's body evaluation triggers
/// another publish synchronously, and the chain can recurse
/// until the main thread parks in __ulock_wait2 (the only stack
/// ever captured, 00:14:43). The counter names the chain: each
/// hot publish scope (TunnelManager.publishTunnelStatus,
/// TrafficStore.probeServices/probeService,
/// ProxyStore.recordLatency) runs inside withScope, and a nested
/// entry records "outer -> inner (depth N)" to UserDefaults
/// (capped at 8 chains) plus a total count for the export.
///
/// Main thread only: reentrancy is a same-thread phenomenon —
/// a background scope overlapping a main-thread one is
/// concurrency, not reentrancy — so off-main scopes run
/// untracked (the body still runs).
enum CombineReentrancy {
    private static let lock = NSLock()
    private static var stack: [String] = []
    private static var reentrantCount = 0
    private static let storageKey = "concord.combineReentrancy"
    private static let maxChains = 8

    /// Runs `body` inside a named publish scope; returns the
    /// body's value. A nested entry is recorded, never blocked.
    @discardableResult
    static func withScope<T>(_ scope: String, _ body: () -> T) -> T {
        guard Thread.isMainThread else { return body() }
        var chainToRecord: String?
        lock.lock()
        if !stack.isEmpty {
            reentrantCount += 1
            chainToRecord = (stack + [scope]).joined(separator: " -> ")
        }
        stack.append(scope)
        lock.unlock()
        if let chainToRecord {
            recordChain(chainToRecord)
        }
        defer {
            lock.lock()
            _ = stack.popLast()
            lock.unlock()
        }
        return body()
    }

    private static func recordChain(_ chain: String) {
        var chains = UserDefaults.standard.string(forKey: storageKey)
            .map { $0.split(separator: "\n").map(String.init) } ?? []
        chains.append("[\(timestamp())] \(chain)")
        if chains.count > maxChains {
            chains.removeFirst(chains.count - maxChains)
        }
        UserDefaults.standard.set(chains.joined(separator: "\n"), forKey: storageKey)
    }

    /// "重入发布 N 次" + the recorded chains, or nil when no
    /// reentrant publish was ever observed.
    static func exportText() -> String? {
        lock.lock()
        let count = reentrantCount
        lock.unlock()
        guard count > 0 else { return nil }
        let chains = UserDefaults.standard.string(forKey: storageKey) ?? ""
        return "重入发布 \(count) 次（最近 \(min(count, maxChains)) 条链）：\n\(chains)"
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date())
    }
}

// MARK: D3 — per-store publish counters (service sheet storm)

/// The 179 log showed ServiceStatusSheet's body evaluated 1024×
/// in 11 s — a real high-frequency-publish bug, separate from the
/// freeze. The sheet observes three stores (trafficStore,
/// proxyStore, client); these counters, fed by .onReceive
/// (objectWillChange) in the sheet, say which store published
/// how often, so the storm's publisher is named instead of
/// guessed. A store publishing ≥50× within one second is a
/// storm: one line goes to the service-sheet diagnostics (at
/// most one per store per 10 s — the counter itself must not
/// become a log storm).
///
/// Main thread only, like ServiceStatusSheet's own
/// body-evaluation counter (.onReceive handlers run there);
/// plain statics, no locking.
enum PublishStormDiagnostics {
    private static var counts: [String: Int] = [:]
    private static var windowStart = Date()
    private static var windowCounts: [String: Int] = [:]
    private static var lastStormLogAt: [String: Date] = [:]
    private static let stormThreshold = 50
    private static let stormLogCooldown: TimeInterval = 10
    // v0.2.194: the counts are cumulative and persisted, so a
    // restart does not wipe the evidence — the 2026-11-30 export
    // showed "暂无记录" because the app restarted at 17:01:39
    // before the 17:01:48 export. Loaded once, saved only from
    // the storm-log branch (throttled to 1 per 10 s per store).
    private static var countsLoaded = false
    private static let persistedCountsKey = "concord.publishStormCounts"

    /// Called from the sheet's .onReceive(objectWillChange) for
    /// each observed store.
    static func notePublish(store: String) {
        ensureLoaded()
        counts[store, default: 0] += 1
        let now = Date()
        if now.timeIntervalSince(windowStart) > 1.0 {
            windowStart = now
            windowCounts = [:]
        }
        windowCounts[store, default: 0] += 1
        guard let n = windowCounts[store], n >= stormThreshold else { return }
        if let last = lastStormLogAt[store],
           now.timeIntervalSince(last) <= stormLogCooldown { return }
        lastStormLogAt[store] = now
        ServiceSheetDiagnostics.record("发布风暴：\(store) 1s 内发布 \(n) 次（服务状态 sheet）")
        persistCounts()
    }

    /// "trafficStore 发布 N 次；…" or nil when the sheet never
    /// observed a publish.
    static func exportText() -> String? {
        ensureLoaded()
        guard !counts.isEmpty else { return nil }
        return counts.sorted { $0.key < $1.key }
            .map { "\($0.key)：\($0.value) 次" }
            .joined(separator: "\n")
    }

    /// Load the persisted cumulative counts once, so the totals
    /// survive a restart and keep accumulating instead of
    /// resetting to zero.
    private static func ensureLoaded() {
        guard !countsLoaded else { return }
        countsLoaded = true
        guard let saved = UserDefaults.standard.dictionary(forKey: persistedCountsKey) as? [String: Int] else { return }
        for (key, value) in saved { counts[key, default: 0] += value }
    }

    /// Save the cumulative counts. Only called from the
    /// storm-log branch above, so at most once per 10 s per
    /// store — never on the hot per-publish path.
    private static func persistCounts() {
        UserDefaults.standard.set(counts, forKey: persistedCountsKey)
    }
}
