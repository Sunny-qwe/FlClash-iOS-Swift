#!/usr/bin/env python3
"""External source contracts + Python negative model, NOT Swift/Simulator tests."""
from pathlib import Path
import hashlib, math, re, subprocess, tempfile, unittest, zipfile
import sys
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'tools'))
import ui_evidence_fixture_review as facility
import ui_evidence_v2_review as continuation
TARGET='tools/fixture/UIRepairRenderUITests.swift'
NEW=continuation.normalize_current(TARGET,(ROOT/TARGET).read_bytes()).decode()
OLD=facility.reverse_reviewed_fixture(TARGET,(ROOT/TARGET).read_bytes()).decode()
GENERATOR=(ROOT/'tools/test_ui_repair_render.py').read_text()
def overlay(text):
    start=text.index('    func testProductionProviderOverlayBoundsAndLastAction()')
    return text[start:text.index('    func testProductionProviderMenuActuallyScrollsWhenCapped()',start)]
def valid(r):
    x,y,w,h=r
    return w>0 and h>0 and all(math.isfinite(v) for v in (x,y,w,h,x+w,y+h))
class Gate:
    """Source-locked readiness model; exact equality, no retry/time extension."""
    def __init__(self): self.previous=None
    def sample(self,frames,counts=(1,1,1)):
        if counts != (1,1,1):
            self.previous=None
            if any(c>1 for c in counts): raise AssertionError('Duplicate AX identifiers')
            return False
        if not all(valid(r) for r in frames): self.previous=None;return False
        stable=self.previous==frames
        self.previous=frames
        menu,first,last=frames
        return stable and first[1]>=menu[1] and last[1]+last[3]<=menu[1]+menu[3]-7
def contained(inner,outer):
    x,y,w,h=inner; X,Y,W,H=outer
    return x>=X-1 and y>=Y-1 and x+w<=X+W+1 and y+h<=Y+H+1
GOOD=((190.,59.,169.,141.),(190.,67.,169.,62.),(190.,129.,169.,62.))
class Contracts(unittest.TestCase):
    def test_real_baseline(self):
        self.assertEqual(hashlib.sha256(OLD.encode()).hexdigest(),'67cd9f40075fe52df015020c36d07414c0c20fdf9218081a69b9dbdece62d8b8')
        row=next(r for r in facility.load_review()['files'] if r['path']==TARGET)
        self.assertEqual(hashlib.sha256(OLD.encode()).hexdigest(),row['baseline_sha256'])
    def test_only_fixture_changes(self):
        paths=['b/'+r['path'] for r in facility.load_review()['files'] if r['path']==TARGET]
        self.assertEqual(paths,['b/tools/fixture/UIRepairRenderUITests.swift'])
        reduced=NEW.replace(overlay(NEW),'')
        a=reduced.index('    private var overlayFailureDiagnostics:')
        b=reduced.index('    override func setUp()',a)
        reduced=reduced[:a]+reduced[b:]
        self.assertEqual(reduced,OLD.replace(overlay(OLD),''))
    def test_all_original_assertions_and_nine_tests_retained(self):
        assertions=lambda t:[s.strip() for s in t.splitlines() if 'XCTAssert' in s]
        self.assertEqual(assertions(OLD),assertions(NEW))
        names=lambda t:re.findall(r'    func (test\w+)\(',t)
        self.assertEqual(names(OLD),names(NEW));self.assertEqual(len(names(NEW)),9)
        self.assertIn("m['required_screenshot_count']=41",GENERATOR)
        self.assertIn('if len(pngs)<41:',GENERATOR)
    def test_unique_queries_and_original_action_sequence(self):
        body=overlay(NEW)
        self.assertNotIn('firstMatch',body)
        for query in ('menuQuery','firstQuery','lastQuery'):
            self.assertIn(query+'.count',body);self.assertIn(query+'.element',body)
        for line in ('let firstQuery=app.buttons.matching(identifier:"provider.proxy")',
                     'let lastQuery=app.buttons.matching(identifier:"provider.rule")',
                     'let menuQuery=app.descendants(matching:.any).matching(identifier:"render.menu")'):
            self.assertIn(line,body)
        for line in ('last.tap();waitAction(app,"rule-provider")',
                     'XCTAssertEqual(measurements(app)["count"] as? Int,1)',
                     'assertContained(first.frame,in:menu.frame);assertContained(last.frame,in:menu.frame)'):
            self.assertIn(line,body)
    def test_source_locked_gate_and_five_second_waits(self):
        body=overlay(NEW)
        for text in ('guard counts == [1,1,1] else',
                     'if counts.contains(where: { $0 > 1 }) { XCTFail(',
                     '!frame.isNull && !frame.isInfinite && !frame.isEmpty &&',
                     'frame.size.width>0 && frame.size.height>0 &&',
                     'frame.minX,frame.minY,frame.maxX,frame.maxY].allSatisfy { $0.isFinite }',
                     'guard valid else { previous=nil;return false }',
                     'let stable=previous == current','previous=current',
                     'return stable && firstFrame.minY>=bounds.minY && lastFrame.maxY<=bounds.maxY-7'):
            self.assertIn(text,body)
        self.assertEqual(re.findall(r'timeout:[0-9]+',overlay(OLD)),re.findall(r'timeout:[0-9]+',body))
        self.assertEqual(re.findall(r'timeout:[0-9]+',body),['timeout:5']*3)
    def test_failure_hook_stays_armed_after_ready(self):
        self.assertNotIn("NSStringFromCGRect",NEW)
        self.assertIn("NSCoder.string(for:$0)",NEW)
        body=overlay(NEW)
        self.assertLess(body.index('overlayFailureDiagnostics = {'),body.index('let viewport='))
        self.assertIn('defer { overlayFailureDiagnostics=nil }',body)
        self.assertIn('"uptime=\\(now) elapsed=\\(now-started)"',body)
        record=NEW[NEW.index('    override func record('):NEW.index('    private func captureOverlayFailure(')]
        self.assertLess(record.index('overlayFailureDiagnostics=nil'),record.index('diagnostic?()'))
        self.assertLess(record.index('diagnostic?()'),record.index('super.record(issue)'))
        for text in ('app.debugDescription','app.screenshot()','var evidence=measurements(app)',
                     'guard count == 1 else','Double($0) as Any : String(describing:$0) as Any',
                     '.frame-samples','.frames.json','trace.lifetime = .keepAlways'):
            self.assertIn(text,NEW)
