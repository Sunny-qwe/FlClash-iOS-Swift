#!/usr/bin/env python3
"""SOURCE-ONLY presentation contracts; never claims Swift/UIKit execution.

Fixed SHA256s cover the pre-existing save/validation methods and all regions
outside four explicitly scoped editor structs; independent of local git HEAD.
The approved profile-DNS presentation repair is the only exception to the
old whole-file OUTSIDE check: it uses the 73df082-frozen business regions in
test_dns_profile_presentation.py, not a new whole-file hash or a file skip.
"""
from pathlib import Path
import argparse
import hashlib
import runpy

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


def check_profile_dns_business():
    # The former OUTSIDE digest also covered the empty page/toolbar/add sheet,
    # which this repair is explicitly allowed to change. Do not accept a new
    # whole-file digest or drop DNS: execute the independent 73df082-frozen
    # region checks, including fields/defaults, onChange/setDns and the old
    # standard List/add sheet. All CASES save/validator hashes remain below.
    rules = runpy.run_path(str(ROOT / 'tools/test_dns_profile_presentation.py'))
    source = rules['read']('ConcordiOS/Views/CustomProfileDnsView.swift')
    identity = source.split('struct CustomProfileDnsView: View {', 1)[1].split('    var body: some View {', 1)[0]
    assert sha(identity) == '21832d8c8fa7504d4ac436300ef9327d1afea2eb8d519cf73aa04697ac72c7be', 'profile identity/store/initial values changed'
    required = {
        'dns_fields_metadata': '71224e9b0697b21a5146b99188ab973cde06c3be58387f043e1bfe9793fabe74',
        'profile_load_save': '287a357d78ca24a1681218ed3a8cbda9eb5cb79cf6bd3050280d48f0fefe47c3',
        'setDns_and_scope': '0f2a22857a4813d551a76a2d343a173bc1108afffc03363fdad449ea137a74ff',
        'all_original_override_specs': 'eabb9da09353de2b0c9738ab02111c9f848f1ccc63e8680cb546de26eb54bee2',
        'standard_list': '3e5753edbca40e20ed907d87b0342e70bf465ef7867f37108e11dd9ab1dce521',
        'standard_add_sheet': '585103bbf5e9f3150dad23c08499c014d7ffb9d302bc1a82da4ff60aa7391c82',
        'standard_selection': '7f422e7afbff18da078ccdd66e7abe6e1ac6f01217c7bb8906d366186cac02cc',
    }
    for name, expected in required.items():
        assert rules['FROZEN'].get(name) == expected, 'original DNS business baseline changed: ' + name
    paths = ['Views/CustomProfileDnsView.swift', 'Views/DnsSettingsView.swift', 'Models/CustomProfile.swift',
             'Models/CustomProfileStore.swift', 'Models/OverrideStore.swift', 'Views/CustomProfileMoreView.swift',
             'Views/CustomProfileView.swift']
    rules['source_checks'](*(rules['read']('ConcordiOS/' + path) for path in paths))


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
    if file == 'CustomProfileDnsView.swift':
        # Keep b9e7... as the historical presentation-wide digest above; the
        # approved display delta is now checked by explicit UI contracts plus
        # frozen business regions, never by blessing the current file hash.
        check_profile_dns_business()
        continue
    source = (ROOT / 'ConcordiOS/Views' / file).read_text()
    for name, begin, end, _ in CASES:
        if name == file:
            source = source.split(begin, 1)[0] + begin + source.split(begin, 1)[1].split(end, 1)[1]
    assert sha(source) == expected, 'unrelated region changed: ' + file
surface = (ROOT / 'ConcordiOS/Views/LibraryTextEditor.swift').read_text().split('struct ReferenceTextEditorSurface<Footer: View>: View {', 1)[1]
for required in ['@Binding var text: String', 'ReferenceEditorTopBar(onBack: onBack)', '.toolbar(.hidden, for: .navigationBar)', '.safeAreaInset(edge: .top, spacing: 0)', 'ReferenceEditorActionGroup(canSearch: isEditable, canSave: canSave', 'onSave: { if canSave { onSave() } }', 'ReferenceEditorMenu {', 'LibraryEditorSearch.ranges', 'LibraryEditorSearch.replacingAll', 'controller.select(found[matchIndex])', 'controller.insert(replacement, replacing:', 'controller.undo()', 'controller.redo()', 'compactLayout: true, isEditable: isEditable', 'footer()']:
    assert required in surface, required
assert 'Store.shared' not in surface
print('PASS: four override/DNS editors use reference chrome; original save/validator hashes, scoped DNS business regions and non-DNS unrelated source are protected')
print('LIMITATION: SOURCE-ONLY; no Swift typecheck, UIKit execution, file IO, keyboard, gestures or device visual verification')
