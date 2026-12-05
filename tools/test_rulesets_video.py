#!/usr/bin/env python3
"""Ruleset-video contracts and optional production Swift validation tests.

--source-only requires only Python. Default mode additionally compiles the exact
explicitly marked Foundation validator used by ProvidersView when swiftc exists.
No closing-brace slicing, reimplemented Python URL validator, or UIKit mocks.
"""
from __future__ import annotations

import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SETTINGS = ROOT / "ConcordiOS/Views/SettingsView.swift"
STORE = ROOT / "ConcordiOS/Models/ClashProviderStore.swift"
SOURCE_ONLY = False


def marked(source: str, begin: str, end: str) -> str:
    """Only explicit, unique full-line production boundaries are accepted."""
    lines = source.splitlines(keepends=True)
    starts = [i for i, line in enumerate(lines) if line.strip() == begin]
    ends = [i for i, line in enumerate(lines) if line.strip() == end]
    if len(starts) != 1 or len(ends) != 1 or ends[0] <= starts[0]:
        raise AssertionError(f"Missing/nonunique/reversed production boundaries: {begin}")
    return "".join(lines[starts[0] + 1 : ends[0]])


def providers_section(source: str) -> str:
    begin = "// MARK: - Providers (rule-set library; ToolsView.advancedProviders)"
    end = "// MARK: - Resources (FlClash: ResourcesView, lib/views/resources.dart)"
    if source.count(begin) != 1 or source.count(end) != 1:
        raise AssertionError("Providers/Resources section boundaries changed; review scope")
    return source.split(begin, 1)[1].split(end, 1)[0]


class RulesetsSourceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = SETTINGS.read_text()
        cls.section = providers_section(cls.source)
        cls.store = STORE.read_text()

    def test_exact_entry_and_empty_page(self):
        self.assertIn("struct ProvidersView: View", self.section)
        self.assertIn('Text("暂无规则集")', self.section)
        self.assertIn('if items.isEmpty', self.section)
        self.assertIn('systemName: "plus.circle"', self.section)
        for title in ("从零开始", "通过URL导入", "通过文件导入"):
            self.assertIn(f'Label("{title}"', self.section)
        for legacy in ("providers.section.importLink", "providers.section.sideload", "VPN 隧道未运行", "只下载文本内容", "请先在下方"):
            self.assertNotIn(legacy, self.section)

    def test_real_record_and_core_inventory_both_remain(self):
        for contract in ("clashProviderStore.providers", "ruleStore.ruleProviders", "RulesetLibraryItem(record:", "downloadContent(for:", "updateProviderThrowing", "requestDelete", ".onMove", "selectedIDs", "savedOrder"):
            self.assertIn(contract, self.section)
        self.assertIn('Core', self.section)
        self.assertNotIn("ConcordProviderInfo(", self.section, "Library rows must not fabricate core providers")

    def test_shared_fullscreen_editor_and_existing_content(self):
        for contract in ("LibraryTextEditorPage(initialName:", ".navigationDestination(isPresented: $showEditor)", "await saveEditor", "let creationID = UUID()", "draft.creationID", "readText(item)", "nameEditable:"):
            self.assertIn(contract, self.section)
        self.assertIn('规则集内容不能为空', self.section)
        self.assertNotIn('TextEditor(text: $sideLoadText)', self.section)
        self.assertIn("try await client.providerSideLoad", self.section)
        self.assertIn("existsInCore", self.section, "sideLoad is not a create API")

    def test_url_sheet_focus_validation_and_batch_retry(self):
        for contract in (".presentationDetents([.medium, .large])", ".presentationDragIndicator(.visible)", "@FocusState", "focus = .url", 'Text("每行一个URL")', 'TextField("可选"', 'TextField("必填"', "invalidURL ? Color.red", "UpstreamErrorBanner(message: error)", "failedURLs.map", "result.failedURLs", "RulesetImportValidation.urls"):
            self.assertIn(contract, self.section)
        self.assertIn('timeoutInterval: 30', self.section)
        self.assertIn('(200...299).contains(http.statusCode)', self.section)
        self.assertIn('contains("text/html")', self.section)

    def test_original_file_bytes_and_security_scope(self):
        for contract in ("startAccessingSecurityScopedResource()", "stopAccessingSecurityScopedResource()", "let data = try Data(contentsOf: url)", "bytes: data", "try store.saveContent(bytes, for: record)"):
            self.assertIn(contract, self.section)
        self.assertNotIn("String(decoding:", self.section, "Binary rule files must never be lossy-decoded")
        self.assertIn("func saveContent(_ data: Data, for provider: ClashProvider) throws", self.store)
        self.assertIn("let encoded = try JSONEncoder().encode(next)", self.store)
        self.assertIn("try encoded.write(to: indexURL, options: .atomic)", self.store)
        self.assertIn("try writeContent(data, for: provider)", self.store)
        self.assertIn("previousContent", self.store)
        self.assertIn("Self.ioLock.lock()", self.store)

    def test_reference_update_and_honest_apply_failures(self):
        for contract in ("linkedClashProviderId == recordID", ".action == .ruleSet", "nameserverPolicy", "proxyServerNameserverPolicy", "reapplyActiveForRuleProviderRecord", "renameIssue", "规则集已保存，但应用失败", "profileStore.lastError = nil"):
            self.assertIn(contract, self.section)
        self.assertIn("文件已保存，但应用失败", self.section)
        self.assertNotIn("TunnelManager.shared.isRunning else { return", self.section)

    def test_unrelated_settings_sections_are_byte_identical(self):
        # Frozen from remote 6d869c1, not HEAD (which becomes this new file in CI).
        begin = "// MARK: - Providers (rule-set library; ToolsView.advancedProviders)"
        end = "// MARK: - Resources (FlClash: ResourcesView, lib/views/resources.dart)"
        self.assertEqual(hashlib.sha256(self.source.split(begin, 1)[0].encode()).hexdigest(),
                         "fd289b310901ef252a24c2fe6f4823e58bb8ceca6ed494d038a003c596ee4cc1")
        self.assertEqual(hashlib.sha256(self.source.split(end, 1)[1].encode()).hexdigest(),
                         "061cd36512aabd7086e595a9d21a9dbc5ba38839c8697488a9d89d13fc834211")

    def test_production_validation_block_exists(self):
        block = marked(self.source, "// RULESET_VALIDATION_BEGIN", "// RULESET_VALIDATION_END")
        self.assertIn("private enum RulesetImportValidation", block)
        self.assertIn('components.user == nil, components.password == nil', block)
        self.assertIn('["http", "https"].contains(scheme)', block)


