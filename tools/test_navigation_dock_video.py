#!/usr/bin/env python3
"""Default: compile/run the actual production Foundation dock/slide helpers.
--source-only is text/hash assertions, NOT Swift compile, rendering or device QA.
"""
from pathlib import Path
import argparse, hashlib, shutil, subprocess, tempfile
ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / 'ConcordiOS/ContentView.swift').read_text()
THEME = (ROOT / 'ConcordiOS/Views/DesignSystem.swift').read_text()

def between(start, end=None):
    assert SOURCE.count(start) == 1, start
    result = SOURCE.split(start, 1)[1]
    return start + (result.split(end, 1)[0] if end else result)

logic = SOURCE.split('// BEGIN REFERENCE_DOCK_LOGIC',1)[1].split('// END REFERENCE_DOCK_LOGIC',1)[0]
for start, end, expected in [
    ('final class ContentLifecycleActions {','struct ContentView: View {','3d67ff45f504c7b1c8f35d54ce4628e61c8c07190ced291fcfa03d64419a112c'),
    ('    @ViewBuilder\n    private func pageView(for tab: AppTab)','    /// All four pages','9d9f906afbec959113afd2761f93853729693ebfcdaacbb4c823ffdc2fe8a687'),
    ('/// v0.2.113 (Connections freeze):',None,'9f341863a866af966a40b826842acc1467dafbec24b3d81227ea0e6e68fa3814'),
]:
    assert hashlib.sha256(between(start,end).encode()).hexdigest() == expected, 'Unrelated lifecycle/route/overlay changed: '+start
slide = between('    private func selectTab(_ tab: AppTab)', '    /// A tap on a bar item:')
for token in ['ReferenceTabSlide.plan(', 'pageOrder = plan.order', 'pagePosition = CGFloat(plan.start)',
              'self.pagePosition = CGFloat(plan.target)', 'token == self.fadeToken',
              'selectedTab = tab', '.easeOut(duration: 0.3)', '.easeInOut(duration: 0.15)']:
    assert token in slide, token
assert 'selectedTab = adjacent' not in SOURCE and 'pillJelly' not in SOURCE
assert 'withTransaction(transaction) { selectedTab = adjacent }' not in SOURCE
assert 'pageOrder.firstIndex(of: tab.rawValue)' in SOURCE
assert '.onChange(of: themeStore.tabAnimation)' in SOURCE
pages = between('    private var slidingTabView: some View {', '    /// Commit only the requested tab.')
assert pages.count('ForEach(AppTab.allCases, id: \\.self)') == 1, 'Animation modes must share one page tree'
assert pages.count('pageView(for: tab)') == 1
assert 'if tabAnimationFade {' not in pages
assert '.opacity(tabAnimationFade ?' in pages and '.offset(x: tabAnimationFade ?' in pages
assert '.accessibilityHidden(selectedTab != tab)' in pages and '.allowsHitTesting(selectedTab == tab)' in pages
assert 'fadeToken += 1' in between('    private func tapTab(', '    /// Docked system-style bar')
dock = between('private struct ReferenceNavigationDock: View {', '/// v0.2.113 (Connections freeze):')
for token in ['@ScaledMetric', 'Button { onSelect(tab) }', 'DragGesture(minimumDistance: 8',
              'value.predictedEndLocation.x', 'if commit { onSelect(target) }', '.spring(duration: 0.4, bounce: 0.15)',
              '.accessibilityAddTraits(', '.minimumScaleFactor(0.9)', 'UIFont.systemFont',
              '.background(surface, in: Capsule())']:
    assert token in dock, token
assert '.scaleEffect(selection == tab ? 1.16' not in dock
assert '.frame(width: geometry.size.width, height: barHeight, alignment: .topLeading)' in dock, 'Offset children require a top-left anchored full-width container, not a default-centered intrinsic-width stack'
assert '.frame(width: geometry.size.width, height: barHeight)\n            .contentShape(Capsule())' not in dock, 'Regression: default centering shifts buttons beyond the bar'
for token in ['@GestureState private var dragGestureActive = false', '.updating($dragGestureActive)',
              '.onChange(of: dragGestureActive)', 'dragState.update(', 'dragState.canCommit(']:
    assert token in dock, token
cancel = dock.split('.onChange(of: dragGestureActive)', 1)[1].split('.onChange(of: selection)', 1)[0]
assert 'lensPosition = Double(selection.rawValue)' in cancel and 'dragging = false' in cancel
assert 'onSelect(' not in cancel, 'System cancellation must never commit'
assert 'value.location.y >= -24' not in dock and 'barHeight + 24' not in dock
assert '237.0 / 255, green: 235.0 / 255, blue: 238.0 / 255' in THEME
print('PASS source: neutral lens, single page identity tree, native buttons/horizontal drag, system cancel reset, direct selection/token cancellation; original lifecycle/routes/overlays SHA unchanged')
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--source-only',action='store_true')
args=parser.parse_args()
if args.source_only:
    print('LIMITATION: SOURCE-ONLY, no Swift compile, SwiftUI execution, gesture or pixel QA')
    raise SystemExit(0)
