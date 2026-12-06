#!/usr/bin/env python3
"""SOURCE ONLY: ownership/sanitizer contract; not Swift or visual verification."""
from pathlib import Path
import argparse
p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--source-only', required=True, action='store_true')
p.parse_args()
v = Path(__file__).resolve().parents[1] / 'ConcordiOS/Views'
s = (v / 'DesignSystem.swift').read_text()
def block(start, end):
    return s.split(start, 1)[1].split(end, 1)[0]
background = block('func concordNavBarBackground() -> some View {', '/// Explicit opt-in')
assert '.visible' not in background
native = block('private struct UpstreamNavBarModifier:', '/// One upstream-style card section')
assert '.toolbar(.visible, for: .navigationBar)' in native
resolver = block('private struct NavigationChromeResolver:', '/// Applies NavBarAppearance.')
for t in ['participants.append(participant)', 'sanitize(participant.navigationItem, fallback: bar)',
          'participant.navigationController === nav', 'notifyWhenInteractionChanges',
          'appearance.backgroundImage = nil', 'controller.colorScheme = colorScheme',
          'NavigationChromeColors.resolve(colorScheme: colorScheme, traits: owner.traitCollection)',
          'transitionDisplayLink?.invalidate()', 'appearance.shadowColor = .clear']:
    assert t in resolver, t
for t in ['nav.delegate =', 'gestureRecognizer.delegate =', 'setNavigationBarHidden', 'Timer.scheduledTimer']:
    assert t not in resolver, t
profiles = (v / 'ProfilesView.swift').read_text()
routes = profiles.split('.navigationDestination(for: ProfileNavDestination.self)', 1)[1].split('.sheet(item: $unifiedImportDraft)', 1)[0]
assert '.concordNavBarBackground()' not in routes
assert routes.count('.concordNativeNavigationChrome()') == 3
for name in ['CustomProfileDnsView', 'CustomProfileMoreView', 'EditProfileView',
             'ExtendConfigView', 'HostsView', 'UserAgentsView', 'NodeSourcesView']:
    assert '.concordNativeNavigationChrome()' in (v / (name + '.swift')).read_text(), name
for name in ['CustomProxiesView', 'VisualConfigView']:
    assert 'CustomProfileView(profileID: createdProfileID, isNew: true).concordNavBarBackground()' not in (v / (name + '.swift')).read_text()
drag = block('struct FullScreenDragBack:', '// MARK: - Top-bar geometry')
assert '@GestureState private var gestureIsActive' in drag
assert 'value.velocity.width * 0.35' in drag and '0.4665 * width' in drag
assert 'dismiss()' not in drag.split('.onChange(of: gestureIsActive)', 1)[1]
print('PASS source-only: explicit ownership, paired scoped sanitizer, resolved scheme and cancellation reset')
print('NOT TESTED: Swift typecheck, lifecycle ordering, native pop/cancel, dirty guards at runtime or pixels')
