#!/usr/bin/env python3
"""SOURCE-ONLY navigation chrome regression; no Swift/UIKit execution.

Run: python3 tools/test_navigation_chrome.py --source-only
These structural assertions guard layout safety and API availability, not
pixel accuracy, UIKit lifecycle timing, Swift compilation or device gestures.
"""
from pathlib import Path
import argparse
import re

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--source-only', action='store_true', required=True)
parser.parse_args()
root = Path(__file__).resolve().parents[1]
views = root / 'ConcordiOS/Views'
source = (views / 'DesignSystem.swift').read_text()
advanced = (views / 'AdvancedConfigView.swift').read_text()
chrome = source.split('private struct NavigationChromeModifier:', 1)[1].split('/// Applies NavBarAppearance.', 1)[0]
nav = source.split('private struct UpstreamNavBarModifier:', 1)[1].split('/// One upstream-style card section', 1)[0]
appearance = source.split('enum NavBarAppearance {', 1)[1].split('private struct NavigationChromeModifier:', 1)[0]
back = source.split('struct UpstreamBackButton:', 1)[1].split('// MARK: - MotionDuration', 1)[0]
for token in ['.toolbarBackground(Color(uiColor: colors.background), for: .navigationBar)',
              '.toolbarBackground(.visible, for: .navigationBar)',
              '.frame(width: 0, height: 0)', '.allowsHitTesting(false)',
              '.accessibilityHidden(true)', 'view.isUserInteractionEnabled = false',
              'nav.topViewController === owner', 'DispatchQueue.main.async',
              'override func viewWillAppear', 'override func viewDidAppear',
              'static func dismantleUIViewController', 'controller.deactivate()',
              'isActive = false', 'stopObservingTransition()',
              'override func didMove(toParent', 'override func viewIsAppearing',
              'override func viewWillLayoutSubviews', 'override func viewDidLayoutSubviews',
              'override func viewWillDisappear', 'override func viewDidDisappear',
              'transition?.viewController(forKey: .from) === owner',
              'transition?.viewController(forKey: .to) === owner',
              'guard nav.topViewController === owner || isTransitionParticipant else { return }',
              'CADisplayLink(target: self', 'transitionDisplayLink?.invalidate()',
              'if !accepted { stopObservingTransition() }',
              'coordinator.animate(alongsideTransition:',
              'self.observedTransitionID == identifier',
              'guard isActive else { return }', '(existing ?? fallback)?.copy() as? UINavigationBarAppearance',
              'existing.backgroundEffect == nil', 'existing.shadowImage?.size == CGSize.zero',
              '.isEqual(pageColor.resolvedColor(with: traits)) == true']:
    assert token in chrome, token
update = chrome.split('func updateUIViewController(', 1)[1].split('static func dismantleUIViewController', 1)[0]
assert update.index('controller.applyAppearance()') < update.index('DispatchQueue.main.async'), 'No first-frame async-only appearance'
assert 'nav.delegate =' not in chrome and 'navigationController.delegate =' not in chrome
assert 'Timer.scheduledTimer' not in chrome, 'No permanent polling timer'
assert 'guard Thread.isMainThread else {' in appearance
assert 'DispatchQueue.main.async { applyOpaquePageBackground() }' in appearance
for variant in ['standardAppearance', 'scrollEdgeAppearance', 'compactAppearance', 'compactScrollEdgeAppearance']:
    assert f'item.{variant} = appearance' in chrome, variant
    assert f'proxy.{variant} = appearance' in appearance, variant
    assert f'nav.navigationBar.{variant} = appearance' in appearance, variant
for token in ['configureWithOpaqueBackground()', 'appearance.backgroundEffect = nil',
              'appearance.shadowColor = .clear', 'appearance.shadowImage = UIImage()']:
    assert token in appearance, token
assert 'navigationItem' not in appearance
assert '.concordNavBarBackground()' in nav
assert '.toolbar(.visible, for: .navigationBar)' in nav, 'Native owner must recover after hidden parent'
for token in ['notifyWhenInteractionChanges', 'for participant in participants',
              'sanitize(participant.navigationItem, fallback: bar)', 'existing.backgroundImage == nil',
              'appearance.backgroundImage = nil', 'NavigationChromeColors.resolve(colorScheme: colorScheme']:
    assert token in chrome, token
