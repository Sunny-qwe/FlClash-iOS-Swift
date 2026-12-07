#!/usr/bin/env python3
"""SOURCE_ONLY_NOT_RENDERED: exact single-tree menu, real 0d85f6c ZIP inverse.

No SDK/typecheck, native UI/AX/scroll/tap or screenshot acceptance is claimed.
The inverse is only for historical hashes, never SDK/render/FullApp extraction.
"""
from pathlib import Path
import argparse
import hashlib
import json
import re
import tempfile
from unittest.mock import patch
import zipfile
from test_navigation_dock_render import declaration
import single_tree_menu_business_guard as single
import ui_evidence_fixture_review as facility

ROOT = Path(__file__).resolve().parents[1]
# This separate fixture-only review NEVER changes the production manifest.
# Only historical byte assertions see its inverse; SDK/XCTest reads live files.
FIXTURE_REVIEW_SHA256 = '7857ec03e68c191bc41b8dc936dd6fbd0f966c3ae2a2ef62a65d876667c3252e'
FULL_APP_REVIEW_PATHS = frozenset({
    'tools/fixture/FullAppNavigationContractTests.py',
    'tools/fixture/FullAppNavigationUITests.swift',
})


def sha(data):
    return hashlib.sha256(data).hexdigest()


def literal_digest(data):
    values = sorted(re.findall(r"['\"]([0-9a-f]{64})['\"]", data.decode()))
    return sha(json.dumps(values).encode())


def load_fixture_review():
    data = (Path(__file__).parent/'fixture/SingleTreeMenuFullAppFixtureReview0d85f6c.json').read_bytes()
    assert sha(data) == FIXTURE_REVIEW_SHA256, 'FullApp fixture-only review changed'
    review = json.loads(data)
    assert review['baseline_commit'] == single.BASELINE_COMMIT
    assert review['production_manifest_sha256'] == single.MANIFEST_SHA256
    rows = review['files']
    assert len(rows) == 2 and {r['path'] for r in rows} == FULL_APP_REVIEW_PATHS
    return review


def reverse_reviewed_fullapp_fixture(path, raw):
    """Historical fixture SHA assertion ONLY, never an SDK/XCTest source path."""
    review = load_fixture_review()
    rows = [r for r in review['files'] if r['path'] == path]
    assert len(rows) == 1, 'Unreviewed FullApp fixture path'
    row = rows[0]
    if path in {r['path'] for r in facility.load_review()['files']}:
        raw = facility.reverse_reviewed_fixture(path, raw)
    text = raw.decode('utf-8')
    assert text.encode('utf-8') == raw
    assert sha(raw) == row['reviewed_sha256'], 'Unreviewed FullApp fixture bytes changed: '+path
    assert len(row['reverse_edits']) == 1
    edit = row['reverse_edits'][0]
    assert edit['before'] == '' and edit['after'], 'Only the reviewed insertion is permitted'
    assert text.count(edit['after']) == 1, 'Missing/duplicate/changed FullApp insertion'
    restored = text.replace(edit['after'], edit['before'], 1).encode('utf-8')
    assert sha(restored) == row['baseline_sha256'], 'FullApp fixture inverse mismatch'
    return restored


