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
        for contract in ("clashProviderStore.providers", "ruleStore.ruleProviders", "RulesetLibraryItem(record:", "downloadContentIfStillExists(for:", "updateProviderThrowing", "requestDelete", ".onMove", "selectedIDs", "savedOrder"):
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
        self.assertIn('RulesetContentStorage.validateDownload(data,', self.section)
        self.assertIn('(200...299).contains(statusCode)', self.store)
        self.assertIn('contains("text/html")', self.store)

    def test_original_file_bytes_and_security_scope(self):
        for contract in ("startAccessingSecurityScopedResource()", "stopAccessingSecurityScopedResource()", "let data = try Data(contentsOf: url)", "bytes: data", "try store.saveContent(bytes, for: record)"):
            self.assertIn(contract, self.section)
        self.assertNotIn("String(decoding:", self.section, "Binary rule files must never be lossy-decoded")
        self.assertIn("func saveContent(_ data: Data, for provider: ClashProvider) throws", self.store)
        self.assertIn("let encoded = try JSONEncoder().encode(next)", self.store)
        self.assertIn("try encodedIndex.write(to: indexURL, options: .atomic)", self.store)
        self.assertIn("try RulesetContentStorage.save(data, record: provider", self.store)
        self.assertIn("try readIndex(at: indexURL, as: [Record].self)", self.store)
        self.assertIn("nsError.code == NSFileReadNoSuchFileError", self.store)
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

    def test_strict_storage_and_reference_boundaries(self):
        storage = marked(self.store, "// RULESET_STORAGE_BEGIN", "// RULESET_STORAGE_END")
        references = marked(self.source, "// RULESET_REFERENCE_MUTATION_BEGIN", "// RULESET_REFERENCE_MUTATION_END")
        self.assertIn("lock.lock()", storage)
        self.assertIn("defer { lock.unlock() }", storage)
        self.assertIn("guard let index = next.firstIndex", storage)
        self.assertIn("RulesetContentStorage.updateIfPresent(data", self.store)
        self.assertIn("custom.subRules[subIndex].rules[ruleIndex].ruleProvider = newName", references)
        self.assertIn("let existing = before.validate()", references)
        self.assertIn("return after.validate().filter", references)
        self.assertIn("RulesetReferenceMutation.newValidationIssues(before: custom, after: proposed)", self.section)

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


