#!/usr/bin/env python3
"""Scripts production wiring and extracted Swift regression tests.
--source-only is explicitly limited; default mode requires swiftc, no UI claims.
"""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
page = (ROOT / 'ConcordiOS/Views/ScriptsView.swift').read_text()
store = (ROOT / 'ConcordiOS/Models/MitmScriptStore.swift').read_text()

def block(signature):
    """Extract a Swift brace block while ignoring strings and comments."""
    start = page.index(signature)
    opening = page.index('{', start)
    depth, i = 1, opening + 1
    state, comment_depth = 'code', 0
    while depth and i < len(page):
        ch = page[i]
        nxt = page[i + 1] if i + 1 < len(page) else ''
        if state == 'line':
            if ch == '\\n': state = 'code'
            i += 1
        elif state == 'block':
            if ch == '/' and nxt == '*': comment_depth += 1; i += 2
            elif ch == '*' and nxt == '/':
                comment_depth -= 1; i += 2
                if comment_depth == 0: state = 'code'
            else: i += 1
        elif state == 'string':
            if ch == '\\\\': i += 2
            elif ch == '"': state = 'code'; i += 1
            else: i += 1
        elif ch == '/' and nxt == '/': state = 'line'; i += 2
        elif ch == '/' and nxt == '*': state = 'block'; comment_depth = 1; i += 2
        elif ch == '"': state = 'string'; i += 1
        else:
            depth += (ch == '{') - (ch == '}')
            i += 1
    if depth:
        raise ValueError(f'unclosed Swift block: {signature}')
    return page[start:i]

assert 'id: \\\\.self' not in page
assert 'State(initialValue: script?.label ?? "")' in page
assert 'TextField("未命名", text: $label, prompt: Text("未命名").foregroundStyle(Color(.label)))' in page
assert 'private var editorMoreMenu:' not in page
editor = page.split('private var editorContent:', 1)[1].split('private var findMatches:', 1)[0]
assert 'List {' not in editor and 'minHeight: 420' not in editor
assert 'maxHeight: .infinity' in editor
assert 'ScriptPlainEditorView(text: $text' in editor
shared_editor = (ROOT / 'ConcordiOS/Views/LibraryTextEditor.swift').read_text()
top_bar = shared_editor.split('struct ReferenceEditorTopBar<', 1)[1].split('struct ReferenceEditorIcon:', 1)[0]
action_group = shared_editor.split('struct ReferenceEditorActionGroup:', 1)[1].split('struct ReferenceEditorMenu<', 1)[0]
more_menu = shared_editor.split('struct ReferenceEditorMenu<', 1)[1].split('/// Full-height native text editor', 1)[0]
assert 'ReferenceEditorTopBar(onBack:' in editor
assert '.safeAreaInset(edge: .top, spacing: 0)' in editor
assert '.toolbar(.hidden, for: .navigationBar)' in editor
assert 'ToolbarItem(' not in editor and '.toolbar {' not in editor
assert '.toolbarBackground(' not in editor
assert '.frame(height: 56)' in top_bar
assert '.padding(.horizontal, 16)' in top_bar
assert 'ConcordTheme.sheetBackground' in top_bar
assert 'ReferenceEditorActionGroup(canSave: canSave' in editor
assert 'onSave: saveAndDismiss' in editor
assert '.disabled(!canSave)' in action_group
assert 'canSave ? ConcordTheme.onSurface' in action_group
assert ': ConcordTheme.editorDisabledForeground' in action_group
assert 'ReferenceEditorMenu {' in editor and '.rotationEffect(.degrees(90))' in more_menu
assert '.font(.system(size: 20, weight: .regular))' in editor
assert '.frame(width: 104' not in editor and '.font(.headline)' not in editor
assert '.background(ConcordTheme.sheetBackground.ignoresSafeArea())' in editor
for wire in ['editorController.undo()', 'editorController.redo()', 'editorController.select(findMatches[findIndex])', 'editorController.setText(newText)', 'editorController.unfold()', 'replaceCurrent()', 'replaceAll()', 'FileImportPresenter.shared.present', 'await importScriptFromURL()', 'await scriptStore.save(', 'await scriptStore.create(', 'scriptStore.rename(', 'refreshReferencesAfterSave(', 'deleteScriptAndClearReferences(', 'scriptStore.move(', 'presentStoreError(', 'showUnsavedConfirm = true']:
    assert wire in page, wire
assert 'findFieldFocused = false' in page and '.focused($findFieldFocused)' in page
assert 'ScriptsEmptyBlob()' in page and 'spacing: 52' not in page
assert 'static let gutterWidth: CGFloat = 44' in page
assert page.count('textView.backgroundColor = UIColor(ConcordTheme.sheetBackground)') == 2
assert 'left: 50' in page and 'contentInsetAdjustmentBehavior = .never' in page
assert 'textView.scrollRangeToVisible(range)' in page
assert 'textView.undoManager?.undo()' in page
assert 'textView.undoManager?.redo()' in page
assert 'JsHighlighter.highlighted(' in page and 'gutterTapped' in page
assert 'const main = (config) => {' in store and 'return config;' in store
print('PASS: scripts layout, native editor, naming/save/import/error, find/replace/fold/undo wiring')
if '--source-only' in sys.argv:
    print('LIMITATION: source assertions only; no Swift compilation or device UI QA')
    raise SystemExit(0)
if not shutil.which('swiftc'):
    raise SystemExit('swiftc required; use --source-only for limited local checks')
# Extract the REAL production scanner and folding helpers, not a Python reimplementation.
fold_start = page.index('private enum JsFold {')
fold_end = page.index('\n}\n\n/// The line-number + fold gutter', fold_start) + 2
fold = page[fold_start:fold_end]
swift = 'import Foundation\n' + fold + '''
@main struct Tests {
    static func main() {
        let source = "const main = (config) => {\\n  return config;\\n}"
        let lines = source.components(separatedBy: "\\n")
        precondition(JsFold.isFoldableHeader(fullLine: 0, in: source))
        precondition(!JsFold.isFoldableHeader(fullLine: 1, in: source))
        precondition(JsFold.foldEnd(lines: lines, header: 0) == 2)
        precondition(JsFold.foldEnd(lines: ["{}"], header: 0) == 0)
        precondition(JsFold.foldEnd(lines: ["{"], header: 0) == 0)
        var comment = false
        var template = false
        precondition(JsFold.braceDelta(of: "// {", inBlockComment: &comment, inTemplate: &template) == 0)
        precondition(JsFold.braceDelta(of: "/* {", inBlockComment: &comment, inTemplate: &template) == 0)
        precondition(comment)
        precondition(JsFold.braceDelta(of: "} */ {", inBlockComment: &comment, inTemplate: &template) == 1)
        precondition(!comment)
        print("PASS: production Swift brace scanner, multiline folding, comments, one-line/unbalanced blocks")
    }
}
'''
with tempfile.TemporaryDirectory() as temp:
    source = Path(temp) / 'ScriptsTests.swift'
    source.write_text(swift)
    binary = Path(temp) / 'test'
    subprocess.run(['swiftc', '-parse-as-library', str(source), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
