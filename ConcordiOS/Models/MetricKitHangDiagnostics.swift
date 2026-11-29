import Foundation
import MetricKit

// MARK: - MetricKit hang diagnostics (v0.2.181, P0)
//
// The system-side witness for the main-thread freeze. When the
// main thread is stuck, iOS itself records an MXHangDiagnostic
// (hangDuration + the callStackTree) and delivers it in the next
// daily MXMetricPayload — completely independent of the app's own
// watchdog sampler, which died silently on 178 (dladdr in the
// sampling path, untimed task_threads) and likely never ran on
// 179 (the frozen process was probably still 178). A hang
// diagnostic names the stuck call even when our sampler cannot.
//
// LIMITS (read before relying on it):
// - Payloads arrive roughly once a day, covering the previous
//   24 h — this is NOT real time. A freeze today is reported
//   when the user next opens the app tomorrow (or later).
// - Delivery is best-effort and system-gated: if the system
//   never delivers a payload, nothing happens — no crash, no
//   log spam (didReceive simply finds no hangDiagnostics).
// - The callStackTree is stored and exported as RAW ADDRESSES
//   only. Symbolication is NEVER done in-app (dladdr takes the
//   dyld lock — resolving inside the app is what most likely
//   froze the 178 sampler); symbolicate offline with atos
//   against the shipped build's binary/dSYM instead.
//
// Storage: one JSON file in the App Group
// (metrickithangdiagnostics.json, latest 10 diagnostics), read
// fresh at export time by LogStore — the same pattern as the
// watchdog sampling trace file.

/// Subscribes to MetricKit at launch and persists any hang
/// diagnostics the system delivers. A singleton: MXMetricManager
/// holds subscribers weakly, so the shared instance must live
/// for the app's lifetime (ConcordiOSApp holds it via the
/// static).
final class MetricKitHangDiagnostics: NSObject, MXMetricManagerSubscriber {
    static let shared = MetricKitHangDiagnostics()

    private var started = false
    private static let fileName = "metrickithangdiagnostics.json"
    private static let maxStored = 10

    private override init() { super.init() }

    /// Idempotent; call once from the app entry point.
    func start() {
        guard !started else { return }
        started = true
        MXMetricManager.shared.add(self)
    }

    /// One payload per day (previous 24 h), delivered when the
    /// app runs. Only hangDiagnostics are kept; every other
    /// metric is ignored, and a payload with no hangs is a
    /// silent no-op.
    func didReceive(_ payloads: [MXMetricPayload]) {
        for payload in payloads {
            for hang in payload.hangDiagnostics {
                store(hang, payload: payload)
            }
        }
    }

    /// Appends one hang diagnostic to the App Group file. All
    /// failures are swallowed (try?): a diagnostic must never
    /// break the app, and a missing file simply means "no
    /// record yet" at export time.
    private func store(_ hang: MXHangDiagnostic, payload: MXMetricPayload) {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID) else { return }
        let url = container.appendingPathComponent(Self.fileName)
        var entries: [[String: Any]] = []
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            entries = decoded
        }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let formatter = ISO8601DateFormatter()
        // The call-stack tree as raw JSON (raw addresses — see the
        // header note). Stored as a string so the export can print
        // it verbatim; parsed only by whoever symbolicates it.
        let treeText = String(data: hang.callStackTree.jsonRepresentation(), encoding: .utf8) ?? ""
        entries.append([
            "receivedAt": formatter.string(from: Date()),
            "version": version,
            "hangDuration": hang.hangDuration,
            "timeStampBegin": formatter.string(from: payload.timeStampBegin),
            "timeStampEnd": formatter.string(from: payload.timeStampEnd),
            "callStackTree": treeText,
        ])
        if entries.count > Self.maxStored {
            entries.removeFirst(entries.count - Self.maxStored)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: entries) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// The stored hang diagnostics for the log export, newest
    /// last: one header line per diagnostic (version, received
    /// time, hang duration, covered window) followed by the raw
    /// call-stack-tree JSON. Nil when nothing was ever delivered.
    static func exportText() -> String? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID),
              let data = try? Data(contentsOf: container.appendingPathComponent(fileName)),
              let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !entries.isEmpty else { return nil }
        var parts: [String] = []
        for entry in entries {
            let version = entry["version"] as? String ?? "?"
            let received = entry["receivedAt"] as? String ?? "?"
            let duration = entry["hangDuration"] as? Double ?? 0
            let begin = entry["timeStampBegin"] as? String ?? "?"
            let end = entry["timeStampEnd"] as? String ?? "?"
            let tree = entry["callStackTree"] as? String ?? ""
            parts.append("""
                [v\(version)] 收到：\(received)，卡住 \(String(format: "%.1f", duration))s（覆盖 \(begin) – \(end)）
                \(tree)
                """)
        }
        return parts.joined(separator: "\n")
    }
}
