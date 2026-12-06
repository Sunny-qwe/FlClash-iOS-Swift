#!/usr/bin/env python3
"""SOURCE-ONLY presentation contracts; never claims Swift/UIKit execution.

Fixed SHA256s cover the pre-existing save/validation methods and all regions
outside four explicitly scoped editor structs; independent of local git HEAD.
"""
from pathlib import Path
import argparse
import hashlib

ROOT = Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--source-only', action='store_true', help='explicitly acknowledge structural checks only')
p.parse_args()
CASES = [
    ('OverrideView.swift', 'private struct OverrideYamlQuickEditSheet: View {', "// MARK: - One section's override editor", '97d13f959dc6e701cc8057dfebff19a702f535c4cf7a8164e05554780265daec'),
    ('CustomProfileDnsView.swift', 'private struct CustomOverrideQuickEditSheet: View {', 'extension CustomProfileOverrideListView {', '3e138de639569f43e134f6a487774f3d38d56ea2dc4b2705b0ac260c28d44766'),
    ('CustomProfileDnsView.swift', 'struct CustomOverrideListEditor: View {', '/// key=value lines editor', None),
    ('CustomProfileDnsView.swift', 'struct CustomOverrideMapEditor: View {', "/// One protocol's sniff config", 'f3cc2608849fb6fcdafe64eddf3aa37bad5029cb9746403cf3ce1413853a2081'),
]
OUTSIDE = {
    'CustomProfileDnsView.swift': 'b9e7c5add10766a3cdc3485a03a886304712a405cf072f97e21f0017011eb500',
    'OverrideView.swift': '72020877891cc77667ea2c646bc08a1d8553207342ac6c1e154f484c6fa94432',
}
sha = lambda s: hashlib.sha256(s.encode()).hexdigest()
for file, begin, end, expected_save in CASES:
    source = (ROOT / 'ConcordiOS/Views' / file).read_text()
    assert source.count(begin) == source.count(end) == 1, (file, begin)
    editor = source.split(begin, 1)[1].split(end, 1)[0]
    assert 'ReferenceTextEditorSurface(text: $draft' in editor, begin
    assert 'ToolbarItem(' not in editor, begin
    assert 'onBack: { dismiss() }' in editor, begin
    if expected_save:
        save = editor.split('    private func save()', 1)[1]
        assert sha(save) == expected_save, 'pre-existing save/validator changed: ' + begin
    else:
        for line in ['value = draft.components(separatedBy: .newlines)', '.map { $0.trimmingCharacters(in: .whitespaces) }', '.filter { !$0.isEmpty }']:
            assert line in editor, line
for file, expected in OUTSIDE.items():
    source = (ROOT / 'ConcordiOS/Views' / file).read_text()
    for name, begin, end, _ in CASES:
        if name == file:
            source = source.split(begin, 1)[0] + begin + source.split(begin, 1)[1].split(end, 1)[1]
    assert sha(source) == expected, 'unrelated region changed: ' + file
surface = (ROOT / 'ConcordiOS/Views/LibraryTextEditor.swift').read_text().split('struct ReferenceTextEditorSurface<Footer: View>: View {', 1)[1]
for required in ['@Binding var text: String', 'ReferenceEditorTopBar(onBack: onBack)', '.toolbar(.hidden, for: .navigationBar)', '.safeAreaInset(edge: .top, spacing: 0)', 'ReferenceEditorActionGroup(canSearch: isEditable, canSave: canSave', 'onSave: { if canSave { onSave() } }', 'ReferenceEditorMenu {', 'LibraryEditorSearch.ranges', 'LibraryEditorSearch.replacingAll', 'controller.select(found[matchIndex])', 'controller.insert(replacement, replacing:', 'controller.undo()', 'controller.redo()', 'compactLayout: true, isEditable: isEditable', 'footer()']:
    assert required in surface, required
assert 'Store.shared' not in surface
print('PASS: four override/DNS document editors use reference chrome; save/validators and unrelated source are byte-identical')
print('LIMITATION: SOURCE-ONLY; no Swift typecheck, UIKit execution, file IO, keyboard, gestures or device visual verification')
