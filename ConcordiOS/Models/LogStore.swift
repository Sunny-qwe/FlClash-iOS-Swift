import Foundation
import Combine

// MARK: - Log store (FlClash: Logs page)
// Backed by Concord log.watch (stream of LogEntry) and core.lastWarnings.
// In `.sample` mode the entries are the built-in sample log lines.

enum LogLevelFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case debug = "DEBUG"
    case info = "INFO"
    case warning = "WARNING"
    case error = "ERROR"

    var id: String { rawValue }
}

final class LogStore: ObservableObject {
    @Published var entries: [ConcordLogEntry] = []
    @Published var levelFilter: LogLevelFilter = .all
    @Published var searchText = ""
    @Published var warnings: [ConcordWarning] = []
    @Published var lastError: String?
    /// Connection diagnostics for the export (LogStore does not own
    /// the connections — LogsView sets this from ConnectionStore
    /// before exporting). Nil = no section in the export.
    var connectionDiagnosticText: String?

    let client: ConcordClient

    /// One merge in flight at most (v0.2.205): the Logs page polls
    /// every second and the toolbar refresh button can fire while a
    /// poll is running — and the merge now runs in a detached task
    /// (below), so overlapping runs would compute from the same base
    /// and apply twice. A skipped tick just refreshes 1 s later.
    /// Same shape as ConnectionStore.refreshInFlight.
    private var refreshInFlight = false

    /// Whether the list follows the newest (v0.2.241, upstream
    /// LogListController.autoScrollToEnd + ScrollToEndBox): the
    /// Logs page sets this from the list's scroll offset — true
    /// while the newest row is at the top, false once the user
    /// scrolls away. While false, refresh() HOLDS the merged list
    /// instead of publishing it, so rows never move under the
    /// user's finger (upstream setLogs + retainTrimmedHead: a
    /// paused list keeps its old head). The 1 s poll keeps running
    /// — only the publish is held — and setFollowing(true) flushes
    /// the held list immediately.
    private(set) var following = true
    /// The merged list held while following is false (nil = nothing
    /// held — either following, or no refresh ran while paused).
    private var heldEntries: [ConcordLogEntry]?
    /// The VPN diagnostic rows held alongside heldEntries.
    private var heldVpnRows: [ConcordLogEntry]?

    init(client: ConcordClient = ConcordClient()) {
        self.client = client
    }

    var filtered: [ConcordLogEntry] {
        entries.filter { entry in
            let levelOK = levelFilter == .all || entry.level.uppercased() == levelFilter.rawValue
            let textOK = searchText.isEmpty || entry.text.localizedCaseInsensitiveContains(searchText)
            return levelOK && textOK
        }
    }

    /// Sets whether the list follows the newest (v0.2.241, upstream
    /// ScrollToEndBox onCancelToEnd/onResumeToEnd). Called by the
    /// Logs page when the user scrolls away from / back to the top.
    /// Resuming flushes the held list at once instead of waiting
    /// for the next 1 s tick.
    @MainActor
    func setFollowing(_ following: Bool) {
        guard following != self.following else { return }
        self.following = following
        if following {
            if let held = heldEntries, held != entries { entries = held }
            heldEntries = nil
            if let heldVpn = heldVpnRows, heldVpn != vpnDiagnosticEntries {
                vpnDiagnosticEntries = heldVpn
            }
            heldVpnRows = nil
        }
    }

