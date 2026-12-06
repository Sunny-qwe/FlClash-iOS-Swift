#!/usr/bin/env python3
"""Pure Python evidence-validator contracts; NO runtime/visual evidence."""
from pathlib import Path
import copy
import importlib.util
import unittest

PATH = Path(__file__).resolve().parents[1] / 'full_app_navigation_evidence.py'
spec = importlib.util.spec_from_file_location('full_app_evidence', PATH)
evidence = importlib.util.module_from_spec(spec)
spec.loader.exec_module(evidence)


def contract_records():
    # Synthetic unit-test dictionaries only. Never exported as App artifacts.
    records = {s: {'step': s, 'scope': 'real-app-system-screenshot', 'wallTimeUnix': 1,
                  'visual_acceptance': 'REVIEW_REQUIRED'} for s in evidence.required_steps()}
    for step, r in records.items():
        if '-enter-' in step:
            r.update(top_background={'rgb_mean': [239, 237, 240]}, body_background={'rgb_mean': [239, 237, 240]})
    def add(step, **details):
        records[step] = {'step': step, 'scope': 'real-app-system-screenshot', 'wallTimeUnix': 1,
                         'visual_acceptance': 'REVIEW_REQUIRED', **details}
    records['provider-detail-unavailable'].update(status='BLOCKED', reason='Live VPN-off contract')
    for i in range(1, 11):
        add(f'T{i}-unavailable', status='BLOCKED', reason='Contract unavailable route')
    for name in ['network-route-0', 'network-route-1', 'iconset-preview', 'custom-dns',
                 'custom-more-0', 'custom-more-1', 'custom-more-2', 'hostname-fullscreen']:
        add(name + '-pre-drag')
        add(name + '-mid-drag-unavailable', status='BLOCKED', reason='Contract unavailable capture')
        add(name + '-cancel-return', status='BLOCKED', same_page_after_release=True,
            native_percent_driven_pop_claimed=False, reason='Contract no movement')
    for name in ['network-route-0', 'network-route-1', 'iconset-preview', 'hostname-fullscreen']:
        add(name + '-pre-completed-drag')
        add(name + '-drag-release-boundary')
        add(name + '-completed-drag-blocked', status='BLOCKED', reason='Contract gesture blocked')
        add(name + '-button-post-back')
    return list(records.values())


class FullAppEvidenceContracts(unittest.TestCase):
    def setUp(self):
        self.records = contract_records()

    def row(self, step):
        return next(r for r in self.records if r['step'] == step)

    def observed_cancel(self, name='custom-dns'):
        final = self.row(name + '-cancel-return')
        final.update(status='OBSERVED_CANCEL_RETURN', movement_observed=True,
            capture_during_held_touch=True, mid_capture_complete=True,
            gesture_kind='native-edge-pop-candidate', touch_start_wallTimeUnix=10,
            mid_screenshot_finished_wallTimeUnix=12, touch_command_return_wallTimeUnix=16,
            mid_AX_finished_wallTimeUnix=13)
        mid = self.row(name + '-mid-drag-unavailable')
        mid.update(final)
        mid.update(step=name + '-mid-drag', wallTimeUnix=11,
                   status='MOVED_CANCEL_RETURN_REQUIRES_SAME_PAGE_CHECK')
        return final, mid

    def test_complete_inventory_still_does_not_claim_visual_or_native_pop(self):
        result = evidence.summarize_navigation_evidence(self.records)
        self.assertFalse(result['black_line_fix_verified'])
        self.assertFalse(result['native_percent_driven_pop_verified'])
        self.assertTrue(result['blocked'])

    def test_old_completion_marker_cannot_replace_new_returns(self):
        self.records.remove(self.row('A1-post-back-2'))
        with self.assertRaisesRegex(evidence.EvidenceError, 'Missing extended'):
            evidence.summarize_navigation_evidence(self.records)

    def test_missing_or_nonfinite_roi_rejected(self):
        self.row('C3-enter-1')['top_background']['rgb_mean'][0] = float('nan')
        with self.assertRaisesRegex(evidence.EvidenceError, 'ROI'):
            evidence.summarize_navigation_evidence(self.records)

    def test_tools_omission_must_be_explicit(self):
        self.records.remove(self.row('T8-unavailable'))
        with self.assertRaisesRegex(evidence.EvidenceError, 'Tools'):
            evidence.summarize_navigation_evidence(self.records)

    def test_final_same_page_without_held_movement_is_not_observed_cancel(self):
        self.row('custom-dns-cancel-return')['status'] = 'OBSERVED_CANCEL_RETURN'
        with self.assertRaisesRegex(evidence.EvidenceError, 'Unproven movement'):
            evidence.summarize_navigation_evidence(self.records)

    def test_late_screenshot_cannot_pass_movement_gate(self):
        self.row('custom-dns-cancel-return').update(status='OBSERVED_CANCEL_RETURN',
            movement_observed=True, capture_during_held_touch=True,
            touch_start_wallTimeUnix=10, mid_screenshot_finished_wallTimeUnix=16)
        with self.assertRaisesRegex(evidence.EvidenceError, 'held-touch'):
            evidence.summarize_navigation_evidence(self.records)

    def test_precise_observed_cancel_remains_only_an_observation(self):
        self.observed_cancel()
        report = evidence.summarize_navigation_evidence(self.records)
        self.assertEqual(report['gesture_evidence']['custom-dns'], 'OBSERVED_CANCEL_RETURN')
        self.assertFalse(report['native_percent_driven_pop_verified'])
        self.assertFalse(report['black_line_fix_verified'])

    def test_missing_mid_worker_cannot_pass_by_final_assertion(self):
        final, _ = self.observed_cancel()
        final['mid_capture_complete'] = False
        with self.assertRaisesRegex(evidence.EvidenceError, 'Incomplete/missing'):
            evidence.summarize_navigation_evidence(self.records)

    def test_missing_actual_mid_movement_cannot_pass(self):
        _, mid = self.observed_cancel()
        mid['movement_observed'] = False
        with self.assertRaisesRegex(evidence.EvidenceError, 'Incomplete/missing'):
            evidence.summarize_navigation_evidence(self.records)

    def test_cross_gesture_timeline_cannot_be_mixed(self):
        _, mid = self.observed_cancel()
        mid['touch_start_wallTimeUnix'] = 1
        with self.assertRaisesRegex(evidence.EvidenceError, 'identity mismatch'):
            evidence.summarize_navigation_evidence(self.records)

    def test_missing_preback_and_completed_drag_fallback_are_rejected(self):
        for step in ['A1-pre-back-1', 'network-route-0-button-post-back', 'global-dns-add',
                     'custom-provider-menu', 'custom-rule-provider-form']:
            saved = self.row(step)
            self.records.remove(saved)
            with self.subTest(step=step), self.assertRaises(evidence.EvidenceError):
                evidence.summarize_navigation_evidence(self.records)
            self.records.append(saved)

    def test_duplicate_cannot_hide_first_blocker(self):
        self.records.append(copy.deepcopy(self.records[0]))
        with self.assertRaisesRegex(evidence.EvidenceError, 'duplicate'):
            evidence.summarize_navigation_evidence(self.records)

    def test_provider_gate_cannot_be_silently_removed(self):
        self.row('provider-detail-unavailable')['status'] = 'PASS'
        with self.assertRaisesRegex(evidence.EvidenceError, 'Provider'):
            evidence.summarize_navigation_evidence(self.records)


if __name__ == '__main__':
    unittest.main(verbosity=2)
