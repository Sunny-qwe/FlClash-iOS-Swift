#!/usr/bin/env python3
"""Profile/advanced-proxy menu repair contracts (no user data or network).

--source-only checks frozen production SHA, menu action bodies and bounded
geometry source/specification. It does NOT compile or render SwiftUI.
Default additionally compiles/runs the extracted REAL ReferenceMenuLayout and
ReferenceScreenshotMenuItem with swiftc. Native SwiftUI render is a separate test.
All frozen SHA below come from bcbc9fd (exact remote 73df082 source snapshot),
not from edited HEAD. Do not regenerate them to accept a business change.
"""
from pathlib import Path
import argparse
import hashlib
import re
import runpy
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
VIEWS = ROOT / 'ConcordiOS/Views'
PROFILES = (VIEWS / 'ProfilesView.swift').read_text()
PROXIES = (VIEWS / 'CustomProxiesView.swift').read_text()
DESIGN = (VIEWS / 'DesignSystem.swift').read_text()
block = runpy.run_path(str(ROOT / 'tools/test_profiles_video.py'))['block']


def between(source, begin, end=None):
    assert source.count(begin) == 1, begin
    start = source.index(begin)
    return source[start:source.index(end, start) if end else None]


def sha(source, expected, label):
    actual = hashlib.sha256(source.encode()).hexdigest()
    assert actual == expected, f'PROTECTED ORIGINAL CHANGED: {label}: {actual}'


def protected_originals():
    # Only the NEW, separately pinned navigation-boundary diff is reversed
    # for historical hashes. Live menu/UI and extracted Swift use real bytes.
    from all_pages_business_guard import reverse_all_page_navigation
    profiles_for_hash = reverse_all_page_navigation('ConcordiOS/Views/ProfilesView.swift', PROFILES)
    proxies_for_hash = reverse_all_page_navigation('ConcordiOS/Views/CustomProxiesView.swift', PROXIES)
    # Broad unmodified ranges protect all imports/exporters, core validation,
    # protocol forms, quick editing, selection/delete, save/bake and raw nodes.
    ranges = [
        (profiles_for_hash, 'import SwiftUI', 'struct ProfilesView:',
         '9c3cb0cb9fd8556918a95bc59b8fd35a5eafe2fed2b8d14f5bc9397b9850b7f5'),
        (profiles_for_hash, '            .navigationDestination(for: ProfileNavDestination.self)',
         '    // MARK: - Add menu',
         '0c7545600a9f886f716b7dad4bf021f66384f9177cf6fa1466224100d09880fc'),
        (profiles_for_hash, '    // MARK: - Grid of cards', '// Anchor preferences',
         '2bb3cbb1c38acb4d59b5928f9a11e288988e4faa9f810a1f9815d8264e7c6561'),
        (proxies_for_hash, '    private var isSelecting:', '    var body: some View {',
         'b20a6d25c2ae719e282b5ed59f3991df4a879b4f627f3355487cfe3c3f1ad271'),
        (proxies_for_hash, '    @ViewBuilder private var auxiliaryActions:', None,
         '60f0372f38080e5e522774c163d27b55fa184737d4357813785712485f5c1b9b'),
        (proxies_for_hash, '        .alert("删除所选的', '    private var proxyPageBar:',
         'ee83fe9565b09d7b5347d570eacebac846fda7608151a04a08f410435275f112'),
    ]
    for source, begin, end, expected in ranges:
        sha(between(source, begin, end), expected, begin)
    for name, expected in {
        'CustomProxyStore.swift': '0b1031b9e2896a811e4b2505a48f8f214124d400f98a17c48f40518dfdf6cbac',
        'ProfileStore.swift': 'c7c8bf7cf6ac3249ff37dc404d81ec3f5a463f68411c5441c4229cc2c7e9b71f',
        'CustomProfileStore.swift': '21452854fd6450ca2e999cb46a33186ec65d567c21d06ff91299899a1a9c66cd',
    }.items():
        sha((ROOT / 'ConcordiOS/Models' / name).read_text(), expected, name)
    # Strict inverse canonicalization removes ONLY newly introduced icon/ID
    # metadata. The entire original four action bodies remain byte-for-byte.
    add = between(profiles_for_hash, '    private var addProfileMenuItems:', '    // MARK: - Empty state')
    for metadata in [
        ', accessibilityID: "profiles.addMenu.qr"',
        ',\n                                        accessibilityID: "profiles.addMenu.file"',
        ',\n                                        accessibilityID: "profiles.addMenu.link"',
        ',\n                                        accessibilityID: "profiles.addMenu.custom", gridPlus: true',
    ]:
        assert add.count(metadata) == 1, metadata
        add = add.replace(metadata, '')
    sha(add, 'e60cfb85f12885428687ad0c5ac15bc1107ecf98f20ed367a5c6812d4ea084c2',
        'profile menu: inverse presentation metadata only')
    bar = between(profiles_for_hash, '    private var profilePageBar:', '    // This view owns presentation.')
    # Reverse exactly the two display-only additions, never any action body.
    for now, original in [
        ('                    },\n                    backgroundRole: .pageRaised\n', '                    }\n'),
        ('                .accessibilityIdentifier("profiles.refreshSort")\n', ''),
    ]:
        assert bar.count(now) == 1
        bar = bar.replace(now, original)
    sha(bar, 'aeaf85ac75410affcb245cb97ac2abf1d10a485354d9c2e450c9213bedf17089',
        'refresh/sort/add actions: inverse role/ID only')
    print('PASS source: 6 complete original ranges + 3 whole models frozen; profile menu and bar canonical SHA unchanged')