def assert_menu_contract(profiles, baseline=None):
    """Inspect the LIVE body. Optional baseline is the verified real ZIP source."""
    menu = declaration(profiles, 'struct ReferenceScreenshotMenu: View {')
    body = declaration(menu, 'var body: some View {')
    scroll = declaration(body, 'ScrollView(.vertical) {')
    measuring = declaration(scroll, '.background {')
    assert len(re.findall(r'\bmenuContent\b', body)) == 1, 'Only one real menu row tree allowed'
    assert body.count('ScrollView(') == body.count('GeometryReader {') == 1
    assert re.search(r'menuContent\s*\.frame\(width: width\)\s*'
                     r'\.fixedSize\(horizontal: false, vertical: true\)\s*\.background \{', scroll), 'Measure same-width ideal-height real scroll content'
    assert scroll.count('.frame(width: width)') == 1
    for token in ['GeometryReader { geometry in', 'Color.clear',
                  '.onAppear { updateContentHeight(geometry.size.height) }',
                  '.onChange(of: geometry.size.height) { _, height in',
                  'updateContentHeight(height)']:
        assert token in measuring, 'Missing real-scroll geometry lifecycle: '+token
    assert measuring.count('GeometryReader {') == 1
    assert measuring.count('.onAppear') == measuring.count('.onChange') == 1
    for token in ['contentHeight', 'maxHeight', '.opacity(', '.hidden(',
                  '.allowsHitTesting(false)', '.accessibilityHidden(true)',
                  '.preference(', '.onPreferenceChange(', 'firstMatch']:
        assert token not in scroll, 'Hidden/state-dependent/duplicate row measurement: '+token
    assert '.onPreferenceChange(' not in body and '.background(alignment: .top)' not in body
    assert body.index('GeometryReader {') < body.index('.scrollBounceBehavior(.basedOnSize)')
    assert 'min(maxHeight ?? .greatestFiniteMagnitude,' in body
    assert 'contentHeight > 0 ? contentHeight : ReferenceMenuLayout.minimumHeight(items)' in body
    update = declaration(menu, 'private func updateContentHeight(_ measuredHeight: CGFloat) {')
    ordered = ['guard measuredHeight.isFinite, measuredHeight > 0',
               'let height = ceil(measuredHeight)', 'guard contentHeight != height',
               'contentHeight = height', 'onContentHeightChange(height)']
    assert all(update.count(t) == 1 for t in ordered), 'Finite/ceil/deduplicated callback must be unique'
    assert [update.index(t) for t in ordered] == sorted(update.index(t) for t in ordered)
    assert menu.count('onContentHeightChange(height)') == 1
    assert menu.count('private func updateContentHeight(') == 1
    rows = declaration(menu, 'private var menuContent: some View {')
    assert rows.count('Button(action: item.action)') == 1
    assert '.disabled(!item.isEnabled)' in rows
    assert '.font(.system(size: textSize, weight: .regular))' in rows
    assert '.accessibilityIdentifier(item.accessibilityID ?? "\\(identifier).item.\\(index)")' in rows
    assert '.lineLimit(' not in menu and 'firstMatch' not in menu
    if baseline is not None:
        old = declaration(baseline, 'struct ReferenceScreenshotMenu: View {')
        old_body = declaration(old, 'var body: some View {')
        assert baseline.replace(old_body, '<BODY>', 1) == profiles.replace(body, '<BODY>', 1), 'Only exact body may change'
        assert rows == declaration(old, 'private var menuContent: some View {'), 'Business rows/actions/font/IDs changed'
        assert update == declaration(old, 'private func updateContentHeight(_ measuredHeight: CGFloat) {'), 'Height callback changed'
        overlay = 'struct ReferenceAnchoredMenuOverlay: View {'
        assert declaration(profiles, overlay) == declaration(baseline, overlay), 'Overlay changed'


def read_archive(path):
    assert sha(path.read_bytes()) == single.BASELINE_ARCHIVE_SHA256, 'Not real pinned 0d85f6c ZIP'
    with zipfile.ZipFile(path) as z:
        assert z.testzip() is None
        members = [n for n in z.namelist() if not n.endswith('/')]
        assert len({n.split('/', 1)[0] for n in members}) == 1
        values = {n.split('/', 1)[1]: z.read(n) for n in members}
        assert len(values) == len(members), 'Duplicate ZIP entries'
        return values


def rejected(call, label):
    try:
        call()
    except AssertionError:
        return 1
    raise AssertionError('Unauthorized mutation accepted: '+label)


