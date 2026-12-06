#!/usr/bin/env python3
"""Icon-set video source contracts and exact production Foundation URL checks.

--source-only is explicitly NOT a Swift compile, iOS build, or visual/gesture
acceptance. Default mode requires swiftc; a missing compiler is a hard failure.
"""
from __future__ import annotations

import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
PATH = ROOT / "ConcordiOS/Views/IconSetsView.swift"
SOURCE = PATH.read_text()
SOURCE_ONLY = False


def digest(text: str) -> str:
    return hashlib.sha256(text.encode()).hexdigest()


def marked(source: str, begin: str, end: str) -> str:
    lines = source.splitlines(keepends=True)
    starts = [i for i, line in enumerate(lines) if line.strip() == begin]
    ends = [i for i, line in enumerate(lines) if line.strip() == end]
    if len(starts) != 1 or len(ends) != 1 or starts[0] >= ends[0]:
        raise AssertionError("Missing/nonunique production validator boundaries")
    return "".join(lines[starts[0] + 1:ends[0]])


class IconSetsSourceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = SOURCE.split("struct IconSetsView: View {", 1)[1].split(
            "/// What the pushed preview page shows:", 1)[0]
        cls.sheet = SOURCE.split("private struct IconSetURLImportSheet: View {", 1)[1]

    def test_store_byte_identical_to_published_baseline(self):
        # Captured BEFORE changes from local snapshot of published 7195b8b.
        self.assertEqual(digest(SOURCE.split("// MARK: - View", 1)[0]),
                         "6381ca47633b75ecd8d6d038b61d8aca75dbf004904bc1ad9a8c4adcfba8d973")

    def test_preview_search_and_remote_edit_byte_identical(self):
        block = SOURCE.split("/// What the pushed preview page shows:", 1)[1].split(
            "// MARK: - Icon-set video presentation", 1)[0]
        self.assertEqual(digest("/// What the pushed preview page shows:" + block),
                         "96ebd28325506cd72f7baa5ad3cb8c25744e399052ebe4ece49ecc139b93384c")

    def test_imported_rows_and_context_actions_byte_identical(self):
        rows = SOURCE.split("                    ForEach(iconSetStore.importedPacks)", 1)[1].split(
            "\n                }\n", 1)[0]
        self.assertEqual(digest(rows),
                         "2dad49c293ac7ddb9617092e327d28c7245bd6e4ab6ff8d95ef947e5cf3b964f")
        for action in ("syncPack(pack)", "editingRemotePack = pack", "renamingPack = pack",
                       "deletingPack = pack", "iconSetStore.deletePack(pack)"):
            self.assertIn(action, self.root)

    def test_real_empty_state_not_builtin_or_permanent_form(self):
        self.assertIn("if iconSetStore.importedPacks.isEmpty", self.root)
        self.assertIn('Text("暂无图标集")', self.root)
        self.assertIn("IconSetEmptyIllustration()", self.root)
        for old in ("ForEach(IconSetStore.packs)", "text: $importName", "text: $importURL",
                    "showURLImportDialog", "纯客户端设置", "Section(header: Text(\"导入图标集\")"):
            self.assertNotIn(old, self.root)
        self.assertNotIn("importedPacks = []", self.root)
        self.assertNotIn(".onAppear", self.root)

    def test_default_still_accessible_without_implicit_selection_write(self):
        self.assertIn('Button("使用默认图标")', self.root)
        self.assertIn('iconSetStore.selectedPackID = "default"', self.root)
        self.assertIn('Button("预览默认图标")', self.root)
        self.assertIn('Button { previewTarget = .builtin } label:', self.root)
        self.assertIn('selectedPack.symbols[type.lowercased()]', SOURCE)

    def test_two_item_menu_and_shared_chrome(self):
        self.assertIn('systemName: "plus.circle", label: "添加"', self.root)
        for title in ("通过URL导入", "通过文件导入"):
            self.assertEqual(self.root.count(f'Label("{title}"'), 1)
        self.assertIn(".sheet(isPresented: $showURLImportSheet)", self.root)
        self.assertIn("IconSetURLImportSheet()\n                .formSheetChrome()", self.root)
        self.assertEqual(self.sheet.count("UpstreamWhiteCircleBarButton("), 2)
        for name in ('"xmark"', '"checkmark"', 'Text("通过URL导入")'):
            self.assertIn(name, self.sheet)

    def test_focus_optional_name_required_url_and_error(self):
        for contract in ("@FocusState", "urlFocused = true", 'TextField("可选", text: $name)',
                         'TextField("必填", text: $url)', ".focused($urlFocused)",
                         "UpstreamErrorBanner(message: error)",
                         "invalidURL ? Color.red.opacity(0.12)", "urlFocused = false"):
            self.assertIn(contract, self.sheet)
        validator = marked(SOURCE, "// ICONSET_URL_VALIDATION_BEGIN", "// ICONSET_URL_VALIDATION_END")
        self.assertIn('return "URL不能为空"', validator)
        self.assertIn("IconSetURLValidation.validatedURL(url)", self.sheet)
        self.assertNotIn(".disabled(url", self.sheet)

    def test_loading_and_failures_stay_until_success(self):
        for contract in ("guard !isImporting else { return }", "ProgressView()", ".disabled(isImporting)",
                         ".interactiveDismissDisabled(isImporting)", "isImporting = true",
                         "await store.importFromURL(validated, name: name)",
                         "if let failure = store.lastError {\n                error = failure\n            } else {\n                dismiss()"):
            self.assertIn(contract, self.sheet)
        self.assertIn("UpstreamErrorBanner(message: error)", self.root)

    def test_file_import_scope_callback_and_cover_unchanged(self):
        block = SOURCE.split("    /// Icon-set file import", 1)[1].split(
            "/// What the pushed preview page shows:", 1)[0]
        self.assertEqual(digest("    /// Icon-set file import" + block),
                         "d53f4cd9882434b3fd7f727078d3f404a65f1ebd34a02ba6b221db77ec4f7644")
        self.assertIn("FileImportPresenter.shared.present { url in", self.root)
        presenter = (ROOT / "ConcordiOS/Views/ProfilesView.swift").read_text()
        cancel = presenter.split("func documentPickerWasCancelled", 1)[1].split("\n    }", 1)[0]
        self.assertIn("onPicked = nil", cancel)
        self.assertNotIn("callback(", cancel)
        self.assertNotIn("importFromFile", cancel)


