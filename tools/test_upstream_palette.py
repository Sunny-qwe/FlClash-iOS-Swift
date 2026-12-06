#!/usr/bin/env python3
"""Static role/wiring checks, NOT SwiftUI execution. Real UIKit colour read-back
is mandatory in test_navigation_dock_render.py on macOS/iOS Simulator.
"""
from pathlib import Path
import re
from test_navigation_dock_render import declaration

ROOT = Path(__file__).resolve().parents[1]
theme = (ROOT / 'ConcordiOS/Views/DesignSystem.swift').read_text()
store = (ROOT / 'ConcordiOS/Models/ThemeStore.swift').read_text()
content = (ROOT / 'ConcordiOS/ContentView.swift').read_text()
palette = declaration(theme, 'enum UpstreamLightPalette {')
expected = {'primary': '007AFF', 'page': 'EFEDF0', 'surfaceBright': 'FCF8F9',
            'onSurface': '181C23', 'onSurfaceVariant': '414755',
            'surfaceContainerHighest': 'E4E2E4', 'outline': '717786'}
actual = dict(re.findall(r'static let (\w+): UInt32 = 0x([0-9A-F]{6})', palette))
assert actual == expected, (actual, expected)
assert 'Color(.sRGB' in palette and 'opacity: 1' in palette
roles = {'pageBackground': 'page', 'cardBackground': 'surfaceBright',
         'sheetBackground': 'surfaceBright', 'tabSelectedFill': 'page',
         'softFill': 'page', 'tonalFill': 'page', 'onSurface': 'onSurface',
         'onSurfaceVariant': 'onSurfaceVariant',
         'toggleTrackOff': 'surfaceContainerHighest', 'toggleThumbOff': 'outline'}
for role, value in roles.items():
    body = declaration(theme, '    static var ' + role + ': Color {')
    assert 'UpstreamLightPalette.color(UpstreamLightPalette.' + value + ')' in body, role
    if role != 'sheetBackground':
        assert 'usesUpstreamDefaultPalette' in body and 'isDark' in body, role
assert 'isDefaultBlueTheme && ThemeStore.shared.colorStyle == .vivid' in theme
assert 'ThemeStore.shared.accent == .blue && ThemeStore.shared.customAccentHex == nil' in theme
assert 'case .blue: return Color(.sRGB, red: 0, green: 122.0 / 255, blue: 1, opacity: 1)' in store
assert 'static let onPrimary: Color = .white' in theme
assert 'private var surface: Color { ConcordTheme.cardBackground }' in content
assert '.frame(width: geometry.size.width, height: barHeight, alignment: .topLeading)' in content
assert '.fill(ConcordTheme.onSurface.opacity(0.14))' in theme
assert '.foregroundStyle(ConcordTheme.onSurface)' in (ROOT / 'ConcordiOS/ConcordiOSApp.swift').read_text()
fixture = (ROOT / 'tools/fixture/NavigationDockRenderHarness.swift').read_text()
assert 'enum ConcordTheme' not in fixture, 'Cannot replace the production theme with a stub'
assert 'ProductionPaletteAudit.capture()' in fixture and 'UIColor(color).resolvedColor(with: traits)' in fixture
assert '.background(ConcordTheme.pageBackground)' in fixture
ui = (ROOT / 'tools/fixture/NavigationDockRenderUITests.swift').read_text()
for value in ['#EFEDF0', '#FCF8F9', '#007AFF', '#181C23', '#414755', '#FFFFFF']:
    assert value in ui, value
for key in ['customGuard', 'softGuard', 'customHexGuard', 'pureBlackPage']:
    assert key in ui, key
workflow = (ROOT / '.github/workflows/ios.yml').read_text()
assert workflow.count('python3 tools/test_upstream_palette.py') == 2
assert 'python3 tools/test_navigation_dock_render.py --artifacts-dir' in workflow
print('PASS source: exact pinned HCT roles, 10 component bindings, custom/dark guards, dock origin retained, mandatory production UIKit read-back wiring')
print('LIMITATION: static/source checks only; no Swift compilation, Simulator or device pixels verified by this command')
