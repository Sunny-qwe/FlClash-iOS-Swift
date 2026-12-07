#!/usr/bin/env python3
"""Independent appended facility contracts; keep old 44+13 unchanged.
Source/model evidence ONLY, never SDK/hittability or navigation PASS.
Uses the actual current repository fixture; no workspace dependencies.
"""
from pathlib import Path
import sys, unittest
ROOT=Path(__file__).resolve().parents[2]
S=ROOT/'tools/fixture/FullAppNavigationUITests.swift'
BODY=S.read_text().split('checkpoint("global-dns-add", heading: "添加覆写项")',1)[1].split('case "附加规则":',1)[0]
def resolve(rows):
    candidates=[x for x in rows if x['kind']=='Button' and x['identifier']=='dns.addSheet' and x['label']=='关闭' and x['exists'] and x['hittable']]
    if len(candidates)!=1: raise ValueError('strict unique visible DNS close required')
    return candidates[0]
def row(**kw):
    d=dict(kind='Button',identifier='dns.addSheet',label='关闭',exists=True,hittable=True);d.update(kw);return d
class DNSCloseFacilityV1Contracts(unittest.TestCase):
    def test_source_scope_and_semantics(self):
        self.assertIn('identifier == %@ AND label == %@", "dns.addSheet", "关闭"',BODY)
    def test_source_strict_unique_before_index(self):
        self.assertLess(BODY.index('guard closeButtons.count == 1'),BODY.index('closeButtons[0].tap()'))
        self.assertIn('XCTAssertEqual(closeButtons.count, 1',BODY)
    def test_source_keeps_hittability(self):
        self.assertIn('$0.exists && $0.isHittable',BODY)
    def test_source_no_guess_wait_fallback(self):
        for bad in ['firstMatch','first(', 'coordinate(', 'sleep(', 'wait(', 'tap("关闭")','tap("dns.closeAddSheet")']:
            self.assertNotIn(bad,BODY)
    def test_actual_inherited_identifier(self): self.assertEqual(resolve([row()])['label'],'关闭')
    def test_no_button_fails(self):
        with self.assertRaises(ValueError):resolve([])
    def test_two_real_close_buttons_fail(self):
        with self.assertRaises(ValueError):resolve([row(),row()])
    def test_offscreen_or_absent_rejected(self):
        for r in [row(hittable=False),row(exists=False)]:
            with self.assertRaises(ValueError):resolve([r])
    def test_same_id_nonbutton_rejected(self):
        with self.assertRaises(ValueError):resolve([row(kind='StaticText')])
    def test_generic_other_modal_close_rejected(self):
        with self.assertRaises(ValueError):resolve([row(identifier='other.sheet')])
    def test_same_sheet_add_row_not_close(self):
        with self.assertRaises(ValueError):resolve([row(label='监听')])
if __name__=='__main__': unittest.main()