def action(source, identifier):
    marker = f'accessibilityID: "{identifier}"'
    assert source.count(marker) == 1, identifier
    text = block(source, marker)
    return text[text.index('{') + 1:-1].strip()


def compact(text):
    return re.sub(r'\s+', ' ', text).strip()


def menu_actions():
    expected = {
        'add': 'addProxy()',
        'quickEdit': 'Task { await openQuickEdit() }',
        'customEditor': '''let created = customStore.addProfile(name: "profiles.new.defaultName".l10n)
            createdProfileID = created.id
            showCreatedEditor = true''',
        'copyLinks': 'Task { await copyShareLinks(for: store.proxies) }',
        'openVPNLink': 'showOpenVPNImportSheet = true',
        'openVPNFile': 'FileImportPresenter.shared.present { url in handleOvpnPickedFile(.success([url])) }',
        'select': 'selectedProxyIDs = visibleSelectionIDs',
    }
    for suffix, original in expected.items():
        body = action(PROXIES, 'proxies.addMenu.' + suffix)
        assert body.startswith('presentedProxyMenu = nil\n'), suffix
        # Remove precisely the dismiss assignment, not arbitrary state writes.
        body = body[len('presentedProxyMenu = nil\n'):]
        assert compact(body) == compact(original), (suffix, body)
    assert action(PROXIES, 'proxies.addMenu.more') == 'presentedProxyMenu = .more'
    assert action(PROXIES, 'proxies.addMenu.back') == 'presentedProxyMenu = .root'
    menu = block(PROXIES, 'private func proxyMenuItems(')
    assert 'isEnabled: !store.proxies.isEmpty' in menu
    assert 'isEnabled: !visibleSelectionIDs.isEmpty' in menu
    assert menu.count('if hasNodes {') == 2
    assert 'hasSubmenu: true' in menu
    bar = block(PROXIES, 'private var proxyPageBar:')
    assert 'Menu {' not in bar
    for token in ['selectedProxyIDs.removeAll()', 'showDeleteSelectedConfirm = true',
                  'selectedProxyIDs.subtracting(visible)', 'selectedProxyIDs.union(visible)',
                  'UpstreamBackButton { dismiss() }', 'value: .bounds',
                  '.accessibilityIdentifier("proxies.add")']:
        assert token in bar, token
    assert '.onChange(of: isSelecting)' in PROXIES
    assert '.overlayPreferenceValue(ProxyAddMenuAnchorKey.self)' in PROXIES
    assert 'ReferenceAnchoredMenuOverlay(anchor: geometry[anchor]' in PROXIES
    assert '.safeAreaInset(edge: .top, spacing: 0) { proxyPageBar }' in PROXIES
    assert '.contextMenu { auxiliaryActions }' in PROXIES
    print('PASS source: 7 original proxy leaf actions + more/back; disabled, selection, importer and context-menu routes retained')


