#!/usr/bin/env python3
"""SOURCE_ONLY_NOT_RENDERED: direct live Swift contracts and exact 034 inverse.

No SDK, pixels, UIKit, native toolbar/AX geometry, scroll or tap execution.
--baseline-archive performs an additional BYTE comparison of ALL 118 files
against the real pinned ZIP. Auto-detects the local ZIP; CI can supply its path.
No inverse is ever passed to an SDK, renderer, source extractor or FullApp test.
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
import runtime_chrome_business_guard as runtime

ROOT = Path(__file__).resolve().parents[1]


def sha(data):
    return hashlib.sha256(data).hexdigest()


def assert_runtime_contract(root):
    """Inspect CURRENT production directly, not any reconstructed Swift."""
    profiles = (root/'ConcordiOS/Views/ProfilesView.swift').read_text()
    menu = declaration(profiles, 'struct ReferenceScreenshotMenu: View {')
    measuring = menu.split('.background(alignment: .top)', 1)[1].split(
        '.background(ConcordTheme.cardBackground, in: RoundedRectangle', 1)[0]
    for token in ['menuContent', '.frame(width: width)',
                  '.fixedSize(horizontal: false, vertical: true)',
                  'GeometryReader { geometry in',
                  '.onAppear { updateContentHeight(geometry.size.height) }',
                  '.onChange(of: geometry.size.height) { _, height in',
                  'updateContentHeight(height)', '.opacity(0)',
                  '.allowsHitTesting(false)', '.accessibilityHidden(true)']:
        assert token in measuring, 'Missing real menu geometry chain: '+token
    assert 'contentHeight' not in measuring and 'maxHeight' not in measuring, 'Measurement reads viewport state'
    assert '.hidden()' not in measuring and '.preference(' not in measuring, 'Old hidden preference dependency returned'
    assert '.onPreferenceChange(' not in menu, 'Menu height must use the actual geometry lifecycle'
    update = declaration(menu, 'private func updateContentHeight(_ measuredHeight: CGFloat) {')
    for token in ['guard measuredHeight.isFinite, measuredHeight > 0',
                  'let height = ceil(measuredHeight)', 'guard contentHeight != height',
                  'contentHeight = height', 'onContentHeightChange(height)']:
        assert token in update, 'Missing deduplicated measured-height update: '+token
    assert update.count('onContentHeightChange(height)') == 1
    assert update.index('guard contentHeight != height') < update.index('contentHeight = height') < update.index('onContentHeightChange(height)')
    for token in ['ScrollView(.vertical)', 'min(maxHeight ?? .greatestFiniteMagnitude,',
                  'contentHeight > 0 ? contentHeight : ReferenceMenuLayout.minimumHeight(items)',
                  '.multilineTextAlignment(.leading)', 'Button(action: item.action)', '.disabled(!item.isEnabled)']:
        assert token in menu, token
    assert '.lineLimit(' not in menu, 'Menu rows must not be truncated'
    assert 'static let rootWidth: CGFloat = 169' in profiles
    assert 'static func minimumHeight' in profiles
    overlay = declaration(profiles, 'struct ReferenceAnchoredMenuOverlay: View {')
    assert 'onContentHeightChange: { measuredHeight = $0 }' in overlay
    assert 'maxHeight: max(0, availableSize.height - origin.y - 16)' in overlay
    assert '.onTapGesture(perform: onDismiss)' in overlay
    ds = (root/'ConcordiOS/Views/DesignSystem.swift').read_text()
    nav = declaration(ds, 'private struct UpstreamNavBarModifier: ViewModifier {')
    leading = nav.split('private var leadingContent: some View {', 1)[1].split('func body(content:', 1)[0]
    assert 'UpstreamBackButton()' in leading and 'Text(title)' in leading
    for token in ['.font(.body.weight(.regular))', '.foregroundStyle(ConcordTheme.onSurface)',
                  '.lineLimit(1)', '.minimumScaleFactor(0.8)', '.accessibilityAddTraits(.isHeader)']:
        assert token in leading, token
    # Exact title width repair is finalized after the production agent's report.
    assert '.fixedSize(horizontal: true, vertical: false)' in leading, 'Native leading title needs its intrinsic width'
    assert nav.count('ToolbarItem(placement: .topBarLeading) { leadingContent }') == 3
    for token in ['.navigationBarBackButtonHidden(true)', '.navigationTitle("")',
                  '.toolbar(.visible, for: .navigationBar)', '.concordNavBarBackground()',
                  '.sharedBackgroundVisibility(.hidden)', '#if compiler(>=6.2)']:
        assert token in nav, token
    back = declaration(ds, 'struct UpstreamBackButton: View {')
    for token in ['action?() ?? dismiss()', '.frame(width: 44, height: 44)',
                  '.background(ConcordTheme.cardBackground, in: Circle())',
                  '.contentShape(Circle())', '.buttonStyle(UpstreamSwellTintButtonStyle())']:
        assert token in back, token
    dns = (root/'ConcordiOS/Views/CustomProfileDnsView.swift').read_text()
    assert '.background(presentation == .dns ? ConcordTheme.cardBackground : Color.clear, in: Circle())' in dns
    proxies = (root/'ConcordiOS/Views/CustomProxiesView.swift').read_text()
    for title in ['代理类型', '加密方式']:
        assert '.upstreamNavBar(title: "'+title+'")' in proxies


def reject(path, changed, label):
    try:
        runtime.reverse_runtime_chrome(path, changed)
    except AssertionError:
        return
    raise AssertionError('Unauthorized '+label+' accepted: '+path)


def read_archive(path):
    assert sha(path.read_bytes()) == runtime.BASELINE_ARCHIVE_SHA256, 'Not the pinned real 034 ZIP'
    with zipfile.ZipFile(path) as z:
        assert z.testzip() is None
        members = [n for n in z.namelist() if not n.endswith('/')]
        assert len({n.split('/', 1)[0] for n in members}) == 1
        value = {n.split('/', 1)[1]: z.read(n) for n in members}
        assert len(value) == len(members), 'Duplicate ZIP entry'
        return value


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-only', action='store_true', required=True)
    parser.add_argument('--baseline-archive', type=Path)
    args = parser.parse_args()
    assert_runtime_contract(ROOT)
    m = runtime.load_manifest()
    actual = {str(p.relative_to(ROOT)) for d in ['ConcordiOS', 'PacketTunnel'] for p in (ROOT/d).rglob('*.swift')}
    paths = {row['path'] for row in m['files']} | set(m['unchanged_swift_sha256'])
    assert paths == actual and len(paths) == 118, 'Production Swift set changed'
    inverse = {}
    mutations = 0
    for path in sorted(paths):
        raw = (ROOT/path).read_bytes()
        source = raw.decode('utf-8')
        assert source.encode('utf-8') == raw, 'Non-roundtrippable source'
        inverse[path] = runtime.reverse_runtime_chrome(path, source)
        reject(path, source+'\n// unauthorized comment drift\n', 'comment mutation')
        imported = re.search(r'^import \S+', source, re.M)
        dependency = source[:imported.start()]+'import MissingFramework'+source[imported.end():] if imported else 'import MissingFramework\n'+source
        reject(path, dependency, 'dependency mutation')
        mutations += 2
    for row in m['files']:
        path = row['path']
        source = (ROOT/path).read_text()
        assert sha(inverse[path].encode()) == row['baseline_sha256']
        reject(path, inverse[path], 'old unpatched runtime source')
        mutations += 1
        for e in row['reverse_edits']:
            assert source.count(e['after']) == 1
            for changed, label in [(source.replace(e['after'], '', 1), 'missing UI fragment'),
                                   (source+e['after'], 'duplicate UI fragment'),
                                   (source.replace(e['after'], e['after']+'\n// tampered reviewed fragment\n', 1), 'tampered UI fragment')]:
                reject(path, changed, label)
                mutations += 1
    business_mutations = [
        ('ConcordiOS/Views/ProfilesView.swift', 'Button(action: item.action)', 'Button(action: {})'),
        ('ConcordiOS/Views/DesignSystem.swift', 'UpstreamBackButton()', 'UpstreamBackButton { }'),
        ('ConcordiOS/Models/AppCore.swift', 'import ', '// unauthorized business change\nimport '),
    ]
    for path, before, after in business_mutations:
        source = (ROOT/path).read_text()
        assert before in source
        reject(path, source.replace(before, after, 1), 'business action/body mutation')
        mutations += 1
    reject('ConcordiOS/Unreviewed.swift', 'import SwiftUI\n', 'added source path')
    with tempfile.TemporaryDirectory(prefix='runtime-manifest-negative-') as tmp:
        home = Path(tmp)
        (home/'fixture').mkdir()
        (home/'fixture/RuntimeChromeBaseline034cc94.json').write_bytes(
            (ROOT/'tools/fixture/RuntimeChromeBaseline034cc94.json').read_bytes()+b'\n')
        with patch.object(runtime, '__file__', str(home/'runtime_chrome_business_guard.py')):
            try:
                runtime.load_manifest()
            except AssertionError:
                pass
            else:
                raise AssertionError('Tampered manifest accepted')
    for path, expected in m['protected_manifest_sha256'].items():
        assert sha((ROOT/path).read_bytes()) == expected, 'Old manifest re-recorded: '+path
    for path, expected in m['historical_test_hash_literals_sha256'].items():
        values = sorted(re.findall(r"['\"]([0-9a-f]{64})['\"]", (ROOT/path).read_text()))
        assert sha(json.dumps(values).encode()) == expected, 'Old business/hash literal changed: '+path
    from rounded_chrome_business_guard import load_manifest as rounded_manifest, reverse_rounded_chrome
    from all_pages_business_guard import load_manifest as navigation_manifest, reverse_all_page_navigation
    for loader, reverse, expected_commit in [
        (rounded_manifest, reverse_rounded_chrome, 'bc37b30772ff2488e00228f12902f61abf280f0e'),
        (navigation_manifest, reverse_all_page_navigation, 'a102337410aad62cb7acd7b6dd9d153bfbabd524'),
    ]:
        old = loader()
        assert old['baseline_commit'] == expected_commit, 'load_manifest semantics changed'
        expected = dict(old['unchanged_swift_sha256'])
        expected.update({row['path']: row['baseline_sha256'] for row in old['files']})
        assert set(expected) == paths
        for path in sorted(paths):
            assert sha(reverse(path, (ROOT/path).read_text()).encode()) == expected[path], 'Historical chain failed: '+path
    archive_path = args.baseline_archive
    if archive_path is None:
        local = ROOT.parent/'rounded-chrome-source-034cc94.zip'
        if local.exists():
            archive_path = local
    if archive_path is not None:
        archive = read_archive(archive_path)
        baseline = {n: b for n,b in archive.items() if n.endswith('.swift') and n.startswith(('ConcordiOS/', 'PacketTunnel/'))}
        assert set(baseline) == paths
        for path in sorted(paths):
            assert inverse[path].encode() == baseline[path], 'Real ZIP full-file inverse mismatch: '+path
        # Freeze did not swallow business rows/actions or unrelated declarations.
        for row in m['files']:
            path = row['path']
            old = baseline[path].decode()
            current = (ROOT/path).read_text()
            signature = row['declaration']
            old_decl = declaration(old, signature)
            new_decl = declaration(current, signature)
            assert old.replace(old_decl, '<UI>', 1) == current.replace(new_decl, '<UI>', 1)
            if path.endswith('/ProfilesView.swift'):
                assert declaration(old_decl, 'private var menuContent: some View {') == declaration(new_decl, 'private var menuContent: some View {'), 'Menu business rows changed'
        for path in m['protected_manifest_sha256']:
            assert (ROOT/path).read_bytes() == archive[path], 'Old ZIP manifest bytes changed'
        print('PASS SOURCE: real pinned 034cc94 ZIP, ALL 118 inverse files compared BYTE FOR BYTE; 2 reviewed / 116 unchanged')
    else:
        print('ARCHIVE_COMPARISON_NOT_RUN: 118 pinned full-file SHA checks passed; supply --baseline-archive for independent ZIP byte comparison')
    print('PASS SOURCE: direct CURRENT production geometry lifecycle, capped scrolling, no row truncation, intrinsic native title width, 44pt/DNS-only circles and picker coverage')
    print('PASS SOURCE: exact 034 -> bc37 -> a102 chain; old manifests and every historical SHA literal unchanged')
    print('PASS SOURCE:', mutations, 'business/dependency/comment/missing/duplicate/tampered-fragment mutations rejected; added path and manifest tamper rejected')
    print('SOURCE_ONLY_NOT_RENDERED: no SDK typecheck, pixels, toolbar AX bounds, real scroll/tap, native navigation or visual PASS')


if __name__ == '__main__':
    main()
