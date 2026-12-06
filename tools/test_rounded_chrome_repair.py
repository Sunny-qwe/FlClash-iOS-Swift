#!/usr/bin/env python3
"""SOURCE ONLY: menu natural height and rounded navigation label contracts.

Exact bc37b30 reconstruction preserves all pre-existing business hash checks.
This does not execute UIKit, render pixels or accept device navigation.
"""
from pathlib import Path
import argparse, hashlib
from rounded_chrome_business_guard import load_manifest, reverse_rounded_chrome
from test_navigation_dock_render import declaration

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--source-only',action='store_true',required=True)
p.parse_args()
R=Path(__file__).resolve().parents[1]
m=load_manifest()
paths={r['path'] for r in m['files']} | set(m['unchanged_swift_sha256'])
actual={str(p.relative_to(R)) for d in ['ConcordiOS','PacketTunnel'] for p in (R/d).rglob('*.swift')}
assert paths==actual,'Production source set changed'
for path in sorted(paths):
    source=(R/path).read_text()
    baseline=reverse_rounded_chrome(path,source)
    assert baseline
    for changed in [source+'\n// unreviewed source drift\n',source.replace('import SwiftUI','import MissingFramework',1)]:
        if changed==source:continue
        try:reverse_rounded_chrome(path,changed)
        except AssertionError:pass
        else:raise AssertionError('Unauthorized production mutation accepted: '+path)
# Isolate the ORIGINAL rounded stage after the real runtime inverse, so its
# legacy fragments are still exercised rather than accidentally testing a no-op.
from runtime_chrome_business_guard import reverse_runtime_chrome
from unittest.mock import patch
for row in m['files']:
    source=reverse_runtime_chrome(row['path'],(R/row['path']).read_text())
    with patch('runtime_chrome_business_guard.reverse_runtime_chrome',side_effect=lambda path,text:text):
        assert reverse_rounded_chrome(row['path'],source)
        for edit in row['reverse_edits']:
            assert source.count(edit['after'])==1,'Missing original rounded fragment'
            for changed in [source.replace(edit['after'],edit['after']+'\n// altered reviewed fragment\n',1),source+edit['after']]:
                try:reverse_rounded_chrome(row['path'],changed)
                except AssertionError:pass
                else:raise AssertionError('Altered or duplicated UI fragment accepted: '+row['path'])

ds=(R/'ConcordiOS/Views/DesignSystem.swift').read_text()
back=declaration(ds,'struct UpstreamBackButton: View {')
for token in ['action?() ?? dismiss()','.frame(width: 44, height: 44)',
              '.background(ConcordTheme.cardBackground, in: Circle())','.contentShape(Circle())',
              '.buttonStyle(UpstreamSwellTintButtonStyle())']:
    assert token in back,token
assert back.index('.frame(width: 44, height: 44)')<back.index('.background(ConcordTheme.cardBackground')<back.index('.buttonStyle(')
for signature in ['struct UpstreamPageBar<Actions: View>: View {','private struct UpstreamNavBarModifier: ViewModifier {']:
    assert 'UpstreamBackButton' in declaration(ds,signature)

dns=(R/'ConcordiOS/Views/CustomProfileDnsView.swift').read_text()
page=declaration(dns,'struct CustomProfileOverrideListView: View {')
pencil=page.split('Image(systemName: "square.and.pencil")',1)[1].split('.sheet(isPresented:',1)[0]
assert '.background(presentation == .dns ? ConcordTheme.cardBackground : Color.clear, in: Circle())' in pencil
assert page.count('showQuickEdit = true')==1
assert 'CustomOverrideQuickEditSheet(title: title, keys: $keys, fields: fields)' in page

proxies=(R/'ConcordiOS/Views/CustomProxiesView.swift').read_text()
for title in ['代理类型','加密方式']:
    assert '.upstreamNavBar(title: "'+title+'")' in proxies,title+' must use the shared rounded back'

profiles=(R/'ConcordiOS/Views/ProfilesView.swift').read_text()
menu=declaration(profiles,'struct ReferenceScreenshotMenu: View {')
measuring=menu.split('.background(alignment: .top)',1)[1].split('.background(ConcordTheme.cardBackground, in: RoundedRectangle',1)[0]
for token in ['menuContent','.frame(width: width)','.fixedSize(horizontal: false, vertical: true)',
              '.onAppear { updateContentHeight(geometry.size.height) }',
              '.onChange(of: geometry.size.height) { _, height in','updateContentHeight(height)',
              '.opacity(0)','.allowsHitTesting(false)','.accessibilityHidden(true)']:
    assert token in measuring,token
assert 'maxHeight' not in measuring and 'contentHeight' not in measuring,'Measurement must not depend on viewport height'
assert '.onPreferenceChange(' not in menu and '.hidden()' not in measuring
update=declaration(menu,'private func updateContentHeight(_ measuredHeight: CGFloat) {')
assert 'guard measuredHeight.isFinite, measuredHeight > 0' in update and 'ceil(measuredHeight)' in update
assert 'guard contentHeight != height' in update and update.count('onContentHeightChange(height)')==1
assert 'ScrollView(.vertical)' in menu and '.multilineTextAlignment(.leading)' in menu
assert '.lineLimit(1)' not in menu
assert 'static let rootWidth: CGFloat = 169' in profiles
assert 'static func minimumHeight' in profiles
print('PASS SOURCE: exact delivered bc37b30 reconstructed for',len(paths),'Swift files; unauthorized mutations rejected')
print('PASS SOURCE: shared 44pt label circles, DNS-only edit circle and viewport-independent menu measurement')
print('LIMITATION: no Swift SDK, pixels, native toolbar rendering, real menu interaction or black-line acceptance')
