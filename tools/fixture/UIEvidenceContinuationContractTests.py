#!/usr/bin/env python3
"""Facility continuation source contracts; no SDK or visual PASS."""
from pathlib import Path
import hashlib,re,sys,tempfile,unittest
from unittest.mock import patch
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'tools'))
import ui_evidence_v2_review as v2
class Contracts(unittest.TestCase):
 def test_exact_scope_and_real_parent_inverse(self):
  m=v2.assert_current_tree()
  self.assertEqual({r['path'] for r in m['files']},{
   'tools/test_ui_repair_render.py','tools/fixture/UIRepairRenderUITests.swift',
   'tools/fixture/FullAppNavigationUITests.swift',
   'tools/fixture/NavigationChromeRenderHarness.swift',
   'tools/ui_evidence_fixture_review.py','tools/test_ui_evidence_facilities.py',
   'tools/fixture/OverlayAXStabilityContractTests.py',
   'tools/fixture/NavigationShadowDiagnosticsContractTests.py','.github/workflows/ios.yml'})
  for row in m['files']:
   raw=(ROOT/row['path']).read_bytes()
   with self.assertRaises(AssertionError):v2.normalize_current(row['path'],raw+b'X')
 def test_ci_metadata_ignored_without_ignoring_source_additions(self):
  with tempfile.TemporaryDirectory(prefix='ui-continuation-tree-') as d:
   root=Path(d)
   paths=['.git/objects/cache','.git/config','build/full-app-navigation/production-provenance.json',
          'tools/__pycache__/review.pyc','.github/workflows/ios.yml','ConcordiOS/Example.swift',
          'tools/unauthorized.py']
   for name in paths:
    p=root/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_text('fixture')
   with patch.object(v2,'ROOT',root):
    self.assertEqual(v2.source_paths(),{'.github/workflows/ios.yml','ConcordiOS/Example.swift','tools/unauthorized.py'})
 def test_geometry_measures_card_and_preserves_ax(self):
  g=(ROOT/'tools/test_ui_repair_render.py').read_text()
  t=(ROOT/'tools/fixture/UIRepairRenderUITests.swift').read_text()
  b=t[t.index('func testProductionProviderOverlayBoundsAndLastAction'):t.index('func testProductionProviderMenuActuallyScrollsWhenCapped')]
  for s in ['def instrument_component_geometry(production, hashes):','stripped_source_equals_production',
            'COMPONENT_HARNESS_ONLY_READ_ONLY_GEOMETRY_NOT_PRODUCTION_APP',"if len(pngs)<41:"]:
   self.assertIn(s,g)
  for s in ['assertContained(menuFrame,in:viewport)','assertContained(menuFrame,in:menuAX.frame)',
            'assertContained(first.frame,in:menuFrame)','assertContained(last.frame,in:menuFrame)',
            'last.tap();waitAction(app,"rule-provider")']:
   self.assertIn(s,b)
  self.assertEqual(re.findall(r'timeout:\d+',b),['timeout:5']*3)
  self.assertNotIn('firstMatch',b);self.assertNotIn('.union(',b)
 def test_real_script_cancel_and_draft_checks(self):
  t=(ROOT/'tools/fixture/FullAppNavigationUITests.swift').read_text()
  b=t[t.index('private func scriptDirtyConfirmation'):t.index('private func scriptEditorCancel')]
  for s in ['staticTexts["是否保存更改？"].exists','buttons["保存"].isHittable',
            'buttons["不保存"].isHittable','PopoverDismissRegion','regions.count == 1',
            'regions[0].tap()']:
   self.assertIn(s,b)
  self.assertNotIn('coordinate(',b);self.assertNotIn('typeKey(',b)
  self.assertIn('same_unsaved_title',t)
 def test_legacy_order_only_without_capacity_change(self):
  p='tools/fixture/NavigationChromeRenderHarness.swift'
  current=(ROOT/p).read_text();old=v2.normalize_current(p,current.encode()).decode()
  for name in ('output','diagnostic'):
   self.assertIn('withJSONObject: '+name+', options: [.sortedKeys]',old)
   self.assertIn('withJSONObject: '+name+', options: []',current)
  for s in ['private let queueCapacity = 8','private let byteCapacity = 32 * 1024 * 1024',
            'guard pendingFrames < queueCapacity else','shadow[3] < 0.01']:
   self.assertEqual(current.count(s),old.count(s))
  self.assertIn('withJSONObject: summary, options: [.sortedKeys, .prettyPrinted]',current)
if __name__=='__main__':unittest.main(verbosity=2)