compiler=shutil.which('swiftc')
if not compiler: raise SystemExit('swiftc required; --source-only is explicitly non-compiling')
tests=r'''
func near(_ a: Double, _ b: Double) -> Bool { abs(a-b) < 0.00001 }
let short = [30.0,20.0,20.0,20.0]
precondition(ReferenceDockGeometry.height == 62 && ReferenceDockGeometry.maximumWidth == 360)
precondition(ReferenceDockGeometry.bottomPadding(safeArea: 34) == 0)
precondition(ReferenceDockGeometry.bottomPadding(safeArea: 0) == 21)
precondition(ReferenceDockGeometry.bottomPadding(safeArea: -1) == 21)
for width in [278.0,300,306,310,317,318,320,340,350,360] {
    for titles in [short,[100.0,75,90,50],[54.0,50,40,38]] {
        let slots = ReferenceDockGeometry.layout(width:width,labelWidths:titles)
        precondition(slots.count == 4)
        precondition(near(slots[0].center-slots[0].lensWidth/2,4))
        precondition(near(slots[3].center+slots[3].lensWidth/2,width-4))
        for i in 0..<4 {
            precondition(slots[i].hitWidth > 0 && slots[i].lensWidth >= slots[i].hitWidth)
            precondition(near(ReferenceDockGeometry.position(x:slots[i].center,slots:slots),Double(i)))
            let lens=ReferenceDockGeometry.lens(at:Double(i),slots:slots)
            precondition(near(lens.center,slots[i].center) && near(lens.width,slots[i].lensWidth))
        }
        precondition(ReferenceDockGeometry.position(x:-100,slots:slots)==0)
        precondition(ReferenceDockGeometry.position(x:width+100,slots:slots)==3)
    }
}
let target = ReferenceDockGeometry.layout(width:340,labelWidths:short)
precondition(near(target[1].lensWidth,94))
// Pinned upstream counterexample: apply the 94pt floor only in even layout.
let narrow = ReferenceDockGeometry.layout(width:310,labelWidths:short)
precondition(near(narrow[0].lensWidth,94) && near(narrow[0].center,51))
precondition(near(narrow[0].hitWidth,208.0/3) && near(narrow[3].center,259))
var horizontal = ReferenceDockDrag()
precondition(!horizontal.update(dx:3,dy:1,y:20,height:62))
precondition(!horizontal.canCommit(y:20,height:62))
precondition(horizontal.update(dx:12,dy:2,y:20,height:62))
precondition(horizontal.canCommit(y:0,height:62) && horizontal.canCommit(y:62,height:62))
precondition(!horizontal.canCommit(y:-0.1,height:62) && !horizontal.canCommit(y:62.1,height:62))
precondition(!horizontal.update(dx:25,dy:-24,y:-4,height:62))
precondition(!horizontal.update(dx:40,dy:0,y:20,height:62)) // returning inside stays cancelled
precondition(!horizontal.canCommit(y:20,height:62))
var vertical = ReferenceDockDrag()
precondition(!vertical.update(dx:0,dy:-36,y:-16,height:62)) // review counterexample
precondition(!vertical.canCommit(y:-16,height:62))
precondition(!vertical.update(dx:50,dy:0,y:20,height:62))
var verticalInside = ReferenceDockDrag()
precondition(!verticalInside.update(dx:1,dy:12,y:32,height:62))
precondition(!verticalInside.canCommit(y:32,height:62))
var diagonal = ReferenceDockDrag()
precondition(!diagonal.update(dx:9,dy:9,y:29,height:62))
var lowerExit = ReferenceDockDrag()
precondition(lowerExit.update(dx:20,dy:1,y:31,height:62))
precondition(!lowerExit.update(dx:30,dy:40,y:70,height:62))
precondition(!lowerExit.canCommit(y:30,height:62))
lowerExit = ReferenceDockDrag() // same reset used by system cancellation
precondition(!lowerExit.canCommit(y:30,height:62))
precondition(lowerExit.update(dx:-20,dy:1,y:30,height:62))
precondition(lowerExit.canCommit(y:30,height:62))
precondition(ReferenceDockGeometry.layout(width:0,labelWidths:[]).isEmpty)
precondition(ReferenceDockGeometry.layout(width:100,labelWidths:[20]).count==1)
for source in 0..<4 { for destination in 0..<4 {
    let p=ReferenceTabSlide.plan(from:source,to:destination,count:4)
    precondition(Set(p.order) == Set(0..<4))
    precondition(p.order[p.start] == source && p.order[p.target] == destination)
    precondition(p.target == destination)
    precondition(abs(p.target-p.start) <= 1)
    if abs(source-destination)>1 { precondition(p.start != source) }
} }
print("PASS production Swift: dock geometry including pinned 310pt counterexample, horizontal-only drag and permanent vertical cancellation, measured 62/4/21/94/360 metrics, locale widths and all 16 direct slide plans")
'''
with tempfile.TemporaryDirectory(prefix='reference-dock-') as temp:
    src=Path(temp)/'main.swift';binary=Path(temp)/'tests'
    src.write_text('import Foundation\n'+logic+'\n'+tests)
    subprocess.run([compiler,str(src),'-o',str(binary)],check=True)
    subprocess.run([str(binary)],check=True)
print('LIMITATION: production pure helpers only; no SwiftUI/device frames or actual gesture playback')