def contract_negatives(source, two_tree_source):
    """Exercise structural checks independently of any frozen whole-file SHA."""
    menu = declaration(source, 'struct ReferenceScreenshotMenu: View {')
    body = declaration(menu, 'var body: some View {')
    scroll = declaration(body, 'ScrollView(.vertical) {')
    measuring = declaration(scroll, '.background {')
    moved = body.replace(measuring, '', 1).replace('.scrollBounceBehavior', measuring+'\n        .scrollBounceBehavior', 1)
    body_mutations = [
        (body.replace('menuContent', 'menuContent\n            menuContent', 1), 'second row tree'),
        (body.replace('.frame(width: width)', '.frame(width: width / 2)', 1), 'wrong measuring width'),
        (body.replace('.fixedSize(horizontal: false, vertical: true)', '.fixedSize(horizontal: false, vertical: false)', 1), 'non-ideal height'),
        (moved, 'geometry outside real scroll content'),
        (body.replace('Color.clear', 'Color.clear.opacity(0)', 1), 'hidden measurement'),
        (body.replace('Color.clear', 'Color.clear.frame(height: contentHeight)', 1), 'viewport state dependency'),
        (body.replace('Color.clear', 'Color.clear.frame(height: maxHeight)', 1), 'viewport cap dependency'),
        (body.replace('Color.clear', 'Color.clear.allowsHitTesting(false)', 1), 'noninteractive substitute'),
        (body.replace('.onChange(of: geometry.size.height)', '.onPreferenceChange(ReferenceMenuContentHeightKey.self)', 1), 'old preference callback'),
        (body.replace('.onAppear { updateContentHeight(geometry.size.height) }', '.onAppear { updateContentHeight(geometry.size.height) }\n                            .onAppear { updateContentHeight(geometry.size.height) }', 1), 'duplicate lifecycle'),
    ]
    cases = [(source.replace(body, changed, 1), label) for changed, label in body_mutations]
    for before, after, label in [
        ('guard measuredHeight.isFinite, measuredHeight > 0', 'guard measuredHeight > 0', 'missing finite guard'),
        ('let height = ceil(measuredHeight)', 'let height = measuredHeight', 'missing ceil'),
        ('guard contentHeight != height', 'guard true', 'missing deduplication'),
        ('onContentHeightChange(height)', 'onContentHeightChange(height)\n        onContentHeightChange(height)', 'duplicate parent callback'),
    ]:
        assert source.count(before) == 1, 'No-op contract negative: '+label
        cases.append((source.replace(before, after, 1), label))
    cases.append((two_tree_source, 'original two-tree regression'))
    for changed, label in cases:
        assert changed != source, 'No-op contract negative: '+label
        try:
            assert_menu_contract(changed)
        except (AssertionError, RuntimeError):
            pass
        else:
            raise AssertionError('Structural contract accepted '+label)
    return len(cases)


