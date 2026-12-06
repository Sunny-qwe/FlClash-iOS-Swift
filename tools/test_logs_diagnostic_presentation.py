#!/usr/bin/env python3
"""Source-only regression checks for historical VPN diagnostic presentation.

This test reads Swift source as text. It never executes, parses, type-checks,
compiles or builds Swift, and cannot validate SwiftUI presentation on a device.
Run explicitly with: python3 tools/test_logs_diagnostic_presentation.py --source-only
"""
from pathlib import Path
import argparse
import hashlib
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
VIEW = (ROOT / "ConcordiOS/Views/LogsView.swift").read_text(encoding="utf-8")
STORE_BYTES = (ROOT / "ConcordiOS/Models/LogStore.swift").read_bytes()
STORE = STORE_BYTES.decode("utf-8")
# Captured before editing LogsView: the entire store, including fullExportText,
# persisted JSON readers, filtering, warning handling and refresh, stays intact.
ORIGINAL_LOG_STORE_SHA256 = "b1aba534c37b8f992996b96875006bc0d0bb1524959186eb3b9a28a26250cf8a"


def between(text, start, end):
    if text.count(start) != 1 or text.count(end) != 1:
        raise AssertionError(f"Source boundary must be unique: {start!r}, {end!r}")
    return text.split(start, 1)[1].split(end, 1)[0]


