#!/usr/bin/env python3
"""Source/runner contracts ONLY. These do not compile Swift or pass rendering."""
from pathlib import Path
import copy
import importlib.util
import json
import tempfile
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('chrome_render', ROOT / 'tools/test_navigation_chrome_render.py')
chrome = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chrome)


def fake_variant(label, bad):
    """Comparator unit-test data, never written as runtime evidence."""
    sessions = []
    for i in range(8):
        controlled = i >= 6
        score = bad if controlled else 0
        sessions.append({'session': 'contract-' + str(i), 'controlledInjection': controlled,
            'audited': {'frames': 80, 'active_frames': 30, 'pngs': 80,
                'appearance_bad': score, 'controlled_recovery_bad': score,
                'natural_bad': 0, 'pixel_bad': 0}})
    return {'variant': label, 'sessions': sessions}


class NavigationChromeSourceContracts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.old = chrome.BASELINE.read_text()
        cls.old_meta = json.loads(chrome.BASELINE_META.read_text())
        cls.ds = (ROOT / chrome.DS).read_text()
        cls.ts = (ROOT / chrome.TS).read_text()
        cls.fixed, cls.fixed_meta = chrome.extract(cls.ds, cls.ts)

    def test_exact_old_snapshot_not_candidate(self):
        self.assertEqual(chrome.sha(self.old), '27f55be274ae353dc2322f183d8275676c6e8b51139319c3c37578f8874cf041')
        self.assertEqual(self.old_meta['source_files'][chrome.DS], chrome.BASELINE_DS_SHA)
        self.assertIn('nav.topViewController === owner', self.old)
        self.assertIn('DispatchQueue.main.async', self.old)
        self.assertIn('private struct Saved: Codable {', self.old)
        self.assertEqual(chrome.sha(self.ts), self.fixed_meta['source_files'][chrome.TS])

    def test_each_candidate_declaration_is_real_source(self):
        for item in self.fixed_meta['declarations']:
            actual = chrome.declaration(self.ds, item['signature'])
            self.assertEqual(chrome.sha(actual), item['sha256'])
            self.assertIn(actual, self.fixed)
        self.assertIn(self.ts, self.fixed)
        self.assertTrue(chrome.source_checks(self.fixed, self.fixed_meta, self.old, self.old_meta)['baseline_integrity'])

    def test_mutated_old_is_rejected(self):
        with self.assertRaisesRegex(RuntimeError, 'integrity'):
            chrome.source_checks(self.fixed, self.fixed_meta, self.old + '\n// mutation', self.old_meta)

    def test_missing_or_duplicate_anchor_is_rejected(self):
        with self.assertRaises(RuntimeError):
            chrome.extract(self.ds.replace('enum NavBarAppearance {', 'enum MissingAppearance {'), self.ts)
        with self.assertRaises(RuntimeError):
            chrome.declaration('enum X { }\nenum X { }', 'enum X {')

    def test_generated_project_has_real_app_and_xctest(self):
        with tempfile.TemporaryDirectory() as tmp:
            project = chrome.create_project(Path(tmp), self.fixed)
            scheme = ET.parse(project / 'xcshareddata/xcschemes/ChromeRender.xcscheme')
            self.assertEqual(len(scheme.findall('.//TestableReference')), 1)
            refs = scheme.findall('.//BuildableReference')
            self.assertTrue(all(r.attrib['ReferencedContainer'] == 'container:ChromeRender.xcodeproj' for r in refs))
            pbx = (project / 'project.pbxproj').read_text()
            self.assertIn('com.apple.product-type.bundle.ui-testing', pbx)
            self.assertIn('TEST_TARGET_NAME = ChromeRender;', pbx)
            self.assertIn('org.navigationchrome.render.app', pbx)
            combined = (Path(tmp) / 'Harness.swift').read_text()
            self.assertTrue(combined.startswith(self.fixed))
            self.assertEqual(combined.count('enum NavBarAppearance {'), 1)
            self.assertEqual(combined.count('final class ThemeStore: ObservableObject {'), 1)
            self.assertIn('CADisplayLink', combined)
            self.assertIn('window.drawHierarchy', combined)
            self.assertIn('barRect.maxY', combined)

    def test_aba_sensitivity_contract_passes_only_improvement(self):
        result = chrome.compare([fake_variant('OLD_A', 12), fake_variant('FIXED', 0), fake_variant('OLD_B', 10)], True)
        self.assertTrue(result['passed'])
        self.assertTrue(all('NOT_ESTABLISHED' in row['controlled_lifecycle_regression']['user_video_bug_reproduced']
                            for row in result['findings'] if row['controlled']))

    def test_same_old_in_fixed_slot_fails(self):
        result = chrome.compare([fake_variant('OLD_A', 12), fake_variant('FIXED', 12), fake_variant('OLD_B', 10)], True)
        self.assertFalse(result['passed'])

    def test_nonreproducing_old_leg_fails(self):
        result = chrome.compare([fake_variant('OLD_A', 12), fake_variant('FIXED', 0), fake_variant('OLD_B', 0)], True)
        self.assertFalse(result['passed'])

    def test_natural_pixel_failure_cannot_hide_in_good_control(self):
        fixed = fake_variant('FIXED', 0)
        fixed['sessions'][0]['audited']['pixel_bad'] = 1
        result = chrome.compare([fake_variant('OLD_A', 12), fixed, fake_variant('OLD_B', 10)], True)
        self.assertFalse(result['passed'])

    def test_cadence_gate_keeps_original_strict_boundary(self):
        def records(gaps):
            timestamps = [0.0]
            for gap in gaps:
                timestamps.append(timestamps[-1] + gap)
            return [{'timestamp': t} for t in timestamps]
        self.assertTrue(chrome.cadence_diagnostics(records([0.04]*4))['passed'])
        self.assertFalse(chrome.cadence_diagnostics(records([0.06]*4))['passed'])
        self.assertFalse(chrome.cadence_diagnostics(records([0, 1.1, -0.5]))['passed'])
        # Even-length input still uses the original UPPER median, not mean.
        report = chrome.cadence_diagnostics(records([0.01, 0.08]))
        self.assertFalse(report['passed'])
        self.assertAlmostEqual(report['median_interval_seconds'], 0.08)
        self.assertEqual(report['threshold_seconds'], 0.05)

    def test_new_native_policy_dependency_is_not_silently_dropped(self):
        sig = 'func concordNativeNavigationChrome() -> some View {'
        self.assertEqual(self.fixed.count(sig), 1)
        self.assertNotIn(sig, self.old)
        actual = chrome.declaration(self.ds, sig)
        self.assertIn(actual, self.fixed)
        with self.assertRaisesRegex(RuntimeError, 'native policy'):
            chrome.source_checks(self.fixed.replace(actual, ''), self.fixed_meta, self.old, self.old_meta)

    def test_fixture_never_reimplements_production_navigation(self):
        fixture = (chrome.FIXTURE / 'NavigationChromeRenderHarness.swift').read_text()
        for sig in chrome.SIGNATURES + chrome.METHODS:
            self.assertNotIn(sig, fixture)
        self.assertIn('.modifier(FullScreenDragBack())', fixture)
        self.assertIn('controlledPublicItemOverride', fixture)
        self.assertNotIn('UINavigationControllerDelegate', fixture)
        self.assertNotIn('setNavigationBarHidden', fixture)


if __name__ == '__main__':
    unittest.main(verbosity=2)
