#!/usr/bin/env python3
"""Source-only additive readback contracts; no UIKit runtime claims."""
from pathlib import Path
import hashlib,sys,unittest
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'tools'))
import ui_evidence_fixture_review as facility
import ui_evidence_v2_review as continuation
PATH='tools/fixture/NavigationChromeRenderHarness.swift'
NEW=continuation.normalize_current(PATH,(ROOT/PATH).read_bytes()).decode()
OLD=facility.reverse_reviewed_fixture(PATH,(ROOT/PATH).read_bytes()).decode()
START='// Additive readback only: never used by appearanceIsWrong or pixel eligibility.\n'
END='private func chromeAppearance('
FIELD='            "shadowDiagnostics": chromeShadowDiagnostics(appearance.shadowColor, image: appearance.shadowImage, traits: traits),\n'
def reduce(text):
    assert text.count(START)==text.count(FIELD)==1
    a=text.index(START);b=text.index(END,a)
    return (text[:a]+text[b:]).replace(FIELD,'',1)
class Contracts(unittest.TestCase):
    def test_only_additive_fields_all_original_bytes_unchanged(self):
        self.assertEqual(reduce(NEW),OLD)
        self.assertEqual(hashlib.sha256(OLD.encode()).hexdigest(),'62c2b2d02442d552b1e63c9000715ffa77839266d22cf2f5dee6ba1747c9917c')
    def test_nil_is_distinct_from_failed_conversion(self):
        self.assertIn('"shadowColorIsNil": color == nil',NEW)
        self.assertIn('"getRedSucceeded": NSNull()',NEW)
        self.assertIn('guard let color else { return result }',NEW)
        self.assertIn('result["getRedSucceeded"] = resolved.getRed(',NEW)
        self.assertLess(NEW.index('guard let color else { return result }',NEW.index(START)),NEW.index('result["getRedSucceeded"]'))
    def test_raw_cgcolor_and_image_not_synthesized(self):
        for token in ['"alpha": chromeDiagnosticNumber(cg.alpha)','"components": cg.components.map',
                      '"colorSpaceName": cg.colorSpace.flatMap','"colorSpaceModel": cg.colorSpace.map',
                      '"rawShadowImageExists": image != nil','"rawShadowImageSize": image.map']:
            self.assertIn(token,NEW)
        helper=NEW[NEW.index(START):NEW.index(END,NEW.index(START))]
        self.assertNotIn('sRGB',helper);self.assertNotIn('UIColor.clear',helper)
    def test_nonfinite_is_unknown_not_zero(self):
        self.assertIn('return number.isFinite ? number as Any : NSNull()',NEW)
        self.assertIn('guard let appearance else { return ["isNil": true] }',NEW)
    def test_six_threshold_and_semantic_mutations_rejected(self):
        changes=[('guard let color else { return nil }','guard let color else { return [0,0,0,0] }'),
                 ('shadow[3] < 0.01','shadow[3] < 0.1'),
                 ('frame > 3 &&','frame > 4 &&'),
                 ('pixelFailures += 1','pixelFailures += 0'),
                 ('private let queueCapacity = 8','private let queueCapacity = 9'),
                 ('afterScreenUpdates: false','afterScreenUpdates: true')]
        for before,after in changes:
            self.assertIn(before,NEW,'Mutation fixture token missing: '+before)
            changed=NEW.replace(before,after,1)
            self.assertNotEqual(reduce(changed),OLD)
            with self.assertRaises(AssertionError):facility.reverse_reviewed_fixture(PATH,changed.encode())
if __name__=='__main__':unittest.main(verbosity=2)