SWIFT_STORAGE_CHECKS = r'''
struct DiskRecord: Codable, Identifiable, Equatable {
    var id: UUID
    var label: String
}
func runStorageChecks() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let index = root.appendingPathComponent("index.json")
    let content = root.appendingPathComponent("content/rules")
    let lock = NSRecursiveLock()
    let binary = Data([0x28, 0xb5, 0x2f, 0xfd, 0, 0xff, 0x80])
    let first = DiskRecord(id: UUID(), label: "original")
    _ = try RulesetContentStorage.save(binary, record: first, indexURL: index, contentURL: content, lock: lock)
    check(try Data(contentsOf: content) == binary, "binary bytes unchanged")
    let snapshot = try Data(contentsOf: index)
    check(try RulesetContentStorage.readIndex(at: index, as: [DiskRecord].self) == [first], "first create and strict roundtrip")
    check(rejects { _ = try RulesetContentStorage.save(Data(), record: first, indexURL: index, contentURL: content, lock: lock) }, "empty save rejected")
    check(try Data(contentsOf: index) == snapshot, "empty save preserves index")
    let malformed = Data("not JSON".utf8)
    try malformed.write(to: index)
    check(rejects { _ = try RulesetContentStorage.save(Data("new".utf8), record: first, indexURL: index, contentURL: content, lock: lock) }, "corrupt index throws")
    check(try Data(contentsOf: index) == malformed, "corrupt index not overwritten")
    check(try Data(contentsOf: content) == binary, "corrupt index leaves content unchanged")
    try snapshot.write(to: index)
    let directory = root.appendingPathComponent("unreadable-index")
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    check(rejects { _ = try RulesetContentStorage.readIndex(at: directory, as: [DiskRecord].self) }, "directory/read error is not first-create")
    check(rejects { try RulesetContentStorage.write(Data("new".utf8), encodedIndex: snapshot, indexURL: directory, contentURL: content) }, "index write error propagates")
    check(try Data(contentsOf: content) == binary, "index failure restores previous bytes")
    let newContent = root.appendingPathComponent("content/new")
    check(rejects { try RulesetContentStorage.write(binary, encodedIndex: snapshot, indexURL: directory, contentURL: newContent) }, "new content index write error")
    check(!fm.fileExists(atPath: newContent.path), "index failure removes orphan content")
    // Models the post-download window AFTER another writer has deleted the ID.
    let absent: [DiskRecord]? = try RulesetContentStorage.updateIfPresent(binary, id: UUID(), indexURL: index, lock: lock,
        contentURL: { (_: DiskRecord) in fatalError("deleted ID must not resolve or write content") }, update: { $0.label = "resurrected" })
    check(absent == nil, "deleted ID remains deleted")
    check(try Data(contentsOf: index) == snapshot, "no resurrection index write")
    let updated: [DiskRecord]? = try RulesetContentStorage.updateIfPresent(binary, id: first.id, indexURL: index, lock: lock,
        contentURL: { _ in content }, update: { $0.label += "-fresh" })
    check(updated?.first?.label == "original-fresh", "mutation starts from fresh disk record")
    check(try Data(contentsOf: content) == binary, "binary update preserves bytes")
    for (bytes, status, mime) in [(Data(), 200, "text/plain"), (Data("<html>login</html>".utf8), 200, "application/octet-stream"),
                                (Data("rules".utf8), 200, "TEXT/HTML; charset=utf-8"), (binary, 500, "application/octet-stream"),
                                (Data(repeating: 1, count: 2 * 1024 * 1024 + 1), 200, "application/octet-stream")] {
        check(rejects { try RulesetContentStorage.validateDownload(bytes, statusCode: status, contentType: mime) }, "invalid remote payload rejected")
    }
    try RulesetContentStorage.validateDownload(binary, statusCode: 200, contentType: "application/octet-stream")
    let bomHTML = Data([0xef, 0xbb, 0xbf]) + Data("  <!DOCTYPE html>".utf8)
    check(rejects { try RulesetContentStorage.validateDownload(bomHTML, statusCode: 200, contentType: nil) }, "BOM HTML rejected")
    let recordID = UUID()
    var profile = CustomProfile(name: "rename", ruleProviders: [CustomProfileProviderRef(name: "A", kind: .file, linkedClashProviderId: recordID)],
        rules: [CustomProfileRule(action: .ruleSet, ruleProvider: "A")],
        subRules: [CustomProfileSubRule(name: "one", rules: [CustomProfileRule(action: .ruleSet, ruleProvider: "A", noResolve: true)]),
                   CustomProfileSubRule(name: "two", rules: [CustomProfileRule(action: .ruleSet, ruleProvider: "A")])])
    profile.overrides.dns.nameserverPolicy = ["rule-set:A": "https://dns.test"]
    profile.overrides.dns.proxyServerNameserverPolicy = ["rule-set:A,other": "https://dns.test"]
    check(profile.validate().isEmpty, "real model starts valid")
    let renamed = RulesetReferenceMutation.renamed(profile, recordID: recordID, oldLabel: "A", newName: "B")!
    check(renamed.ruleProviders.first?.name == "B" && renamed.rules.first?.ruleProvider == "B", "provider and top-level rule renamed")
    check(renamed.subRules.allSatisfy { $0.rules.allSatisfy { $0.ruleProvider == "B" } }, "ALL sub-rules renamed")
    check(renamed.subRules[0].rules[0].noResolve, "rule options retained")
    check(renamed.overrides.dns.nameserverPolicy?["rule-set:B"] != nil, "DNS policy renamed")
    check(renamed.overrides.dns.proxyServerNameserverPolicy?["rule-set:B,other"] != nil, "proxy DNS policy renamed")
    check(RulesetReferenceMutation.newValidationIssues(before: profile, after: renamed).isEmpty, "real validation accepts complete rename")
    var broken = renamed
    broken.subRules[0].rules[0].ruleProvider = "A"
    check(!RulesetReferenceMutation.newValidationIssues(before: profile, after: broken).isEmpty, "real validator catches omitted sub-rule mutation")
    profile.rules.append(CustomProfileRule(content: "example.test", target: "unrelated-missing-target"))
    let withOldIssue = RulesetReferenceMutation.renamed(profile, recordID: recordID, oldLabel: "A", newName: "B")!
    check(!profile.validate().isEmpty && RulesetReferenceMutation.newValidationIssues(before: profile, after: withOldIssue).isEmpty, "unrelated existing error does not block rename")
    print("Production storage/download/rename regression checks passed")
}
try runStorageChecks()
'''


class ProductionSwiftTests(unittest.TestCase):
    def test_production_storage_and_reference_mutation(self):
        if SOURCE_ONLY:
            self.skipTest("--source-only: Swift execution explicitly disabled")
        compiler = shutil.which("swiftc")
        if not compiler:
            self.fail("swiftc is required; use --source-only to explicitly skip production Swift checks")
        storage = marked(STORE.read_text(), "// RULESET_STORAGE_BEGIN", "// RULESET_STORAGE_END")
        references = marked(SETTINGS.read_text(), "// RULESET_REFERENCE_MUTATION_BEGIN", "// RULESET_REFERENCE_MUTATION_END")
        validation = marked(SETTINGS.read_text(), "// RULESET_VALIDATION_BEGIN", "// RULESET_VALIDATION_END")
        model = (ROOT / "ConcordiOS/Models/CustomProfile.swift").read_text()
        with tempfile.TemporaryDirectory(prefix="rulesets-storage-") as directory:
            source = Path(directory) / "main.swift"
            executable = Path(directory) / "storage-checks"
            source.write_text(model + "\n" + storage + "\n" + references + "\n" + validation + "\n" + SWIFT_CHECKS + "\n" + SWIFT_STORAGE_CHECKS)
            subprocess.run([compiler, str(source), "-o", str(executable)], check=True, timeout=180)
            subprocess.run([str(executable), directory], check=True, timeout=30)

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