def digest(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


MAIN = between(VIEW, "struct LogsView: View {", "/// Saved VPN snapshots are shown in full here")
CONTENT = between(MAIN, "\n    var body: some View {", "        .overlay(alignment: .topTrailing) {")
SHEET = between(VIEW, "private struct VPNDiagnosticsSheet: View {", "/// Floating scrollbar with a time hint")


class DiagnosticPresentationSourceTests(unittest.TestCase):
    def test_core_rows_and_empty_state_are_independent_of_snapshots(self):
        self.assertIn("if logStore.filtered.isEmpty {", CONTENT)
        self.assertNotIn("vpnDiagnosticEntries", CONTENT)
        self.assertNotIn("VPN 诊断日志", VIEW)
        self.assertIn("persistedDiagnosticsView\n                        compactEmptyStateView", CONTENT)
        self.assertIn("ForEach(displayedEntries) { entry in", CONTENT)
        self.assertIn("LogRowView(entry: entry, selectedEntry: $selectedEntry)", CONTENT)
        self.assertIn("private var displayedEntries: [ConcordLogEntry] {\n        Array(logStore.filtered.reversed())\n    }", MAIN)

    def test_more_menu_always_offers_diagnostics(self):
        menu = between(MAIN, 'UpstreamBarButtonMenu(systemName: "ellipsis"', "                // No clear button:")
        self.assertIn('label: "更多"', menu)
        self.assertIn("showVPNDiagnostics = true", menu)
        self.assertIn('Label("VPN 诊断", systemImage: "stethoscope")', menu)
        self.assertIn('Label("导出日志", systemImage: "square.and.arrow.up")', menu)
        self.assertIn("ForEach(LogLevel.allCases)", menu)
        self.assertNotIn("vpnDiagnosticEntries.isEmpty", menu)

    def test_dedicated_sheet_uses_existing_store_rows(self):
        self.assertIn("@State private var showVPNDiagnostics = false", MAIN)
        self.assertIn(".sheet(isPresented: $showVPNDiagnostics) {\n                VPNDiagnosticsSheet(entries: logStore.vpnDiagnosticEntries)", MAIN)
        self.assertEqual(MAIN.count("logStore.vpnDiagnosticEntries"), 1)
        self.assertIn("let entries: [ConcordLogEntry]", SHEET)
        self.assertIn("ForEach(entries) { entry in", SHEET)
        self.assertIn("if entries.isEmpty {", SHEET)
        self.assertIn('Text("暂无 VPN 诊断记录")', SHEET)

    def test_history_notice_original_timestamp_level_and_full_text(self):
        for required in [
            "最近保存的历史快照", "时间为原始记录时间", "不代表当前 VPN 运行状态",
            "不表示新发生的报错", "诊断仍保留在完整日志导出中",
            'formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"',
            'Text("时间：\\(Self.timestamp(entry.time))")',
            'Text("等级：\\(entry.level)")', "Text(entry.text)",
            ".textSelection(.enabled)", ".fixedSize(horizontal: false, vertical: true)",
        ]:
            self.assertIn(required, SHEET)
        for forbidden in [".lineLimit(", "LogPayload.parse", ".prefix(", ".uppercased()", ".lowercased()"]:
            self.assertNotIn(forbidden, SHEET)

    def test_sheet_scrolls_closes_and_never_opens_nested_detail(self):
        for required in ["NavigationStack {", "ScrollView {", "@Environment(\\.dismiss)",
                         'Button("关闭")', "dismiss()", '.navigationTitle("VPN 诊断")']:
            self.assertIn(required, SHEET)
        for forbidden in [".sheet(", "selectedEntry", "LogRowView(", "LogEntryDetailView(",
                          "levelFilter", "searchText", ".task", "Timer.publish", ".onAppear"]:
            self.assertNotIn(forbidden, SHEET)
        self.assertIn(".sheet(item: $selectedEntry) { entry in\n                LogEntryDetailView(entry: entry)", MAIN)
        self.assertEqual(VIEW.count(".task {"), 1)
        self.assertEqual(VIEW.count("Timer.publish(every:"), 1)

    def test_existing_core_rows_and_warning_error_rendering_are_byte_unchanged(self):
        rows = between(VIEW, "    private struct LogRowView: View {", "/// Saved VPN snapshots are shown in full here")
        self.assertEqual(digest(rows), "e28f486cbf4b15756ec3cc9ab407e900b2dc653ae94a7a4d0117e4cd1a739134")
        tail = VIEW.split("/// Floating scrollbar with a time hint", 1)[1]
        self.assertEqual(digest(tail), "0ba55b2161afdf0e552e023ce70306da641d38674410ba5af4c883c1ab47b249")
        for required in ["logStore.setFollowing(following)", "LogsFloatingScrollbar(entries: displayedEntries, proxy: proxy)",
                         "LogsDockedSearchBar(text: $logStore.searchText", "settingsStore.save()",
                         "await settingsStore.applyGeneralToCore()", "scrollToNewestOnce(proxy)"]:
            self.assertIn(required, MAIN)

    def test_boot_delay_reports_export_and_existing_cleanup_are_byte_unchanged(self):
        reports = between(VIEW, "    private func loadPersistedReports() {", "    /// Levels offered by the filter popup")
        self.assertEqual(digest(reports), "5d98f3c9e182856168bbf78816f120bef52b89da279c3d44d507126b1765bc38")
        self.assertEqual(MAIN.count("loadPersistedReports()"), 3)  # refresh, page task, declaration
        self.assertIn(".onDisappear { showFilterPopup = false }", MAIN)

    def test_log_store_full_export_and_both_json_readers_are_byte_unchanged(self):
        self.assertEqual(hashlib.sha256(STORE_BYTES).hexdigest(), ORIGINAL_LOG_STORE_SHA256)
        export = between(STORE, "    var fullExportText: String {", "    /// Writes fullExportText")
        self.assertIn("let vpnRows = Self.readVpnDiagnosticLogs()", export)
        self.assertIn('sections.append("== VPN 诊断 ==\\n" + lines.joined(separator: "\\n"))', export)
        self.assertIn("Self.readVpnDiagnosticsHistoryText()", export)
        for name in ["vpn-startup.json", "vpn-diagnostics.json"]:
            self.assertIn(f'appendingPathComponent("{name}")', STORE)
            self.assertIn(f"[VPN][{name}]", STORE)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-only", action="store_true", help="Required: explicit non-Swift source assertions only")
    args = parser.parse_args()
    if not args.source_only:
        parser.error("--source-only is required; this test has no Swift execution/build mode")
    print("SOURCE-ONLY: Python text/hash assertions; NON-Swift execution, no parsing/compilation/build or device UI tests.", flush=True)
    unittest.main(argv=[sys.argv[0]], verbosity=2)