def presentation_contracts():
    role = block(DESIGN, 'enum UpstreamBarBackgroundRole')
    assert 'case pageRaised' in role and 'case cardRaised' in role
    assert 'guard !ThemeStore.shared.isDark, ConcordTheme.usesUpstreamDefaultPalette' in role
    assert 'case .pageRaised: return ConcordTheme.cardBackground' in role
    assert 'case .cardRaised, .legacyTonal: return ConcordTheme.tonalFill' in role
    for name in ['struct UpstreamBarButton:', 'struct UpstreamBarButtonGroup:']:
        body = block(DESIGN, name)
        assert 'backgroundRole: UpstreamBarBackgroundRole = .legacyTonal' in body
        assert 'backgroundRole.fill' in body
    bar = block(PROFILES, 'private var profilePageBar:')
    assert 'backgroundRole: .pageRaised' in bar
    assert '.accessibilityIdentifier("profiles.refreshSort")' in bar
    assert '.frame(width: 44, height: 44)' in bar
    assert '.background(ConcordTheme.cardBackground, in: Circle())' in bar
    assert '.overlayPreferenceValue(ProfileAddMenuAnchorKey.self)' in PROFILES
    assert 'ReferenceAnchoredMenuOverlay(anchor: rect' in PROFILES
    all_views = '\n'.join(p.read_text() for p in VIEWS.glob('*.swift'))
    for name in ['ReferenceScreenshotMenu', 'ReferenceScreenshotMenuItem', 'ReferenceAnchoredMenuOverlay']:
        assert len(re.findall(r'\bstruct\s+' + name + r'(?=[\s:<{])', all_views)) == 1
    menu = block(PROFILES, 'struct ReferenceScreenshotMenu:')
    for token in ['@ScaledMetric(relativeTo: .body)', 'ScrollView(.vertical)',
                  'Button(action: item.action)', '.disabled(!item.isEnabled)', 'minHeight: 47',
                  '.frame(height: 1)', '.padding(.vertical, 8)', '.padding(.vertical, 12)',
                  '.font(.system(size: 20, weight: .regular))',
                  '.fixedSize(horizontal: false, vertical: true)',
                  '.accessibilityIdentifier(item.accessibilityID', 'if item.gridPlus',
                  'Image(systemName: "plus")', 'if item.hasSubmenu']:
        assert token in menu, token
    assert '.lineLimit(1)' not in menu, 'AX and longer submenu labels must wrap'
    assert 'ZStack(alignment: .topTrailing)' in menu
    assert '.frame(width: 10, height: 10)' in menu, 'reference grid-plus replaces the top-right cell'
    assert menu.index('Image(systemName: item.systemImage)') < menu.index('Text(item.title)')
    overlay = block(PROFILES, 'struct ReferenceAnchoredMenuOverlay:')
    for token in ['dynamicTypeSize.isAccessibilitySize', '.onTapGesture(perform: onDismiss)',
                  '.accessibilityAction(.escape, onDismiss)', 'maxHeight:',
                  'ReferenceMenuLayout.origin(', 'ReferenceScreenshotMenu(items: items']:
        assert token in overlay, token
    layout = block(PROFILES, 'enum ReferenceMenuLayout')
    for token in ['rootWidth: CGFloat = 169', 'screenMargin: CGFloat = 16',
                  'anchorOverlap: CGFloat = 8', 'expanded ? 280 : rootWidth',
                  'anchor.maxX - width', 'anchor.minY - anchorOverlap']:
        assert token in layout, token
    assert 'anchor.maxY' not in layout
    # Specification checks supplement (not pretend to execute) the real source.
    assert 0.432 <= 169 / 390 <= 0.435
    assert 220 <= 4 * 47 + 17 + 16 <= 222
    for available in [0, 24, 100, 320, 390, 844, 1024]:
        for expanded in [False, True]:
            width = min(280 if expanded else 169, max(0, available - 32))
            assert 0 <= width <= max(0, available - 32)
    print('PASS source: page/card surface roles, 44pt add circle, left icons/grid-plus, 169pt/221pt spec, bounded/scrollable AX and overlay contract')