def fixture_review_negatives():
    count = 0
    for row in load_fixture_review()['files']:
        path = row['path']
        raw = (ROOT/path).read_bytes()
        fragment = row['reverse_edits'][0]['after'].encode()
        assert raw.count(fragment) == 1
        for changed in [raw+b'\n// unauthorized fixture drift\n', raw.replace(fragment, b'', 1),
                        raw+fragment, raw.replace(fragment, fragment+b'\n// tampered insertion\n', 1)]:
            assert changed != raw
            count += rejected(lambda: reverse_reviewed_fullapp_fixture(path, changed), 'fixture comment/missing/duplicate/tamper')
    count += rejected(lambda: reverse_reviewed_fullapp_fixture('tools/fixture/UIRepairRenderUITests.swift', b''), 'unreviewed fixture path')
    with tempfile.TemporaryDirectory(prefix='single-tree-fixture-review-negative-') as tmp:
        home = Path(tmp)
        (home/'fixture').mkdir()
        filename = 'SingleTreeMenuFullAppFixtureReview0d85f6c.json'
        (home/'fixture'/filename).write_bytes((ROOT/'tools/fixture'/filename).read_bytes()+b'\n')
        with patch(__name__+'.__file__', str(home/'test_single_tree_menu_repair.py')):
            count += rejected(load_fixture_review, 'fixture review manifest tamper')
    return count


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-only', action='store_true', required=True)
    parser.add_argument('--baseline-archive', type=Path)
    args = parser.parse_args()
    manifest = single.load_manifest()
    paths = {r['path'] for r in manifest['files']} | set(manifest['unchanged_swift_sha256'])
    actual = {str(p.relative_to(ROOT)) for d in ['ConcordiOS', 'PacketTunnel'] for p in (ROOT/d).rglob('*.swift')}
    assert paths == actual and len(paths) == 118, 'Production Swift path set changed'
    inverse = {}
    negatives = 0
    for path in sorted(paths):
        raw = (ROOT/path).read_bytes()
        source = raw.decode('utf-8')
        assert source.encode('utf-8') == raw
        inverse[path] = single.reverse_single_tree_menu(path, source)
        imported = re.search(r'^import \S+', source, re.M)
        dependency = source[:imported.start()]+'import MissingFramework'+source[imported.end():] if imported else 'import MissingFramework\n'+source
        for changed, label in [(source+'\n// unauthorized comment drift\n', 'comment'), (dependency, 'dependency')]:
            negatives += rejected(lambda: single.reverse_single_tree_menu(path, changed), path+' '+label)
    source = (ROOT/single.PROFILE_PATH).read_text()
    assert_menu_contract(source, inverse[single.PROFILE_PATH])
    structural_negatives = contract_negatives(source, inverse[single.PROFILE_PATH])
    facility_negatives = fixture_review_negatives()
    row = manifest['files'][0]
    edit = row['reverse_edits'][0]
    assert source.count(edit['after']) == 1
    for changed, label in [
        (inverse[single.PROFILE_PATH], 'old two-tree source'),
        (source.replace(edit['after'], '', 1), 'missing fragment'),
        (source+edit['after'], 'duplicate fragment'),
        (source.replace(edit['after'], edit['after']+'\n// changed reviewed body\n', 1), 'tampered fragment'),
        (source.replace('Button(action: item.action)', 'Button(action: {})', 1), 'business action'),
        (source.replace('.disabled(!item.isEnabled)', '.disabled(false)', 1), 'disabled state'),
        (source.replace('.font(.system(size: textSize, weight: .regular))', '.font(.system(size: 12, weight: .regular))', 1), 'row font'),
        (source.replace('item.accessibilityID ??', 'nil ??', 1), 'row ID'),
    ]:
        assert changed != source, 'No-op negative: '+label
        negatives += rejected(lambda: single.reverse_single_tree_menu(single.PROFILE_PATH, changed), label)
    negatives += rejected(lambda: single.reverse_single_tree_menu('ConcordiOS/Unreviewed.swift', 'import SwiftUI\n'), 'unknown path')
    with tempfile.TemporaryDirectory(prefix='single-tree-manifest-negative-') as tmp:
        home = Path(tmp)
        (home/'fixture').mkdir()
        (home/'fixture/SingleTreeMenuBaseline0d85f6c.json').write_bytes((ROOT/'tools/fixture/SingleTreeMenuBaseline0d85f6c.json').read_bytes()+b'\n')
        with patch.object(single, '__file__', str(home/'single_tree_menu_business_guard.py')):
            negatives += rejected(single.load_manifest, 'manifest tamper')
    for path, digest in manifest['protected_manifest_sha256'].items():
        assert sha((ROOT/path).read_bytes()) == digest, 'Historical manifest changed: '+path
    for path, digest in manifest['historical_test_hash_literals_sha256'].items():
        assert literal_digest((ROOT/path).read_bytes()) == digest, 'Historical SHA literals changed: '+path
    for path, digest in manifest['protected_legacy_fixture_sha256'].items():
        raw = (ROOT/path).read_bytes()
        if path in FULL_APP_REVIEW_PATHS:
            raw = reverse_reviewed_fullapp_fixture(path, raw)
        elif path in {r['path'] for r in facility.load_review()['files']}:
            raw = facility.reverse_reviewed_fixture(path, raw)
        assert sha(raw) == digest, 'Original render/native/FullApp fixture changed: '+path
    import runtime_chrome_business_guard as runtime
    import rounded_chrome_business_guard as rounded
    import all_pages_business_guard as navigation
    for module, reverse, expected_commit in [
        (runtime, runtime.reverse_runtime_chrome, '034cc944ca143fd91c08570b604fe6ce3b5e8f19'),
        (rounded, rounded.reverse_rounded_chrome, 'bc37b30772ff2488e00228f12902f61abf280f0e'),
        (navigation, navigation.reverse_all_page_navigation, 'a102337410aad62cb7acd7b6dd9d153bfbabd524'),
    ]:
        old = module.load_manifest()
        assert old['baseline_commit'] == expected_commit, 'Old load_manifest semantics changed'
        expected = dict(old['unchanged_swift_sha256'])
        expected.update({r['path']: r['baseline_sha256'] for r in old['files']})
        assert set(expected) == paths
        for path in sorted(paths):
            assert sha(reverse(path, (ROOT/path).read_text()).encode()) == expected[path], 'Historical inverse chain failed: '+path
    archive_path = args.baseline_archive
    if archive_path is None:
        local = ROOT.parent/'runtime-chrome-source-0d85f6c.zip'
        if local.exists():
            archive_path = local
    if archive_path is not None:
        archive = read_archive(archive_path)
        baseline = {p: b for p,b in archive.items() if p.endswith('.swift') and p.startswith(('ConcordiOS/', 'PacketTunnel/'))}
        assert set(baseline) == paths
        for path in sorted(paths):
            assert inverse[path].encode() == baseline[path], 'Real 0d85f6c ZIP full-file BYTE mismatch: '+path
        assert_menu_contract(source, baseline[single.PROFILE_PATH].decode())
        for path, digest in manifest['protected_manifest_sha256'].items():
            assert sha(archive[path]) == digest and (ROOT/path).read_bytes() == archive[path]
        for path, digest in manifest['historical_test_hash_literals_sha256'].items():
            assert literal_digest(archive[path]) == digest
        print('PASS SOURCE: ALL 118 inverse Swift files equal real pinned 0d85f6c ZIP BYTE FOR BYTE; 1 reviewed / 117 unchanged')
    else:
        print('ARCHIVE_COMPARISON_NOT_RUN: 118 full-file SHA checks only; supply --baseline-archive for independent ZIP bytes')
    print('PASS SOURCE: one real scroll row tree; same-width ideal-height geometry; finite/ceil/deduplicated callback; exact business rows/actions/IDs/font/overlay')
    print('PASS SOURCE: 0d85f6c -> 034cc94 -> bc37b30 -> a102337, 118 files each; old load_manifest semantics preserved')
    print('PASS SOURCE:', len(manifest['protected_manifest_sha256']), 'original manifest bytes;', len(manifest['historical_test_hash_literals_sha256']), 'original Python SHA-literal multisets unchanged')
    print('PASS SOURCE:', negatives, 'comment/dependency/action/disabled/font/ID/old/missing/duplicate/tamper/unknown/manifest negatives rejected')
    print('PASS SOURCE:', structural_negatives, 'independent structural regressions rejected without whole-file SHA checks')
    print('PASS SOURCE: exact two-file FullApp fixture-only inverse to original frozen fixture hashes;', facility_negatives, 'fixture negatives; total new negatives:', negatives+structural_negatives+facility_negatives)
    print('SOURCE_ONLY_NOT_RENDERED: no SDK/native UI/AX, 41 screenshots, pixels, real scrolling or tap PASS')


if __name__ == '__main__':
    main()