class Negatives(unittest.TestCase):
    def test_two_equal_samples_required(self):
        g=Gate();self.assertFalse(g.sample(GOOD));self.assertTrue(g.sample(GOOD))
    def test_empty_rects_never_pass(self):
        for idx in range(3):
            f=list(GOOD);f[idx]=(0.,0.,0.,0.);g=Gate()
            self.assertFalse(any(g.sample(tuple(f)) for _ in range(8)))
    def test_zero_y_outside_never_passes(self):
        bad=(GOOD[0],(190.,0.,169.,62.),GOOD[2]);g=Gate()
        self.assertFalse(any(g.sample(bad) for _ in range(8)))
    def test_nonfinite_and_negative_sizes_never_pass(self):
        for value in (float('inf'),float('-inf'),float('nan')):
            for idx in range(3):
                for axis in range(4):
                    f=[list(r) for r in GOOD];f[idx][axis]=value;g=Gate()
                    self.assertFalse(any(g.sample(tuple(map(tuple,f))) for _ in range(3)))
        for size in (0.,-1.):
            f=(GOOD[0],(190.,67.,size,62.),GOOD[2]);g=Gate()
            self.assertFalse(any(g.sample(f) for _ in range(4)))
    def test_duplicate_each_id_is_fatal_not_firstmatch(self):
        for idx in range(3):
            counts=[1,1,1];counts[idx]=2
            with self.assertRaisesRegex(AssertionError,'Duplicate'): Gate().sample(GOOD,tuple(counts))
    def test_missing_element_and_bad_sample_reset_stability(self):
        for middle,counts in ((GOOD,(1,0,1)),((GOOD[0],(0.,0.,0.,0.),GOOD[2]),(1,1,1))):
            g=Gate();self.assertFalse(g.sample(GOOD));self.assertFalse(g.sample(middle,counts))
            self.assertFalse(g.sample(GOOD));self.assertTrue(g.sample(GOOD))
    def test_unstable_forever_never_passes(self):
        g=Gate()
        for i in range(20):
            f=(GOOD[0],(190.+i%2,67.,169.,62.),GOOD[2]);self.assertFalse(g.sample(f))
    def test_continuous_bad_bottom_clearance_never_passes(self):
        bad=(GOOD[0],GOOD[1],(190.,132.,169.,62.));g=Gate()
        self.assertFalse(any(g.sample(bad) for _ in range(8)))
    def test_post_wait_regression_still_fails_original_containment(self):
        g=Gate();self.assertFalse(g.sample(GOOD));self.assertTrue(g.sample(GOOD))
        self.assertFalse(contained((190.,0.,169.,62.),GOOD[0]))
if __name__=='__main__': unittest.main(verbosity=2)