SWIFT_CHECKS = r'''
func expect(_ condition: Bool, _ label: String) {
    if !condition { fatalError("Icon-set URL validation: " + label) }
}
func rejected(_ value: String, _ expectedMessage: String) {
    do {
        _ = try IconSetURLValidation.validatedURL(value)
        fatalError("Unexpected accepted value: " + value)
    } catch {
        expect(error.localizedDescription == expectedMessage, "wrong error for " + value)
    }
}
let emptyMessage = "URL不能为空"
let invalidMessage = "链接无效，应为 http(s) 链接"
for value in ["", " ", "\n\t  "] { rejected(value, emptyMessage) }
for value in ["abc", "https://", "http://", "file:///tmp/icon.json",
              "ftp://example.com/a.json", "httpx://example.com/a.json",
              "https://exam ple.com/icons.json", "https://example.com/a b.json"] {
    rejected(value, invalidMessage)
}
for value in ["http://example.com/icons.json", "https://example.com/icons.json",
              "https://example.com/p.json?token=a%20b"] {
    expect(try IconSetURLValidation.validatedURL(value) == value, "valid URL changed")
}
expect(try IconSetURLValidation.validatedURL("HTTPS://example.com/icons.json")
       == "https://example.com/icons.json", "scheme must normalize for store compatibility")
expect(try IconSetURLValidation.validatedURL(" \nhttps://example.com/a.json\t ")
       == "https://example.com/a.json", "surrounding whitespace must trim")
print("PASS: exact production Swift URL validator (16 cases)")
'''


def run_swift_checks(compiler: str) -> None:
    validator = marked(SOURCE, "// ICONSET_URL_VALIDATION_BEGIN", "// ICONSET_URL_VALIDATION_END")
    with tempfile.TemporaryDirectory(prefix="iconsets-video-") as temp:
        swift = Path(temp) / "main.swift"
        binary = Path(temp) / "iconsets-url-check"
        swift.write_text("import Foundation\n" + validator + "\n" + SWIFT_CHECKS)
        subprocess.run([compiler, str(swift), "-o", str(binary)], check=True, timeout=90)
        subprocess.run([str(binary)], check=True, timeout=20)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-only", action="store_true", help="Source contracts only; NOT Swift compilation")
    args = parser.parse_args()
    global SOURCE_ONLY
    SOURCE_ONLY = args.source_only
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(IconSetsSourceTests)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    if not result.wasSuccessful():
        return 1
    if SOURCE_ONLY:
        print("SOURCE-ONLY PASS: no Swift compile, iOS build, simulator, visual or gesture acceptance.")
        return 0
    compiler = shutil.which("swiftc")
    if compiler is None:
        print("ERROR: swiftc is required. Use --source-only only for explicit non-compiled checks.", file=sys.stderr)
        return 2
    run_swift_checks(compiler)
    print("Foundation validator compiled/executed; SwiftUI/iOS app build and device checks still required.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
