#!/usr/bin/env python3
"""Production UTF-16 find/replace tests plus library-editor wiring checks.

Source-only is explicitly non-compiling; normal CI mode requires swiftc.
The pure Foundation enum is extracted between explicit stable markers, not
by counting braces that may occur inside regex or string literals.
"""
from pathlib import Path
import argparse
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
page = (ROOT / 'ConcordiOS/Views/LibraryTextEditor.swift').read_text()
engine = (ROOT / 'ConcordiOS/Views/ConfigEditorView.swift').read_text()
project = (ROOT / 'ConcordiOS.xcodeproj/project.pbxproj').read_text()
parser = argparse.ArgumentParser()
parser.add_argument('--source-only', action='store_true')
args = parser.parse_args()

for required in [
    'struct LibraryTextEditorPage: View', 'YamlEditorView(text:',
    'compactLayout: true', 'NSRange(location: 0, length: (text as NSString).length)',
    'controller.insert(replacement, replacing:', 'controller.insert(result, replacing:',
    'controller.select(found[matchIndex])', 'controller.undo()', 'controller.redo()',
    'ForEach(EditorFontSize.allCases, id: \\.self)', 'Toggle(isOn: $wraps)',
    'findFocused = false', 'showFind = false', '.focused($findFocused)',
    'let result = await onSave(cleaned, content)', 'if let result {',
    'showSaveError = true', '} else { dismiss() }', 'nameDraft',
    '.confirmationDialog("提示"', '.interactiveDismissDisabled(dirty || saving)',
]:
    assert required in page, required
assert 'var compactLayout: Bool = false' in engine
assert 'context.coordinator.parent = self' in engine
assert 'textView.undoManager?.registerUndo(withTarget: self)' in engine
assert 'displayText = computeDisplay(fullText: newText)' in engine
assert project.count('ABCD26061206000000000001') == 3
assert project.count('ABCD26061206000000000002') == 2
assert 'LibraryTextEditor.swift in Sources' in project
assert 'WKWebView' not in page
for required in [
    'struct ReferenceEditorTopBar<Title: View, Actions: View>: View',
    '.frame(height: 56)', '.padding(.horizontal, 16)',
    '.font(.system(size: 20, weight: .regular))',
    'ConcordTheme.sheetBackground.ignoresSafeArea(edges: .top)',
    'ReferenceEditorIcon(systemName: "arrow.left", label: "返回", action: onBack)',
    'struct ReferenceEditorActionGroup: View', 'struct ReferenceEditorMenu<Content: View>: View',
    '.rotationEffect(.degrees(90))', '.toolbar(.hidden, for: .navigationBar)',
    '.safeAreaInset(edge: .top, spacing: 0) { editorTopBar }',
    'ReferenceEditorTopBar(onBack:', 'ReferenceEditorActionGroup(canSearch: !saving, canSave: canSave',
    'prompt: Text(namePlaceholder).foregroundStyle(ConcordTheme.onSurface)',
]:
    assert required in page, required
assert '@ToolbarContentBuilder' not in page
assert 'private var editorToolbar:' not in page
print('PASS: library native editor, reference 56pt chrome, dirty/name/error/save gates, search/replace/undo/redo, compact layout and Xcode membership')
if args.source_only:
    print('LIMITATION: source assertions only; no Swift compilation, UIKit execution or device visuals')
    raise SystemExit(0)

compiler = shutil.which('swiftc')
if not compiler:
    raise SystemExit('swiftc is required; use --source-only only for explicit non-compiling checks')
start = '// BEGIN LIBRARY_EDITOR_SEARCH'
end = '// END LIBRARY_EDITOR_SEARCH'
assert page.count(start) == page.count(end) == 1
production = page.split(start, 1)[1].split(end, 1)[0]
tests = r'''
func check(_ truth: @autoclosure () -> Bool, _ message: String) {
    if !truth() { fatalError(message) }
}
func ranges(_ text: String, _ query: String, _ caseSensitive: Bool = false, _ regex: Bool = false) -> [NSRange] {
    LibraryEditorSearch.ranges(in: text, query: query, matchCase: caseSensitive, regex: regex)
}
func replace(_ text: String, _ query: String, _ replacement: String, _ caseSensitive: Bool = false, _ regex: Bool = false) -> String {
    LibraryEditorSearch.replacingAll(in: text, query: query, replacement: replacement, matchCase: caseSensitive, regex: regex)
}
check(ranges("", "").isEmpty, "empty query")
check(ranges("AaAa", "aa").count == 2, "case insensitive nonoverlapping")
check(ranges("AaAa", "aa", true).isEmpty, "case sensitive")
check(ranges("a.b a0b", "a.b").count == 1, "literal regex punctuation")
check(ranges("a.b a0b", "a.b", false, true).count == 2, "regex enabled")
check(ranges("text", "[", false, true).isEmpty, "invalid regex must not crash")
let unicode = ranges("😀 中文😀 中文", "中文")
check(unicode == [NSRange(location: 3, length: 2), NSRange(location: 8, length: 2)], "UTF16 unicode offsets")
check(replace("😀 中文😀 中文", "中文", "$1\\", true) == "😀 $1\\😀 $1\\", "literal replacement unicode")
check(replace("a a", "a", "aa") == "aa aa", "replacement is never rematched")
check(replace("a1 a2", "a[0-9]", "$1", false, true) == "$1 $1", "regex replacement dollars literal")
check(replace("Ab aB", "ab", "x", true) == "Ab aB", "sensitive replacement")
check(replace("ab", "(?=.)", "_", true, true) == "_a_b", "zero-width forward progress")
check(replace("x\nx", "x", "") == "\n", "empty replacement")
check(replace("abc", "missing", "x") == "abc", "no match unchanged")
check(replace("abc", "", "x") == "abc", "empty query unchanged")
check(replace("a\r\nb", "a\\r?\\nb", "c", true, true) == "c", "CRLF regex document offsets")
print("PASS: production Swift library search UTF16/case/literal/regex/invalid/zero-width/multiline/replacement contract")
'''
with tempfile.TemporaryDirectory(prefix='library-editor-test-') as tmp:
    swift = Path(tmp) / 'main.swift'
    binary = Path(tmp) / 'tests'
    swift.write_text('import Foundation\n' + production + '\n' + tests)
    subprocess.run([compiler, str(swift), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
print('LIMITATION: pure Swift logic passed; native gestures, keyboard, pixel-level UI and VPN require device QA')