    /// Full export for the Logs page share/copy (v0.2.35): the core
    /// log lines PLUS the diagnostic lines that explain a failure —
    /// core warnings, the app-core boot report (GeoSeed outcome per
    /// file + boot result, incl. the GeoIP download failure), the
    /// extension's VPN startup diagnostic, and the last log-pull
    /// error — in ONE text, so the user can send it as-is. Uses ALL
    /// entries, not `filtered`: a bug report must not silently drop
    /// lines the on-screen level filter hides. Credential-looking
    /// values (subscription URLs carrying a token/password) are
    /// redacted; see redactForExport.
    var fullExportText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        var sections: [String] = []
        sections.append("""
            Lumen 日志导出
            导出时间：\(Self.fullTimestamp(Int64(Date().timeIntervalSince1970 * 1000)))
            应用版本：\(version)
            VPN 状态：\(TunnelManager.shared.isRunning ? "运行中" : "未运行")
            日志条数：\(entries.count)
            """)
        if entries.isEmpty {
            sections.append("== 核心日志 ==\n（无日志）")
        } else {
            let lines = entries.map {
                "[\(Self.fullTimestamp($0.time))] [\($0.level.uppercased())] \($0.text)"
            }
            sections.append("== 核心日志 ==\n" + lines.joined(separator: "\n"))
        }
        // VPN diagnostics (v0.2.170): the extension's diagnostic
        // snapshots — vpn-startup.json and vpn-diagnostics.json
        // (stage / packets / memoryMB / peakMemoryMB) — read
        // fresh from the App Group at export time. v0.2.169
        // wrote memoryMB into the file and into
        // readVpnDiagnosticLogs(), but fullExportText never
        // included those rows (they only ever rendered on the
        // Logs page), so the 169 export had no memory numbers
        // at all — the 215814 export proved it (grep memoryMB
        // → zero hits). Reading fresh here (not the @Published
        // property) keeps the numbers current even if the Logs
        // page was not just refreshed.
        let vpnRows = Self.readVpnDiagnosticLogs()
        if vpnRows.isEmpty {
            sections.append("== VPN 诊断 ==\n（暂无 VPN 诊断记录）")
        } else {
            let lines = vpnRows.map {
                "[\(Self.fullTimestamp($0.time))] [\($0.level.uppercased())] \($0.text)"
            }
            sections.append("== VPN 诊断 ==\n" + lines.joined(separator: "\n"))
        }
        // VPN diagnostics history (v0.2.194): the peak extension
        // CPU% + hottest threads observed while the tunnel was
        // running, plus the last 3 running snapshots — written
        // into vpn-diagnostics.json by the extension on every
        // write (including "stopped"), so a post-stop export still
        // shows the hot period instead of only the post-stop CPU
        // 0% snapshot. New section; the "== VPN 诊断 ==" section
        // above is untouched.
        sections.append("== VPN 诊断历史 ==\n" + (Self.readVpnDiagnosticsHistoryText() ?? "暂无记录（隧道尚未运行过，或本次运行未产生运行态采样）"))
        if warnings.isEmpty {
            sections.append("== 核心警告 ==\n（无）")
        } else {
            sections.append("== 核心警告 ==\n" + warnings.map(\.message).joined(separator: "\n"))
        }
        // IP lookup diagnostics (v0.2.95 Bug 2): the last few
        // failed IP-source / probe.outboundIp attempts with their
        // error domain + code, so a red "检测失败" ships its
        // cause in the export. Always present, even with no record.
        sections.append("== IP 查询诊断 ==\n" + (IPLookupDiagnostics.lastDiagnosticText() ?? "暂无记录（尚未查询，或查询未失败）"))
        // Zombie probe diagnostics (v0.2.101): every probe attempt's
        // error text + queue depth + status + startupID match, so a
        // "VPN 核心无响应" banner ships its cause in the export.
        // Always present, even with no record.
        sections.append("== 僵尸探测诊断 ==\n" + (ZombieProbeDiagnostics.lastDiagnosticText() ?? "暂无记录（尚未探测，或探测未失败）"))
        // Main-thread watchdog (v0.2.102): stall lines recorded
        // when the main thread stops responding, so a freeze ships
        // its time + last user action in the export. Always present.
        var watchdogText = MainThreadWatchdog.lastDiagnosticText() ?? "暂无记录（尚未检测到主线程卡死）"
        // v0.2.169: the stack sampled at the newest stall rides
        // along with the stall lines, so the next freeze names the
        // stuck call instead of only timing it.
        // v0.2.179 (S1): the stored stack holds raw addresses
        // only — they are resolved here, at export time, when
        // nothing is suspended.
        if let stack = MainThreadWatchdog.lastStackTextForExport() {
            watchdogText += "\n" + stack
        }
        sections.append("== 主线程卡死诊断 ==\n" + watchdogText)
        // Watchdog sampling trace (v0.2.179, S3/S4): the
        // sampler's own stage markers, written to a file as it
        // runs, so the next freeze ships the sampler's last
        // words even if it died mid-sample. Always present.
        sections.append("== 看门狗采样追踪 ==\n" + (MainThreadWatchdog.lastSamplingTraceText() ?? "暂无记录（尚未采样，或追踪文件未写入）"))
        // MetricKit hang diagnostics (v0.2.181, P0): the
        // system-side witness — raw call-stack trees for hangs
        // iOS recorded itself, independent of the watchdog
        // sampler. Always present; a missing record means the
        // system has not delivered a payload yet (iOS 15+:
        // diagnostics arrive at the next app launch after the
        // hang — see MetricKitHangDiagnostics).
        sections.append("== MetricKit 卡顿诊断 ==\n" + (MetricKitHangDiagnostics.exportText() ?? "暂无记录（系统尚未下发卡顿诊断；iOS 15+ 上诊断在下次打开应用时下发）"))
        // Combine reentrancy + publish storm (v0.2.181, D2/D3):
        // the reentrant-publish chains (if any) and the per-store
        // publish counts from the service sheet. Always present.
        var stormText = CombineReentrancy.exportText() ?? "未检测到重入发布"
        if let counts = PublishStormDiagnostics.exportText() {
            stormText += "\n服务状态 sheet 各 store 发布次数：\n" + counts
        } else {
            stormText += "\n服务状态 sheet 各 store 发布次数：暂无记录（尚未打开服务状态）"
        }
        sections.append("== 发布风暴诊断 ==\n" + stormText)
        // Launch heartbeat (v0.2.174, D4): the timestamped stage
        // markers from the app and the extension, so the next
        // freeze export shows exactly how far launch got. Always
        // present, even with no record — a missing marker is
        // itself evidence (see LaunchHeartbeat.swift).
        sections.append("== 启动心跳 ==\n" + (LaunchHeartbeat.lastText() ?? "暂无记录（尚未启动，或心跳文件未写入）"))
        // Main-thread jank lines (v0.2.170): pongs slower than
        // ~250 ms — the 0.27–1.45 s freezes in the 169 video
        // never reach the 2 s stall threshold, so they are
        // invisible to the section above. Separate buffer, so
        // jank lines can never push stall lines out.
        sections.append("== 主线程卡顿诊断 ==\n" + (MainThreadWatchdog.lastJankText() ?? "暂无记录（尚未检测到主线程卡顿）"))
        // Proxy group tap diagnostics (v0.2.119 FIX 2): one tap's
        // "button fired" + "toggled" lines, so an untappable group
        // card ships its proof in the export. Always present.
        sections.append("== 代理组点按诊断 ==\n" + (ProxyTapDiagnostics.lastDiagnosticText() ?? "暂无记录（尚未点按代理组卡片）"))
        // File import diagnostics (v0.2.176): the four stages of
        // a + menu file import (present / picked / cancelled /
        // handlePickedFile entry), so a "tap does nothing"
        // report ships its exact break point in the export.
        // Always present.
        sections.append("== 文件导入诊断 ==\n" + (FileImportDiagnostics.lastDiagnosticText() ?? "暂无记录（尚未从文件导入过配置）"))
        // Service-status sheet open diagnostics (v0.2.123): the four
        // phases of opening the 服务状态 sheet (tap, sheet state set,
        // sheet appeared, probeNodeIPs enter/exit), so a freeze ships
        // its exact phase in the export. Always present.
        sections.append("== 服务状态打开诊断 ==\n" + (ServiceSheetDiagnostics.lastDiagnosticText() ?? "暂无记录（尚未打开服务状态）"))
        // Service probe diagnostics (v0.2.127): one line per
        // service check through the local proxy + a sweep summary,
        // so a service sheet that stays empty ships its cause in
        // the export. Always present, even with no record.
        sections.append("== 服务检测诊断 ==\n" + (ServiceProbeDiagnostics.lastDiagnosticText() ?? "暂无记录（尚未检测服务）"))
        sections.append("== 应用内核心启动诊断 ==\n" + (AppCore.lastBootReportText() ?? "暂无记录（尚未在应用内启动过核心）"))
        sections.append("== 最近一次测速诊断 ==\n" + (AppCore.lastDelayTestReportText() ?? "暂无记录（尚未测速，或本次测速未写入诊断）"))
        // Per-profile delay diagnostics (v0.2.58): the section
        // above is single-slot, so a run on one subscription
        // overwrote the previous subscription's report — the
        // 2026-11-22 150G failure erased the 良心云 run's
        // diagnostic from the export. Each profile's latest
        // report is listed here, newest first.
        let perProfileReports = AppCore.lastDelayTestReportsByProfile()
        if perProfileReports.isEmpty {
            sections.append("== 各订阅最近一次测速诊断 ==\n（暂无）")
        } else {
            let body = perProfileReports
                .map { "【\($0.profile)】\n\($0.text)" }
                .joined(separator: "\n\n")
            sections.append("== 各订阅最近一次测速诊断 ==\n" + body)
        }
        // Repair attempts (v0.2.58): what the repair flows
        // already tried, so the user (and the next diagnosis)
        // does not repeat them blindly.
        sections.append("== 修复记录 ==\n" + (AppCore.lastRepairAttemptsText() ?? "暂无记录（尚未尝试修复）"))
        // Idle-shutdown memory notes (v0.2.243): RSS before /
        // after / +30 s of each in-app core shutdown, so the
        // release the idle shutdown actually achieved is visible
        // in the export instead of living only in a transient
        // Dashboard number.
        sections.append("== 闲置停核心内存记录 ==\n" + (AppCore.lastIdleShutdownMemoryText() ?? "暂无记录（尚未闲置停过核心）"))
        // Connection diagnostics (v0.2.60, upstream 0c9788f): failed
        // dials with the core's error text, and recently ended
        // connections with their end reason and final totals —
        // set by LogsView from ConnectionStore before exporting.
        if let connectionDiagnosticText, !connectionDiagnosticText.isEmpty {
            sections.append("== 连接诊断 ==\n" + connectionDiagnosticText)
        }
        let tunnel = TunnelManager.shared
        sections.append("== 系统 VPN 状态 ==\n状态码：\(tunnel.status.rawValue)\n启动错误：\(tunnel.lastError ?? "无")\n系统断开错误：\(tunnel.lastSystemDisconnectError ?? "暂未获取")")
        sections.append("== VPN 启动诊断 ==\n" + (TunnelManager.shared.lastStartupDiagnostic() ?? "暂无最近的 VPN 启动诊断（扩展未写入或已超过 1 小时）"))
        if let lastError {
            sections.append("== 日志拉取错误 ==\n\(lastError)")
        }
        // Failed validation bake (v0.2.196): ProfileStore keeps
        // the exact bytes that failed configValidate at
        // profiles/.scoped-validate-last-failed.yaml (v0.2.194);
        // until now no UI exposed it, so a "line N" refusal could
        // never be inspected afterwards. Append it here when
        // present so the next failure ships its bytes in the
        // export. (The whole export passes through
        // redactForExport below, so tokens in the baked config are
        // hidden like everywhere else.)
        if let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID),
           let failedBake = try? String(
               contentsOf: container.appendingPathComponent("profiles/.scoped-validate-last-failed.yaml"),
               encoding: .utf8), !failedBake.isEmpty {
            sections.append("== 上次校验失败的烘焙配置 ==\n" + failedBake)
        } else {
            sections.append("== 上次校验失败的烘焙配置 ==\n（暂无记录——尚未校验失败过，或失败文件未写入）")
        }
        sections.append("注：订阅链接中的 token / 密码等敏感信息已在导出时隐藏。")
        return Self.redactForExport(sections.joined(separator: "\n\n"))
    }

    /// Writes fullExportText to a timestamped .log file in tmp
    /// and returns its URL for the share sheet.
    /// v0.2.239 (L6): the name is upstream's logFileName —
    /// `FlClash_YYYY-MM-DD.log` (.log, date only), not our
    /// `concord-logs-YYYYMMDD-HHmmss.txt`.
    func exportLogFile() throws -> URL {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlClash_\(stamp.string(from: Date())).log")
        try fullExportText.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Full date-time for the export (the on-screen time is
    /// HH:mm:ss only; a bug report needs the date too).
    private static func fullTimestamp(_ epochMillis: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(epochMillis) / 1000)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    /// Native iOS VPN diagnostic logs (upstream logs.dart
    /// readVpnDiagnosticLogs + the iOS-only sync button): rows read
    /// from the extension's diagnostic files in the App Group —
    /// vpn-diagnostics.json (stage / packets / times, written at
    /// "running", refreshed on the watchdog tick) and
    /// vpn-startup.json (the startup record). Upstream also reads
    /// vpn-memory.json(.previous); our extension writes no such
    /// file, so there is nothing to read for it. Replaced wholesale
    /// on every refresh (the files are snapshots, not a history —
    /// merging them into `entries` would grow a new row on every
    /// watchdog tick as updatedAt moves). The Logs page renders them
    /// above the core log list, like upstream prepends them.
    @Published var vpnDiagnosticEntries: [ConcordLogEntry] = []

    /// Reads the extension's diagnostic files into log rows.
    /// Returns [] when neither file exists or neither parses.
    static func readVpnDiagnosticLogs() -> [ConcordLogEntry] {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID) else { return [] }
        var rows: [ConcordLogEntry] = []
        // vpn-startup.json: {id, stage, detail?, date} — the record
        // TunnelManager.lastStartupDiagnostic() reads.
        if let data = try? Data(contentsOf: container.appendingPathComponent("vpn-startup.json")),
           let record = try? JSONDecoder().decode(TunnelStartupDiagnosticRecord.self, from: data) {
            var selected: [String: Any] = ["id": record.id, "stage": record.stage]
            if let detail = record.detail, !detail.isEmpty { selected["detail"] = detail }
            if let json = Self.compactJSON(selected) {
                rows.append(ConcordLogEntry(
                    level: "info",
                    time: Int64(record.date.timeIntervalSince1970 * 1000),
                    text: "[VPN][vpn-startup.json] \(json)"))
            }
        }
        // vpn-diagnostics.json: {stage, pid, startedAt, updatedAt,
        // packetsIn, packetsOut, packetsDroppedFull,
        // lastCoreMessageAt} — written by PacketTunnelProvider.
        // v0.2.174 (D3): the extension health telemetry keys
        // (lastRpcReplyAt, pendingRpc, adoptedTunFd,
        // tunStartResult, tunStartAt, lastTrafficTotals,
        // lastTrafficEventAt, snapshotFlushTimerAlive,
        // zeroTrafficRestartAttempted, extensionCpuPct,
        // hottestThreads) ride along in the same row.
        // v0.2.197 (P1): the 1 s fast-sample keys (thermalState,
        // thermalTransitions, peakFastCpuPct, peakFastCpuAt,
        // peakFastThermalState, tunRxPacketsPerSec, bytesInPerSec,
        // bytesOutPerSec, recentFastSamples) ride along too, so the
        // heat question is answerable from the export alone.
        if let data = try? Data(contentsOf: container.appendingPathComponent("vpn-diagnostics.json")),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            var selected: [String: Any] = [:]
            for key in ["stage", "pid", "startedAt", "updatedAt", "packetsIn", "packetsOut", "packetsDroppedFull", "lastCoreMessageAt", "memoryMB", "peakMemoryMB", "lastRpcReplyAt", "pendingRpc", "adoptedTunFd", "tunStartResult", "tunStartAt", "lastTrafficTotals", "lastTrafficEventAt", "snapshotFlushTimerAlive", "zeroTrafficRestartAttempted", "extensionCpuPct", "hottestThreads", "thermalState", "thermalTransitions", "peakFastCpuPct", "peakFastCpuAt", "peakFastThermalState", "tunRxPacketsPerSec", "bytesInPerSec", "bytesOutPerSec", "recentFastSamples"] {
                if let value = json[key] { selected[key] = value }
            }
            let time = (json["updatedAt"] as? Int64) ?? (json["startedAt"] as? Int64) ?? Int64(Date().timeIntervalSince1970 * 1000)
            if let text = Self.compactJSON(selected) {
                rows.append(ConcordLogEntry(
                    level: "info",
                    time: time,
                    text: "[VPN][vpn-diagnostics.json] \(text)"))
            }
        }
        return rows
    }

    /// Running-state diagnostics history for the export
    /// (v0.2.194): peakExtensionCpuPct / peakExtensionCpuAt /
    /// peakHottestThreads / runningSnapshots from
    /// vpn-diagnostics.json, written by the extension on every
    /// diagnostics write (including "stopped"). Nil when the file
    /// is missing or carries no history keys (older build, or a
    /// run that never produced a running sample).
    /// v0.2.197 (P1): also renders the 1 s fast-sample peak,
    /// the thermal state + its transitions, the latest packet /
    /// byte rates, and the last 5 fast samples.
    static func readVpnDiagnosticsHistoryText() -> String? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID),
              let data = try? Data(contentsOf: container.appendingPathComponent("vpn-diagnostics.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var lines: [String] = []
        if let peak = json["peakExtensionCpuPct"] as? Double, peak > 0 {
            let peakAt = (json["peakExtensionCpuAt"] as? Int64).map { Self.fullTimestamp($0) } ?? "未知时间"
            let peakHottest = json["peakHottestThreads"] as? String ?? "—"
            lines.append("运行态峰值 CPU：\(String(format: "%.0f%%", peak))（\(peakAt)，最热线程：\(peakHottest)）")
            if let snapshots = json["runningSnapshots"] as? [[String: Any]], !snapshots.isEmpty {
                lines.append("最近运行态采样（30s 间隔，最多 3 条）：")
                for snap in snapshots {
                    let at = (snap["updatedAt"] as? Int64).map { Self.fullTimestamp($0) } ?? "未知时间"
                    let cpu = (snap["extensionCpuPct"] as? Double).map { String(format: "%.0f%%", $0) } ?? "—"
                    let hottest = snap["hottestThreads"] as? String ?? "—"
                    let mem = (snap["memoryMB"] as? Int).map { "\($0) MB" } ?? "—"
                    lines.append("[\(at)] CPU \(cpu)，最热线程：\(hottest)，内存 \(mem)")
                }
            }
        }
        if let fastPeak = json["peakFastCpuPct"] as? Double, fastPeak > 0 {
            let at = (json["peakFastCpuAt"] as? Int64).map { Self.fullTimestamp($0) } ?? "未知时间"
            let thermal = json["peakFastThermalState"] as? String ?? "—"
            lines.append("1s 峰值 CPU：\(String(format: "%.0f%%", fastPeak))（\(at)，热状态：\(thermal)）")
        }
        if let thermal = json["thermalState"] as? String {
            lines.append("当前热状态：\(thermal)")
        }
        if let transitions = json["thermalTransitions"] as? [[String: Any]], !transitions.isEmpty {
            let parts = transitions.map { item -> String in
                let at = (item["at"] as? Int64).map { Self.fullTimestamp($0) } ?? "未知时间"
                return "[\(at)] \(item["state"] as? String ?? "—")"
            }
            lines.append("热状态变化：\(parts.joined(separator: "，"))")
        }
        if let rx = json["tunRxPacketsPerSec"] as? Double {
            let down = (json["bytesInPerSec"] as? Double).map { String(format: "%.1f KB/s", $0 / 1024) } ?? "—"
            let up = (json["bytesOutPerSec"] as? Double).map { String(format: "%.1f KB/s", $0 / 1024) } ?? "—"
            lines.append("最新速率：包 \(String(format: "%.0f", rx))/s，下行 \(down)，上行 \(up)")
        }
        if let samples = json["recentFastSamples"] as? [[String: Any]], !samples.isEmpty {
            lines.append("最近 1s 采样（最多 5 条）：")
            for snap in samples.suffix(5) {
                let at = (snap["at"] as? Int64).map { Self.fullTimestamp($0) } ?? "未知时间"
                let cpu = (snap["cpuPct"] as? Double).map { String(format: "%.0f%%", $0) } ?? "—"
                let thermal = snap["thermalState"] as? String ?? "—"
                let rx = (snap["tunRxPacketsPerSec"] as? Double).map { String(format: "%.0f/s", $0) } ?? "—"
                lines.append("[\(at)] CPU \(cpu)，热状态：\(thermal)，包 \(rx)")
            }
        }
        guard !lines.isEmpty else { return nil }
        return lines.joined(separator: "\n")
    }

    /// One-line JSON for a VPN diagnostic row, redacted like the
    /// export (no subscription URLs or tokens ever leave the device
    /// inside these rows).
    private static func compactJSON(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              var text = String(data: data, encoding: .utf8) else { return nil }
        text = redactForExport(text)
        return text
    }
    /// Hides credential-looking values before a log leaves the
    /// device: query/form values after token/secret/password/auth/
    /// api-key names, and the password part of user:password@ in
    /// URLs (subscription links). Everything else is left verbatim
    /// — the point of the export is the real error text.
    static func redactForExport(_ text: String) -> String {
        let patterns = [
            "([?&](token|secret|password|passwd|auth|api[-_]?key|access[-_]?key)[=:])[^&\\s]*",
            "(://[^/\\s:]+:)[^@\\s]*(@)",
        ]
        var result = text
        for (index, pattern) in patterns.enumerated() {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let template = index == 0 ? "$1[已隐藏]" : "$1[已隐藏]$2"
            result = regex.stringByReplacingMatches(
                in: result, range: NSRange(result.startIndex..., in: result), withTemplate: template)
        }
        return result
    }

    /// Reads the live log stream from whichever core is actually
    /// running. FlClash runs the core in-process, so its log stream
    /// is always there; ours has two cores — the extension's (VPN
    /// on) and the app-side core's (VPN off, booted by a delay test
    /// or CA generation). The old code only ever read the
    /// extension's snapshot file, so with the VPN off the list was
    /// always empty even while the app core was up and logging
    /// (IMG_1162). With the VPN off the app-core buffer is read
    /// even when its session is down (v0.2.49: the buffer survives
    /// a torn-down session, so a failed boot's logs stay readable);
    /// the lazy subscribe only runs while a session is up. When
    /// neither core ever ran there is nothing to read: keep the
    /// entries we have, clear any stale error, and let the Logs
    /// page show the persisted diagnostics.
    @MainActor
    func refresh() async {
        // v0.2.249 (S-P18): 日志捕获 off stops app-side collection,
        // not just the Tools entry. When openLogs is off this returns
        // immediately and drops any retained entries, so nothing is
        // pulled, merged or kept in memory while capture is off;
        // turning it back on repopulates on the next tick. Honest
        // limit: the core-side log buffer (AppCore log.watch +
        // the extension's snapshot file) still accumulates while
        // off — only the app-side pull/merge/publish stops here.
        // Stopping the core stream itself would need unsubscribing
        // log.watch in AppCore, which is out of this change.
        guard SettingsStore.savedOpenLogs() else {
            if !entries.isEmpty || !vpnDiagnosticEntries.isEmpty || !warnings.isEmpty
                || heldEntries != nil || heldVpnRows != nil {
                entries = []
                vpnDiagnosticEntries = []
                warnings = []
                heldEntries = nil
                heldVpnRows = nil
            }
            return
        }
        guard !refreshInFlight else { return }
        refreshInFlight = true
        defer { refreshInFlight = false }
        do {
            let fresh: [ConcordLogEntry]
            if TunnelManager.shared.isRunning {
                fresh = try await client.logEntries()
                // v0.2.193 (J4): same change-only guard for the
                // warnings — ConcordWarning is Equatable now.
                let freshWarnings = try await client.lastWarnings()
                if warnings != freshWarnings { warnings = freshWarnings }
            } else {
                // Lazily (re-)subscribe if the boot-time subscribe
                // failed or the session restarted since; the call
                // is a no-op when a sub already exists — and only
                // runs while a session is up.
                if AppCore.shared.isRunning {
                    try? await AppCore.shared.subscribeLogWatch()
                }
                fresh = await AppCore.shared.logEntries()
                if AppCore.shared.isRunning {
                    let freshWarnings = (try? await AppCore.shared.lastWarnings()) ?? []
                    if warnings != freshWarnings { warnings = freshWarnings }
                } else if !warnings.isEmpty {
                    warnings = []
                }
            }
            // v0.2.205: the merge + the diagnostic file read run off
            // the MainActor (the v0.2.193 J6 / v0.2.172
            // detached-compute pattern) — they used to build the
            // dict + sort up to 500 entries AND re-read two files
            // synchronously (readVpnDiagnosticLogs: Data(contentsOf:)
            // + JSON decode) inline here, on the main thread, every
            // second, and the cost grows with the session. Snapshot
            // the inputs first, compute in a detached task, apply
            // back here.
            let currentEntries = entries
            let computed = await Task.detached(priority: .userInitiated) {
                (capped: Self.mergeLogEntries(current: currentEntries, fresh: fresh),
                 vpnRows: Self.readVpnDiagnosticLogs())
            }.value
            // Native iOS VPN diagnostic logs (L-M1): re-read on every
            // refresh — the files are snapshots the extension rewrites,
            // and the Logs page's 1 s poll + refresh button are the
            // reload path (upstream reloads them on resume and via its
            // iOS-only sync button; the refresh button here does both).
            // v0.2.193 (J4): change-only publish — the unconditional
            // assign re-rendered the Logs list every second while
            // scrolling. ConcordLogEntry is Equatable.
            // v0.2.241: while the user has scrolled away from the
            // newest (following == false) the merged list is HELD,
            // not published — publishing it would prepend rows above
            // the viewport every second and push the visible rows
            // down under the finger, which is why the page felt
            // frozen ("往下滑不了") even after v0.2.239 removed the
            // scroll anchor. Upstream LogListController.setLogs +
            // retainTrimmedHead does the same: a paused list keeps
            // its old head until the user scrolls back to the end.
            // Exception: when the filtered list is empty there is
            // nothing on screen to disturb, so publish normally —
            // otherwise a level picked while paused (e.g. debug,
            // 0 rows) would stay empty forever even as matching
            // rows arrive, with no list to scroll back on.
            if following || filtered.isEmpty {
                if vpnDiagnosticEntries != computed.vpnRows { vpnDiagnosticEntries = computed.vpnRows }
                // The stream replays the buffered entries; keep the newest
                // copy of each (id = time + text) and sort oldest first.
                // v0.2.175 (S7): cap at the newest 500 (the extension
                // side caps the same way) — the merge never removed
                // entries, so the list grew without bound over a
                // session and every refresh re-sorted + republished
                // the whole thing. The Logs page itself is untouched
                // (the user's bug-report channel); only unseen old
                // rows past the cap are dropped. ConcordLogEntry is
                // Equatable, so the publish is skipped when nothing
                // moved (the Logs page polls this every second).
                if entries != computed.capped { entries = computed.capped }
            } else {
                heldVpnRows = computed.vpnRows
                heldEntries = computed.capped
            }
            if lastError != nil { lastError = nil }
        } catch {
            let message = error.localizedDescription
            if lastError != message { lastError = message }
        }
    }

    /// The dict-merge + sort + cap, pure (values in, values out) so
    /// it can run in a detached task (v0.2.205). Same merge as
    /// before: the stream replays the buffered entries; keep the
    /// newest copy of each (id = time + text) and sort oldest first.
    private static func mergeLogEntries(
        current: [ConcordLogEntry], fresh: [ConcordLogEntry]
    ) -> [ConcordLogEntry] {
        var merged = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
        for entry in fresh { merged[entry.id] = entry }
        let sorted = merged.values.sorted { $0.time < $1.time }
        return sorted.count > 500 ? Array(sorted.suffix(500)) : sorted
    }
}
