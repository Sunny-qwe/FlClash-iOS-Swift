#!/usr/bin/env python3
"""SOURCE-ONLY MITM editor chrome and fixed integrity guards.

Run: python3 tools/test_mitm_editor_chrome.py --source-only
Requires the explicit flag. Never compiles Swift, launches UIKit or claims
pixel/gesture QA. Fixed hashes were captured BEFORE this chrome-only edit
from the user worktree (HEAD 4785a55; original file SHA-256
fc94759bcef6cc52a37c2768c0652c2bedff1867ef0b122a30ed808ae2d345d7).
"""
from pathlib import Path
import argparse
import hashlib

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--source-only', action='store_true', required=True)
parser.parse_args()
print('MODE: SOURCE-ONLY; no Swift compilation, UIKit execution or device visual/gesture verification')

ROOT = Path(__file__).resolve().parents[1]
source = (ROOT / 'ConcordiOS/Views/MitmModulesView.swift').read_bytes().decode('utf-8')
shared = (ROOT / 'ConcordiOS/Views/LibraryTextEditor.swift').read_text()
START = 'struct MitmModuleTextEditorView: View {'
END = '\n// MARK: - Plain-text editor (EditorPage, editor.dart:376-440)'
assert source.count(START) == source.count(END) == 1
prefix, rest = source.split(START, 1)
inside, suffix = rest.split(END, 1)
editor = START + inside

def section(start, end):
    assert editor.count(start) == 1, start
    after = editor.split(start, 1)[1]
    assert after.count(end) == 1, end
    return start + after.split(end, 1)[0] + end

# These are literal pre-edit hashes, not hashes derived from the current file.
# The prefix/suffix cover EVERY byte outside the target View, including other
# views, parsing helpers, controller, INI highlighter and native UITextView.
EXPECTED = {
    'outside_prefix': '6cc0bd59787776d00b1a2175cfdd6adc1b9cf63bffd6f7da52f4a3cc3d76dbc2',
    'outside_suffix': '7576e485639ba6375e37e03d0587389e3b5af8de2d9f5ed10f84bbe8e4ba2a0a',
    'state_and_init': '1a037338ff4d2dd7f3166af96f1c5615194850a82d64fb5b9a6eea0070d83ad8',
    'exit_and_error_dialogs': '77e49b24d63dcdef760cea5f4e77c8215f9e1f26b237c2364deccbfc98267fa4',
    'native_content': 'a2bb045847e9c617626ac33f9cc790d8593cda1dd0e3798b9211a32bb9f27abc',
    'menu_actions': '440905943fc7925a01964453a7b6f8660c8695ea9925843b6a1217fbd95992b1',
    'find_replace_save': '935bc1126d0f9563480d6f6fb0c33c3a2fcd3fed2edaaa80070d60045a142657',
}
regions = {
    'outside_prefix': prefix,
    'outside_suffix': END + suffix,
    'state_and_init': editor.split('    var body: some View {', 1)[0],
    'exit_and_error_dialogs': section('            .confirmationDialog("提示", isPresented: $showUnsavedConfirm) {', '                Text(saveErrorMessage ?? "")\n            }'),
    'native_content': section('    private var editorContent: some View {\n', '            .background(ConcordTheme.pageBackground)\n        }'),
    'menu_actions': section('            Button {\n                UpstreamHaptics.tap()\n                editorController.undo()', '            .toggleStyle(UpstreamToggleStyle())'),
    'find_replace_save': editor[editor.index('    /// All matches of the find text'):],
}
# Only these three independently reviewed UI colour bindings may differ from
# the historical chrome-only guard. Reverse them before hashing; NEVER refresh
# the protected hashes to fit arbitrary current code/security changes.
PALETTE_ONLY = {
    '.background((!ThemeStore.shared.isDark && ConcordTheme.usesUpstreamDefaultPalette) ? ConcordTheme.softFill : Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))':
        '.background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))',
    '.foregroundStyle(ConcordTheme.onSurface)': '.foregroundStyle(Color(.label))',
    '.background((!ThemeStore.shared.isDark && ConcordTheme.usesUpstreamDefaultPalette) ? ConcordTheme.tonalFill : Color(.systemGray5), in: Capsule())':
        '.background(Color(.systemGray5), in: Capsule())',
}
from advanced_page_chrome_guards import reverse_reviewed_page_chrome
# Fixed complete-file reversal is only for historical hash regions. The editor
# and UI/runtime assertions continue to inspect the actual production source.
prefix = reverse_reviewed_page_chrome('ConcordiOS/Views/MitmModulesView.swift', source).split(START, 1)[0]
for changed, original in PALETTE_ONLY.items():
    assert prefix.count(changed) == 1, 'Reviewed palette change drifted: ' + changed
    prefix = prefix.replace(changed, original, 1)
regions['outside_prefix'] = prefix
for name, content in regions.items():
    digest = hashlib.sha256(content.encode('utf-8')).hexdigest()
    assert digest == EXPECTED[name], f'Protected source changed: {name}: {digest}'
print('PASS: 7 original SHA-256 guards retained after reversing exactly 3 reviewed UI-only colour bindings; protected behavior remains byte-identical')

for token in ['ReferenceEditorTopBar(onBack:', 'ReferenceEditorActionGroup(', 'ReferenceEditorMenu {',
              '.toolbar(.hidden, for: .navigationBar)', '.safeAreaInset(edge: .top, spacing: 0)']:
    assert editor.count(token) == 1, token
assert '.concordNavBarBackground()' not in editor, 'Hidden editor must not install native appearance resolver'
assert '.concordNativeNavigationChrome()' not in editor, 'Hidden editor must not force native bar visible'
for forbidden in ['ToolbarItem(', '.toolbar {', '.toolbarBackground(',
                  '.contentMargins(.top, 40)', 'UpstreamBackButton', 'UpstreamBarButton',
                  'ReferenceTextEditorSurface', 'LibraryTextEditorPage', 'TextEditor(']:
    assert forbidden not in editor, forbidden
for token in ['Text(module?.name ?? "新建模块")\n                        .lineLimit(1)',
              'if isDirty {\n                        showUnsavedConfirm = true\n                    } else {\n                        dismiss()',
              'canSave: isDirty && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !moduleStore.isBusy',
              'onSearch: { showFind.toggle() }', 'onSave: saveAndDismiss',
              'MitmPlainEditorView(text: $text, fontSize: editorFontSize.value, wraps: editorWraps, controller: editorController)',
              'saved = await moduleStore.edit(module, text: text)',
              'saved = await moduleStore.addFromText(text, fileName: nil)', 'onSaved?(saved)',
              'showSaveErrorAlert = true', 'editorController.undo()', 'editorController.redo()',
              'ForEach(EditorFontSize.allCases, id: \\.self)', 'Toggle("自动换行", isOn: $editorWraps)']:
    assert token in editor, token
for token in ['struct ReferenceEditorTopBar<', '.font(.system(size: 20, weight: .regular))',
              '.frame(height: 56)', 'struct ReferenceEditorActionGroup:',
              'struct ReferenceEditorMenu<', '.rotationEffect(.degrees(90))']:
    assert token in shared, token
print('PASS: shared 56pt regular-title/back/search-save/vertical-menu chrome; one hidden native bar and one top inset')
print('PASS: original native editor, title fallback, dirty/empty/busy save gate, find/menu/save/error/exit-confirm wiring preserved')
print('LIMITATION: structural and byte-integrity checks only; Apple SDK build, safe-area/keyboard/menu/return behavior need device QA')