SWIFT_CHECKS = r'''
func check(_ value: Bool, _ label: String) {
    if !value { fatalError("Ruleset validation failed: " + label) }
}
func rejects(_ body: () throws -> Void) -> Bool {
    do { try body(); return false } catch { return true }
}
check((try! RulesetImportValidation.url(" https://example.com/rules.yaml?q=a#tag ")).host == "example.com", "trimmed HTTPS")
check((try! RulesetImportValidation.url("HTTP://example.com/rules")).scheme?.lowercased() == "http", "HTTP exact scheme")
for bad in ["", "file:///tmp/a", "httpx://example.com/a", "ftp://example.com/a", "https:///", "https://user:password@example.com/a", "https://example.com/a b", "https://example.com/a\nb", "https://example.com:0/a", "https://example.com:65536/a"] {
    check(rejects { _ = try RulesetImportValidation.url(bad) }, "reject " + bad)
}
let batch = try! RulesetImportValidation.urls("https://a.test/a.yaml\r\n\nhttps://b.test/b.mrs\nhttps://a.test/a.yaml", batch: true)
check(batch.count == 2 && batch[1].lastPathComponent == "b.mrs", "CRLF, empty lines, dedup, stable order")
check(rejects { _ = try RulesetImportValidation.urls("https://a.test\nhttps://b.test", batch: false) }, "single cannot hide extra URLs")
check(rejects { _ = try RulesetImportValidation.urls("https://a.test\nnot-a-url", batch: true) }, "all URLs validated before any import")
check(rejects { _ = try RulesetImportValidation.urls(" \n\r\n", batch: true) }, "empty batch")
check(RulesetImportValidation.nameIssue("中文😀", existing: []) == nil, "Unicode name")
for bad in ["", "..", ".", "a/b", "a\\b", "a,b", "a\nb"] {
    check(RulesetImportValidation.nameIssue(bad, existing: []) != nil, "reject name " + bad)
}
check(RulesetImportValidation.nameIssue("a", existing: ["a"]) != nil, "duplicate name")
check(RulesetImportValidation.nameIssue("a", existing: ["a"], excluding: "a") == nil, "retain own name")
check(RulesetImportValidation.nameIssue(String(repeating: "a", count: 129), existing: []) != nil, "name limit")
check(RulesetImportValidation.uniqueName("test", existing: ["test", "test-2"]) == "test-3", "unique suffix")
check(RulesetImportValidation.uniqueName(" ", existing: []) == "ruleset", "fallback stem")
check(RulesetImportValidation.nameIssue(RulesetImportValidation.uniqueName("bad/name,", existing: []), existing: []) == nil, "safe derived name")
print("Production Swift URL/batch/name validation passed")
'''


class ProductionSwiftTests(unittest.TestCase):
    def test_production_url_batch_name(self):
        if SOURCE_ONLY:
            self.skipTest("--source-only: Swift execution explicitly disabled")
        compiler = shutil.which("swiftc")
        if not compiler:
            self.fail("swiftc is required; use --source-only to explicitly skip production Swift checks")
        production = marked(SETTINGS.read_text(), "// RULESET_VALIDATION_BEGIN", "// RULESET_VALIDATION_END")
        with tempfile.TemporaryDirectory(prefix="rulesets-swift-") as directory:
            source = Path(directory) / "main.swift"
            executable = Path(directory) / "rulesets-validation"
            source.write_text("import Foundation\n" + production + "\n" + SWIFT_CHECKS)
            subprocess.run([compiler, str(source), "-o", str(executable)], check=True, timeout=180)
            subprocess.run([str(executable)], check=True, timeout=30)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-only", action="store_true", help="Run source contracts only; do not require Swift")
    args = parser.parse_args()
    SOURCE_ONLY = args.source_only
    unittest.main(argv=[__file__], verbosity=2)
