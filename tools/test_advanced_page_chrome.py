#!/usr/bin/env python3
"""Explicit source-only contracts for Advanced page-owned chrome.

This verifies exact reviewed changes against the ACTUAL 7a63101 IPA source.
It is NOT Swift compilation, a full-App run or evidence that a device line is gone.
"""
from pathlib import Path
import argparse, hashlib, json
from test_navigation_dock_render import declaration

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--source-only', required=True, action='store_true')
parser.parse_args()
ROOT = Path(__file__).resolve().parents[1]
VIEWS = ROOT / 'ConcordiOS/Views'
manifest_path = ROOT / 'tools/fixture/AdvancedPageChromeBaseline7a63101.json'
assert hashlib.sha256(manifest_path.read_bytes()).hexdigest() == '9565ac447f9b3843ad501f89e0eb634f60b1559cde5eb0192acaf70a6055754e', 'reviewed literal reversal manifest changed'
manifest = json.loads(manifest_path.read_text())
assert manifest['baseline_commit'] == '7a63101bd7becb57a82e02eaa846b11f796b7ee1'


def check_frozen(row, source):
    from all_pages_business_guard import reverse_all_page_navigation
    source = reverse_all_page_navigation(row['path'], source)
    for edit in row['reverse_edits']:
        assert source.count(edit['after']) == 1, (row['path'], 'reviewed exact UI fragment changed')
        source = source.replace(edit['after'], edit['before'], 1)
    assert hashlib.sha256(source.encode()).hexdigest() == row['baseline_sha256'], (row['path'], 'business or unreviewed bytes changed')


for row in manifest['files']:
    source = (ROOT / row['path']).read_text()
    check_frozen(row, source)
    # A save-target mutation or action mutation must not be silently blessed.
    if row['path'].endswith('ScriptsView.swift'):
        for old, new in [('showNewEditor = true', 'showNewEditor = false'),
                         ('scriptStore.delete(script)', 'scriptStore.delete(otherScript)')]:
            assert old in source
            try:
                check_frozen(row, source.replace(old, new, 1))
            except AssertionError:
                pass
            else:
                raise AssertionError('negative business mutation accepted: ' + old)

source = (VIEWS / 'DesignSystem.swift').read_text()
bar = declaration(source, 'struct UpstreamPageBar<Actions: View>: View {')
modifier = declaration(source, 'private struct UpstreamPageBarModifier<Actions: View>: ViewModifier {')
for token in ['UpstreamBackButton { dismiss() }', '.frame(minHeight: 56)',
              '.accessibilityIdentifier("pageChrome.back")', '.accessibilityIdentifier("pageChrome.bar")',
              'actions.fixedSize(horizontal: true, vertical: false)', '.accessibilityAddTraits(.isHeader)',
              '.accessibilityLabel("返回")']:
    assert token in bar, token
for token in ['.toolbar(.hidden, for: .navigationBar)', '.navigationBarBackButtonHidden(true)',
              '.safeAreaInset(edge: .top, spacing: 0)', 'UpstreamPageBar(title: title, actions: actions,',
              '.background(colors.background.ignoresSafeArea())', '@Environment(\\.colorScheme)',
              'NavigationChromeColors.resolve(colorScheme: colorScheme)']:
    assert token in modifier, token
resolved = declaration(source, 'private enum NavigationChromeColors {')
for token in ['ThemeStore.shared.colorScheme ?? colorScheme', 'traits.performAsCurrent',
              'UIColor(ConcordTheme.pageBackground).resolvedColor(with: traits)',
              'UIColor(ConcordTheme.onSurface).resolvedColor(with: traits)']:
    assert token in resolved, token
for forbidden in ['ToolbarItem(', 'Timer', 'CADisplayLink', 'DispatchQueue', 'setNavigationBarHidden',
                  'additionalSafeAreaInsets', 'Color.white', '.overlay', 'navigationController.delegate']:
    assert forbidden not in bar + modifier, forbidden
assert 'content\n            .ignoresSafeArea' not in modifier

pages = [('AdvancedConfigView.swift', 'AdvancedConfigView'), ('NetworkSettingsView.swift', 'NetworkSettingsView'),
         ('DnsSettingsView.swift', 'DnsSettingsView'), ('AddedRulesView.swift', 'AddedRulesView'),
         ('ScriptsView.swift', 'ScriptsView'), ('SettingsView.swift', 'ProvidersView'),
         ('IconSetsView.swift', 'IconSetsView'), ('MitmModulesView.swift', 'MitmModulesView'),
         ('MitmCertificateView.swift', 'MitmHostnameEditorView'), ('MitmCertificateView.swift', 'MitmOptionsView')]
for filename, typename in pages:
    page = declaration((VIEWS / filename).read_text(), 'struct ' + typename + ': View {')
    assert '.upstreamPageBar(' in page, typename
for filename in ['FiltersView.swift', 'CustomProxiesView.swift']:
    assert '.toolbar(.hidden, for: .navigationBar)' in (VIEWS / filename).read_text(), filename
hub = (VIEWS / 'AdvancedConfigView.swift').read_text()
assert hub.count('UpstreamNavRow(') == 8 and hub.count('NavigationLink {') == 3
assert '.concordNavBarBackground()' not in hub
assert hub.count('.modifier(FullScreenDragBack())') == 3
assert 'MitmEnableToggle()' in hub

tools = (VIEWS / 'ToolsView.swift').read_text()
for route in ['config', 'advancedNetwork', 'advancedDns', 'advancedRules', 'advancedScripts',
              'advancedProxies', 'advancedProviders', 'advancedFilters', 'iconSets']:
    policy = tools.split('var usesPageOwnedChrome: Bool {', 1)[1].split('default:', 1)[0]
    assert '.' + route in policy, route
assert '.concordNavBarBackground(enabled: !destination.usesPageOwnedChrome)' in tools
print('PASS SOURCE: Advanced hub + all 11 destinations select page-owned chrome; real trailing actions and native fallback retained')
print('PASS SOURCE: all other bytes in 14 files match fixed actual-IPA source SHA-256 after exact reviewed UI reversal; negative action/save mutations rejected')
print('LIMITATION: SOURCE-ONLY. No Swift typecheck, complete App navigation, keyboard, gesture, pixels or device flash acceptance.')