colors = source.split('private enum NavigationChromeColors {', 1)[1].split('private struct UpstreamPageBarModifier', 1)[0]
assert 'traits.performAsCurrent' in colors and 'UIColor(ConcordTheme.pageBackground)' in colors
assert colors.index('traits.performAsCurrent') < colors.index('UIColor(ConcordTheme.pageBackground)')
assert '.font(.body.weight(.regular))' in nav
assert 'HStack(spacing: 12)' in nav
assert '#if compiler(>=6.2)' in nav
assert 'if #available(iOS 26.0, *)' in nav
assert '.sharedBackgroundVisibility(.hidden)' in nav
assert nav.count('ToolbarItem(placement: .topBarLeading)') == 3
assert '.font(.system(size: 17, weight: .regular))' in back
assert '.frame(width: 44, height: 44)' in back
assert 'action?() ?? dismiss()' in back
for forbidden in ['.toolbar(.hidden', '.ignoresSafeArea', 'setNavigationBarHidden',
                  'isTranslucent =', 'additionalSafeAreaInsets', 'configureWithTransparentBackground']:
    assert forbidden not in chrome + nav + appearance, forbidden
assert '.padding(.top, 12)' in advanced
assert '.padding(.top, 40)' not in advanced
assert '.ignoresSafeArea' not in advanced
assert advanced.count('UpstreamNavRow(') == 8
assert advanced.count('NavigationLink {') == 3
assert 'MitmEnableToggle()' in advanced
counts = {'upstreamNavBar': [], 'concordNavBarBackground': []}
for path in sorted(views.glob('*.swift')):
    if path.name == 'DesignSystem.swift':
        continue
    for number, line in enumerate(path.read_text().splitlines(), 1):
        if line.lstrip().startswith('//'):
            continue
        for name in counts:
            if re.search(r'\.' + name + r'\(', line):
                counts[name].append((path.name, number))
# Coverage is diagnostic, not a minimum count: document editors deliberately
# migrate away from native bars. Guard the real ordinary-page entry points
# rather than forcing redundant native modifiers to satisfy a stale total.
for filename in ['AdvancedConfigView.swift', 'DnsSettingsView.swift', 'AddedRulesView.swift',
                 'ScriptsView.swift']:
    assert '.upstreamPageBar(' in (views / filename).read_text(), filename
assert any(path == 'SettingsView.swift' for path, _ in counts['upstreamNavBar'])
# The complete Advanced subtree now owns its chrome, not just Proxies.
# Native fallback contracts above remain for all pages not migrated here.
# Proxies keeps its real button anchor and menu overlay in the same tree.
proxies = (views / 'CustomProxiesView.swift').read_text()
proxy_bar = proxies.split('    private var proxyPageBar:', 1)[1].split('    private func proxyMenuItems(', 1)[0]
for token in ['.navigationBarBackButtonHidden(true)',
              '.toolbar(.hidden, for: .navigationBar)',
              '.safeAreaInset(edge: .top, spacing: 0) { proxyPageBar }',
              '.overlayPreferenceValue(ProxyAddMenuAnchorKey.self)',
              'ReferenceAnchoredMenuOverlay(anchor: geometry[anchor]']:
    assert token in proxies, token
for token in ['UpstreamBackButton { dismiss() }', '.frame(height: 56)',
              '.anchorPreference(key: ProxyAddMenuAnchorKey.self, value: .bounds)',
              '.accessibilityIdentifier("proxies.add")']:
    assert token in proxy_bar, token
assert 'Menu {' not in proxy_bar
for filename in ['ToolsView.swift', 'SettingsView.swift']:
    assert any(path == filename for path, _ in counts['concordNavBarBackground']), filename
for name, sites in counts.items():
    print(f'PASS: {name}: {len(sites)} actual source callsites in {len(set(p for p, _ in sites))} files')
print('PASS: item/bar appearance precedence, four states, no separator, safe-area preservation, regular title/back, guarded iOS26 API and Advanced actions')
print('LIMITATION: SOURCE-ONLY; no Swift compilation, UIKit lifecycle/gestures, iOS17/iOS26 rendering, or device screenshot verification')
