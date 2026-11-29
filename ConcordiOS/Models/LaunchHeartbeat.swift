// LaunchHeartbeat.swift — launch-stage heartbeat (v0.2.174, D4).
//
// Appends timestamped stage markers to an append-only ring file in
// the App Group (launch-heartbeat.log), so the next freeze export can
// show exactly how far launch got: app-init → watchdog-started →
// content-view-appeared → prepare-done → status-known → first-tick
// → first-extension-rpc-ok. The ABSENCE of a marker is itself
// evidence (e.g. "first-tick" missing while "status-known" is
// present = the app died between status load and the first timer
// tick; "watchdog-started" missing = the freeze happened before
// the watchdog even started).
//
// Writes use O_APPEND through the POSIX open() so the app and the
// extension (which appends to the same file with its own local
// duplicate of the append — see PacketTunnelProvider's
// markHeartbeat) can write concurrently without interleaving or
// clobbering each other; the ring cap (120 lines) is enforced on
// read and opportunistically on write. Every call is fire-and-forget
// (background queue, never throws) so a heartbeat can never break
// launch. The file is included in the log export (see
// LogStore.fullExportText).

import Foundation

enum LaunchHeartbeat {
    static let fileName = "launch-heartbeat.log"
    private static let maxLines = 120
    private static let queue = DispatchQueue(label: "concord.launchHeartbeat", qos: .utility)
    private static var onceMarked: Set<String> = []

    static func mark(_ stage: String) {
        let stamp = Self.timestamp()
        queue.async {
            guard let container = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID) else { return }
            let url = container.appendingPathComponent(fileName)
            let line = "\(stamp) \(stage)\n"
            guard let data = line.data(using: .utf8) else { return }
            let fd = open(url.path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o644)
            guard fd >= 0 else { return }
            defer { close(fd) }
            _ = data.withUnsafeBytes { write(fd, $0.baseAddress!, $0.count) }
            Self.trimIfNeeded(url: url)
        }
    }

    /// Marks a stage at most once per process lifetime (e.g.
    /// "first-tick", "first-extension-rpc-ok").
    static func markOnce(_ stage: String) {
        queue.async {
            guard !onceMarked.contains(stage) else { return }
            onceMarked.insert(stage)
            mark(stage)
        }
    }

    static func lastText() -> String? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID),
              let text = try? String(contentsOf: container.appendingPathComponent(fileName), encoding: .utf8),
              !text.isEmpty else { return nil }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter.string(from: Date())
    }

    /// Best-effort ring trim: when the file grows past ~4× the
    /// cap, rewrite it with the last maxLines lines. Racy by
    /// design (the extension may append concurrently) — a lost
    /// line is acceptable for a diagnostic file.
    private static func trimIfNeeded(url: URL) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber, size.intValue > maxLines * 64 else { return }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        guard lines.count > maxLines else { return }
        let kept = lines.suffix(maxLines).joined(separator: "\n") + "\n"
        try? kept.write(to: url, atomically: true, encoding: .utf8)
    }
}
