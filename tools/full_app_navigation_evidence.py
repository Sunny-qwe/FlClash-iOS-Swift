#!/usr/bin/env python3
"""Validate real FullApp checkpoint inventory; never infer visual/gesture PASS.

Synthetic dictionaries belong only to unit tests, not runtime artifacts.
"""
import math


class EvidenceError(RuntimeError):
    pass


def require(value, message):
    if not value:
        raise EvidenceError(message)


def required_steps():
    steps = {'advanced-hub', 'tools-root-returned', 'tools-root-post-back',
             'native-network-route-list', 'native-network-exclude-route-list',
             'native-iconset-preview', 'iconset-preview-post-back',
             'new-custom-editor', 'profiles-root-returned', 'profiles-root-post-back',
             'custom-dialers', 'provider-detail-unavailable',
             'script-editor-clean', 'script-dirty-back-confirm',
             'script-dirty-back-cancel-return', 'script-discard-post-back', 'script-clean-post-back',
             'hostname-quick-clean', 'hostname-quick-clean-post-back',
             'hostname-invalid-back-confirm', 'hostname-invalid-cancel-return',
             'hostname-invalid-discard-post-back', 'hostname-quick-reopened-post-back'}
    for prefix, count in [('A', 11), ('C', 4)]:
        for i in range(1, count + 1):
            steps.add(f'{prefix}{i}-cancelled')
            for attempt in (1, 2):
                steps.update(f'{prefix}{i}-{action}-{attempt}' for action in ['enter', 'back', 'post-back'])
    for i in range(2):
        steps.update(f'network-route-{i}-{action}' for action in [
            'add-dialog', 'add-cancel-return', 'quick-editor', 'quick-cancel-return',
            'post-back', 'reentered', 'reentered-post-back'])
    for i in range(3):
        steps.add(f'custom-more-{i}-post-back')
    return steps


def summarize_navigation_evidence(records):
    require(isinstance(records, list) and records, 'No real App checkpoints')
    by_step = {}
    for record in records:
        require(isinstance(record, dict) and record.get('scope') == 'real-app-system-screenshot',
                'Not a real App screenshot checkpoint')
        step = record.get('step')
        require(isinstance(step, str) and step and step not in by_step, 'Missing/duplicate checkpoint: ' + str(step))
        require(record.get('visual_acceptance') == 'REVIEW_REQUIRED', 'Checkpoint must not claim visual PASS: ' + step)
        timestamp = record.get('wallTimeUnix')
        require(isinstance(timestamp, (int, float)) and math.isfinite(timestamp) and timestamp > 0,
                'Missing real capture timestamp: ' + step)
        by_step[step] = record
    missing = sorted(required_steps() - by_step.keys())
    require(not missing, 'Missing extended real App checkpoints: ' + ', '.join(missing))
    for prefix, count in [('A', 11), ('C', 4)]:
        for i in range(1, count + 1):
            for attempt in (1, 2):
                step = f'{prefix}{i}-enter-{attempt}'
                for roi in ['top_background', 'body_background']:
                    rgb = by_step[step].get(roi, {}).get('rgb_mean')
                    require(isinstance(rgb, list) and len(rgb) == 3 and all(
                        isinstance(v, (int, float)) and math.isfinite(v) and 0 <= v <= 255 for v in rgb),
                        'Background ROI unavailable, not visual PASS: ' + step)
    tools = {}
    for i in range(1, 11):
        unavailable = by_step.get(f'T{i}-unavailable')
        if unavailable:
            require(unavailable.get('status') == 'BLOCKED' and unavailable.get('reason'), 'Unexplained Tools omission')
            require(f'T{i}-enter-1' not in by_step and f'T{i}-enter-2' not in by_step, 'Contradictory Tools evidence')
            tools[f'T{i}'] = 'BLOCKED'
        else:
            for attempt in (1, 2):
                for action in ['enter', 'return-boundary', 'post-back']:
                    require(f'T{i}-{action}-{attempt}' in by_step, 'Missing Tools two-way checkpoint')
            tools[f'T{i}'] = 'TWO_ROUNDS_OBSERVED'
    provider = by_step['provider-detail-unavailable']
    require(provider.get('status') == 'BLOCKED' and provider.get('reason'), 'Provider live/VPN-off gate must remain explicit')
    gestures = {}
    names = ['network-route-0', 'network-route-1', 'iconset-preview', 'custom-dns',
             'custom-more-0', 'custom-more-1', 'custom-more-2', 'hostname-fullscreen']
    if tools['T2'] != 'BLOCKED':
        names.append('tools-about')
    for name in names:
        require(name + '-pre-drag' in by_step, 'Missing pre-touch evidence: ' + name)
        require(name + '-mid-drag' in by_step or name + '-mid-drag-unavailable' in by_step,
                'Missing held-touch evidence or blocker: ' + name)
        record = by_step.get(name + '-cancel-return', {})
        state = record.get('status')
        require(state in ['OBSERVED_CANCEL_RETURN', 'BLOCKED'], 'Missing cancellation outcome: ' + name)
        require(record.get('same_page_after_release') is True, 'Cancellation did not verify the same page: ' + name)
        require(record.get('native_percent_driven_pop_claimed') is False, 'Native percentage-driven pop not established')
        if state == 'OBSERVED_CANCEL_RETURN':
            require(record.get('capture_during_held_touch') is True and record.get('movement_observed') is True,
                    'Unproven movement cannot pass cancellation: ' + name)
            start, finish = record.get('touch_start_wallTimeUnix'), record.get('mid_screenshot_finished_wallTimeUnix')
            require(isinstance(start, (int, float)) and isinstance(finish, (int, float)) and start < finish < start + 5,
                    'Screenshot was not completed in held-touch window: ' + name)
        gestures[name] = state
    return {'status': 'EXTENDED_CHECKPOINTS_COMPLETED_REVIEW_REQUIRED', 'checkpoint_count': len(records),
            'tools_routes': tools, 'gesture_evidence': gestures,
            'blocked': [{'step': r['step'], 'reason': r.get('reason', 'See checkpoint evidence')}
                        for r in records if r.get('status') == 'BLOCKED'],
            'visual_acceptance': 'REVIEW_REQUIRED', 'black_line_fix_verified': False,
            'native_percent_driven_pop_verified': False, 'vpn_verified': False}