SWIFT_CASES = r'''
func expect(_ yes: @autoclosure () -> Bool, _ message: String) {
    if !yes() { fatalError(message) }
}
let row = ReferenceScreenshotMenuItem(title: "二维码", systemImage: "qrcode", action: {})
let divided = ReferenceScreenshotMenuItem(title: "自定义", systemImage: "square.grid.2x2", dividerBefore: true, action: {})
expect(ReferenceMenuLayout.minimumHeight([row, row, row, divided]) == 221, "four rows 221pt")
expect(ReferenceMenuLayout.width(available: 390, expanded: false) / 390 >= 0.432, "root width lower")
expect(ReferenceMenuLayout.width(available: 390, expanded: false) / 390 <= 0.435, "root width upper")
expect(ReferenceMenuLayout.width(available: 390, expanded: true) == 280, "submenu width")
for available in [CGFloat(0), 24, 100, 320, 390, 844, 1024] {
    for expanded in [false, true] {
        let w = ReferenceMenuLayout.width(available: available, expanded: expanded)
        expect(w >= 0 && w <= max(0, available - 32), "bounded width")
    }
}
let frame = CGSize(width: 390, height: 700)
let anchor = CGRect(x: 330, y: 6, width: 44, height: 44)
let top = ReferenceMenuLayout.origin(anchor: anchor, size: frame, width: 169, height: 221)
expect(top == CGPoint(x: 205, y: 0), "overlaps trigger and top clamps")
let middle = ReferenceMenuLayout.origin(anchor: CGRect(x: 330, y: 100, width: 44, height: 44), size: frame, width: 169, height: 221)
expect(middle == CGPoint(x: 205, y: 92), "overAnchorEnd overlap 8, NOT below")
let bottom = ReferenceMenuLayout.origin(anchor: CGRect(x: 330, y: 680, width: 44, height: 44), size: frame, width: 280, height: 440)
expect(bottom.y == 244 && bottom.x == 94, "bottom and right clamp")
let tall = ReferenceMenuLayout.origin(anchor: anchor, size: frame, width: 280, height: 900)
expect(tall.y == 0, "AX oversize origin clamped; owner scrolls")
print("PASS extracted PRODUCTION Swift geometry/menu item: bounds, overlap, widths and four-row height")
'''


def swift_geometry():
    if not shutil.which('swiftc'):
        raise SystemExit('FAIL: swiftc unavailable; use explicit --source-only. No compile/render was performed.')
    production = '\n\n'.join(block(PROFILES, name) for name in [
        'struct ReferenceScreenshotMenuItem', 'enum ReferenceMenuLayout'])
    with tempfile.TemporaryDirectory(prefix='profile-menu-repair-') as folder:
        source, binary = Path(folder) / 'main.swift', Path(folder) / 'check'
        source.write_text('import Foundation\nimport CoreGraphics\n' + production + '\n' + SWIFT_CASES)
        subprocess.run(['swiftc', str(source), '-o', str(binary)], check=True)
        subprocess.run([str(binary)], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-only', action='store_true')
    args = parser.parse_args()
    protected_originals()
    menu_actions()
    presentation_contracts()
    if not args.source_only:
        swift_geometry()
    print('LIMITATION: ' + ('SOURCE-ONLY; no Swift compilation; ' if args.source_only else '') +
          'no SwiftUI build/native menu taps, safe-area/rotation, Dynamic Type, VoiceOver or device pixels verified here.')


if __name__ == '__main__':
    main()
