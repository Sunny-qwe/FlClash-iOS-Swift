#!/usr/bin/env python3
"""Run exact-production navigation chrome in an isolated Simulator XCUITest app.

Default is a REAL xcodebuild test, never a source-only fallback. --source-only
explicitly generates artifacts without claiming a render pass. --verify-regression
runs exact73df082 OLD_A / working-tree FIXED / OLD_B and requires a measurable,
repeatable difference in the explicitly labelled controlled item-override test.
"""
from pathlib import Path
import argparse
import hashlib
import importlib.util
import json
import os
import platform
import shutil
import subprocess
import sys
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = Path(__file__).resolve().parent / 'fixture'
DS = 'ConcordiOS/Views/DesignSystem.swift'
TS = 'ConcordiOS/Models/ThemeStore.swift'
BASELINE_COMMIT = 'bcbc9fd281c79535b4135b344505bc2be55a48e5'
BASELINE_DS_SHA = 'b9c22129c9fc3f3a3bf36f6b35731b29395033e41006c11573f515c159ce2a0e'
BASELINE_EXTRACTED_SHA = '27f55be274ae353dc2322f183d8275676c6e8b51139319c3c37578f8874cf041'
BASELINE = FIXTURE / 'NavigationChromeBaseline73df082.swift'
BASELINE_META = BASELINE.with_suffix('.json')
_spec = importlib.util.spec_from_file_location('dock_render_support', ROOT / 'tools/test_navigation_dock_render.py')
_dock = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_dock)
declaration = _dock.declaration
run = _dock.run

SIGNATURES = [
    'enum UpstreamLightPalette {', 'enum ConcordTheme {', 'extension Color {',
    'enum NavBarAppearance {', 'private struct NavigationChromeModifier: ViewModifier {',
    'private struct NavigationChromeResolver: UIViewControllerRepresentable {',
    'struct OpaqueNavBarBackgroundModifier: ViewModifier {',
    'struct UpstreamBackButton: View {',
    'private struct UpstreamNavBarModifier: ViewModifier {',
    'enum MotionDuration {', 'enum UpstreamMotion {', 'struct FullScreenDragBack: ViewModifier {',
    'enum UpstreamHaptics {', 'struct UpstreamSwellTintButtonStyle: ButtonStyle {',
    'struct MergedPressEffect<Content: View>: View {',
]
CANDIDATE_ONLY_SIGNATURES = ['private enum NavigationChromeColors {']
CANDIDATE_ONLY_METHODS = ['func concordNativeNavigationChrome() -> some View {']
METHODS = ['func concordNavBarBackground() -> some View {',
           'func applyOpaqueNavBarBackground() -> some View {',
           'func upstreamNavBar(title: String) -> some View {']


def sha(text):
    return hashlib.sha256(text.encode('utf-8') if isinstance(text, str) else text).hexdigest()


def extract(ds, ts, extra=()):
    # Keep exact OLD compilation bytes frozen. New shared declarations are
    # extracted verbatim only when they exist in the candidate source.
    candidate_only = [s for s in CANDIDATE_ONLY_SIGNATURES if s in ds]
    chunks = [(s, declaration(ds, s)) for s in SIGNATURES + candidate_only + list(extra)]
    candidate_methods = [s for s in CANDIDATE_ONLY_METHODS if s in ds]
    methods = [(s, declaration(ds, s)) for s in METHODS + candidate_methods]
    # Single compilation unit preserves production fileprivate/private visibility.
    # Exact method bodies are enclosed in an extension; no navigation reimplementation.
    text = 'import SwiftUI\nimport UIKit\nimport Combine\n\n' + '\n\n'.join(v for _, v in chunks)
    text += '\n\nextension View {\n' + '\n\n'.join(v for _, v in methods) + '\n}\n\n'
    text += '// COMPLETE production ThemeStore.swift, including persistence and Color helpers.\n' + ts + '\n'
    metadata = {'source_files': {DS: sha(ds), TS: sha(ts)},
                'declarations': [{'signature': s, 'sha256': sha(v),
                                  'source': DS, 'first_line': ds[:ds.index(v)].count('\n') + 1}
                                 for s, v in chunks + methods],
                'theme_store': 'Entire unmodified production file, not a preference stub',
                'dependency_substitutions': ['String.l10n returns its key: only unused ThemeStore preference labels; fixture titles are explicit Chinese text'],
                'extracted_sha256': sha(text)}
    return text, metadata


def freeze_baseline():
    ds = subprocess.check_output(['git', '-C', str(ROOT), 'show', BASELINE_COMMIT + ':' + DS]).decode()
    ts = subprocess.check_output(['git', '-C', str(ROOT), 'show', BASELINE_COMMIT + ':' + TS]).decode()
    if sha(ds) != BASELINE_DS_SHA:
        raise RuntimeError('Exact73df082 DesignSystem fingerprint mismatch')
    text, metadata = extract(ds, ts)
    metadata.update(remote_snapshot='73df082', local_snapshot=BASELINE_COMMIT,
                    snapshot_sha256=sha(text), generated_from='git show pinned initial snapshot; never working-tree candidate')
    BASELINE.write_text(text)
    BASELINE_META.write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + '\n')
    return metadata


def source_checks(candidate, metadata, old, old_meta):
    if (old_meta['source_files'][DS] != BASELINE_DS_SHA or sha(old) != BASELINE_EXTRACTED_SHA
            or sha(old) != old_meta['snapshot_sha256']):
        raise RuntimeError('Committed exact73df082 baseline integrity check failed')
    for sig in SIGNATURES + METHODS:
        expected_count = 2 if sig == 'extension Color {' else 1  # full ThemeStore adds its own Color helpers
        if candidate.count(sig) != expected_count or old.count(sig) != expected_count:
            raise RuntimeError('Duplicate/missing extracted production declaration: ' + sig)
    for sig in CANDIDATE_ONLY_SIGNATURES:
        if 'NavigationChromeColors.resolve(' in candidate and candidate.count(sig) != 1:
            raise RuntimeError('Missing real candidate dependency: ' + sig)
    if 'NavigationChromeColors.resolve(' in candidate:
        for sig in CANDIDATE_ONLY_METHODS:
            if candidate.count(sig) != 1:
                raise RuntimeError('Missing real candidate native policy: ' + sig)
    for token in ['DispatchQueue.main.async', 'nav.topViewController === owner',
                  '.toolbarBackground(ConcordTheme.pageBackground']:
        if token not in old:
            raise RuntimeError('Baseline no longer has exact old navigation behavior: ' + token)
    if 'final class ThemeStore: ObservableObject {' not in candidate or 'private struct Saved: Codable {' not in candidate:
        raise RuntimeError('Complete real ThemeStore is required, not a stub')
    return {'baseline_integrity': True, 'declarations_extracted': len(metadata['declarations']),
            'candidate_equals_old': metadata['extracted_sha256'] == old_meta['extracted_sha256'],
            'runtime_executed': False}


def create_project(directory, production):
    project = _dock.create_project(directory, False)
    # Reuse the audited no-dependency PBX generator, then give this fixture unique
    # target, scheme, bundle IDs. Never touches the production Xcode project.
    pbx = project / 'project.pbxproj'
    pbx.write_text(pbx.read_text().replace('DockRender', 'ChromeRender')
                   .replace('ProductionDock.swift', 'ProductionChrome.swift')
                   .replace('org.navigationdock.render', 'org.navigationchrome.render'))
    scheme = project / 'xcshareddata/xcschemes/DockRender.xcscheme'
    scheme_text = scheme.read_text().replace('DockRender', 'ChromeRender')
    scheme.unlink()
    (scheme.parent / 'ChromeRender.xcscheme').write_text(scheme_text)
    renamed = project.with_name('ChromeRender.xcodeproj')
    if renamed.exists():
        shutil.rmtree(renamed)
    project.rename(renamed)
    (directory / 'ProductionChrome.swift').write_text(production)
    harness = (FIXTURE / 'NavigationChromeRenderHarness.swift').read_text()
    (directory / 'Harness.swift').write_text(production + '\n\n' + harness)
    shutil.copyfile(FIXTURE / 'NavigationChromeRenderUITests.swift', directory / 'RenderTests.swift')
    return renamed


def choose_simulator(requested_runtime=None, requested_device=None):
    runtimes = json.loads(run(['xcrun', 'simctl', 'list', 'runtimes', '-j']))['runtimes']
    available = [r for r in runtimes if r.get('isAvailable') and '.iOS-' in r['identifier']]
    if requested_runtime:
        available = [r for r in available if requested_runtime in r['identifier'] or requested_runtime == r.get('version')]
    available = [r for r in available if tuple(int(x) for x in r.get('version', '0').split('.')) >= (17,)]
    if not available:
        raise RuntimeError('No installed available iOS >=17 Simulator runtime; install one in Xcode')
    runtime = max(available, key=lambda r: tuple(int(x) for x in r['version'].split('.')))
    types = json.loads(run(['xcrun', 'simctl', 'list', 'devicetypes', '-j']))['devicetypes']
    def version_number(text):
        return tuple((list(map(int, text.split('.'))) + [0, 0])[:3])
    runtime_version = version_number(runtime['version'])
    phones = [d for d in types if 'iPhone' in d['name']
              and version_number(d.get('minRuntimeVersionString', '0')) <= runtime_version
              and runtime_version <= version_number(d.get('maxRuntimeVersionString', '9999.0'))]
    preferred = [requested_device] if requested_device else ['iPhone 16 Pro Max', 'iPhone 17 Pro Max', 'iPhone 15 Pro Max', 'iPhone 14 Pro Max']
    for name in preferred:
        for device in phones:
            if name in (device['name'], device['identifier']):
                return runtime, device
    raise RuntimeError('Need an installed >=430pt iPhone Simulator type; use --device-type')


def export_evidence(udid, out):
    container = Path(run(['xcrun', 'simctl', 'get_app_container', udid,
                          'org.navigationchrome.render.app', 'data']).strip())
    folder = container / 'Documents/ChromeEvidence'
    if not folder.is_dir():
        raise RuntimeError('No app-generated dynamic evidence directory')
    shutil.copytree(folder, out / 'evidence', dirs_exist_ok=True)
    sessions = []
    for path in sorted((out / 'evidence').glob('*/summary.json')):
        summary = json.loads(path.read_text())
        summary['artifact_directory'] = str(path.parent.relative_to(out))
        sessions.append(summary)
    if not sessions:
        raise RuntimeError('No per-scenario CADisplayLink summary; test was not exercised')
    (out / 'summary.json').write_text(json.dumps(sessions, ensure_ascii=False, indent=2) + '\n')
    return sessions


def execute_variant(label, production, udid, out, timeout):
    out.mkdir(parents=True, exist_ok=True)
    project = create_project(out / 'fixture', production)
    result = out / 'ChromeRender.xcresult'
    if result.exists():
        shutil.rmtree(result)
    # Simulator recorder observes the compositor independently of drawHierarchy.
    # Do not claim that the in-process pixel crops alone prove a composited flash.
    video_log = open(out / 'video.log', 'w')
    video = subprocess.Popen(['xcrun', 'simctl', 'io', udid, 'recordVideo', '--codec=h264',
                              '--force', str(out / 'screen.mov')], stdout=video_log, stderr=subprocess.STDOUT)
    error = None
    try:
        run(['xcodebuild', 'test', '-project', str(project), '-scheme', 'ChromeRender',
             '-configuration', 'Debug', '-destination', 'platform=iOS Simulator,id=' + udid,
             '-derivedDataPath', str(out / 'DerivedData'), '-resultBundlePath', str(result),
             '-parallel-testing-enabled', 'NO', '-maximum-concurrent-test-simulator-destinations', '1',
             'CODE_SIGNING_ALLOWED=NO'], timeout=timeout, log=out / 'xcodebuild.log')
    except Exception as exc:
        error = exc
    finally:
        import signal
        video.send_signal(signal.SIGINT)
        try:
            video.wait(timeout=30)
        except subprocess.TimeoutExpired:
            video.terminate()
            video.wait(timeout=10)
        video_log.close()
    if result.exists():
        try:
            run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', str(result),
                 '--output-path', str(out / 'attachments')], timeout=180, log=out / 'attachment-export.log')
        except Exception as exc:
            error = error or exc
    sessions = []
    evidence_error = None
    try:
        sessions = export_evidence(udid, out)
        if error is None:
            validate_sessions(out, sessions)
    except Exception as exc:
        evidence_error = exc
    if error or evidence_error:
        diagnostics = {'variant': label,
            'xcodebuild_or_attachment_error': str(error) if error else None,
            'secondary_evidence_error': str(evidence_error) if evidence_error else None,
            'exported_sessions': len(sessions),
            'primary_log': str(out / 'xcodebuild.log'), 'xcresult': str(result)}
        (out / 'execution-errors.json').write_text(json.dumps(diagnostics, indent=2) + '\n')
        # Never replace the actual first XCTest failure with a downstream
        # missing/partial evidence error from a test that never reached taps.
        if error:
            suffix = '\nSecondary evidence export: ' + str(evidence_error) if evidence_error else ''
            raise RuntimeError(str(error) + suffix) from error
        raise evidence_error
    if not (out / 'screen.mov').exists() or (out / 'screen.mov').stat().st_size < 1024:
        raise RuntimeError('Independent Simulator recording missing')
    return {'variant': label, 'sessions': sessions, 'status': 'XCTEST_PASSED'}


def cadence_diagnostics(records):
    """Keep the original upper-median 50ms gate; retain WHY it rejected data."""
    times = [r['timestamp'] for r in records]
    all_gaps = [b - a for a, b in zip(times, times[1:])]
    gaps = sorted(g for g in all_gaps if 0 < g < 1)
    median = gaps[len(gaps) // 2] if gaps else None
    p95 = gaps[min(len(gaps)-1, int(len(gaps)*0.95))] if gaps else None
    return {'records': len(records), 'valid_gaps': len(gaps),
        'excluded_gaps': len(all_gaps)-len(gaps), 'median_interval_seconds': median,
        'p95_interval_seconds': p95, 'worst_valid_interval_seconds': max(gaps) if gaps else None,
        'threshold_seconds': 0.05, 'median_definition': 'upper median of 0<gap<1s; unchanged',
        'passed': median is not None and median <= 0.05,
        'interpretation': 'Sampling adequacy only; not a measured display refresh rate or UI verdict'}


def validate_sessions(out, sessions):
    """Recompute counters from actual JSONL + PNGs, not trusted app summaries."""
    if len(sessions) != 8:
        raise RuntimeError('Expected all 8 natural/controlled sessions, got ' + str(len(sessions)))
    seen = set()
    for session in sessions:
        name = session['session']
        if name in seen:
            raise RuntimeError('Duplicate session ' + name)
        seen.add(name)
        folder = out / session['artifact_directory']
        records = [json.loads(line) for line in (folder / 'frames.jsonl').read_text().splitlines() if line]
        if len(records) < 30 or session.get('errors'):
            raise RuntimeError('Missing/broken per-frame captures for ' + name + ': ' + str(session.get('errors')))
        pngs = []
        for record in records:
            png = folder / record.get('png', 'MISSING')
            if not png.is_file() or png.read_bytes()[:8] != b'\x89PNG\r\n\x1a\n':
                raise RuntimeError('Missing actual PNG for frame ' + str(record.get('frame')) + ' / ' + name)
            pngs.append(png)
            if not record.get('items') or not record.get('barAppearances'):
                raise RuntimeError('Missing production bar/item diagnostics for ' + name)
        active = [r for r in records if r['transition']['active']]
        if len(active) < 8:
            raise RuntimeError('No adequate intermediate native transition samples for ' + name)
        cadence = cadence_diagnostics(records)
        (folder / 'cadence-diagnostics.json').write_text(json.dumps(cadence, indent=2) + '\n')
        if not cadence['passed']:
            raise RuntimeError('Insufficient display-link cadence (>50ms median / <20Hz) for ' + name
                + '; diagnostics=' + json.dumps(cadence, sort_keys=True))
        times = [r['timestamp'] for r in records]
        gaps = [b - a for a, b in zip(times, times[1:]) if 0 < b - a < 1]
        eligible = [r for r in records if r['eligibleForFailure']]
        appearance_bad = [r for r in eligible if r['appearanceWrong']]
        controlled_bad = [r for r in appearance_bad if (r.get('framesSinceControlledOverride') or 0) > 2]
        natural_bad = [r for r in appearance_bad if r.get('framesSinceControlledOverride') is None]
        pixel_bad = [r for r in eligible if r['pixels']['longSeparatorFraction'] >= 0.80 or r['pixels']['topBackgroundMismatchFraction'] >= 0.50]
        session['audited'] = {'frames': len(records), 'active_frames': len(active),
            'pngs': len(pngs), 'appearance_bad': len(appearance_bad),
            'controlled_recovery_bad': len(controlled_bad), 'natural_bad': len(natural_bad),
            'pixel_bad': len(pixel_bad), 'median_frame_interval': sorted(gaps)[len(gaps) // 2],
            'worst_frame_interval_under_1s': max(gaps),
            'first_bad_frame': appearance_bad[0]['frame'] if appearance_bad else None,
            'first_bad_png': appearance_bad[0]['png'] if appearance_bad else None}
        if session.get('toolbarClicks', 0) != 2:
            raise RuntimeError('Native toolbar clicks were not verified for ' + name)
        if session['controlledInjection'] and session.get('injectionCount', 0) < 2:
            raise RuntimeError('Controlled item override did not hit real transitions for ' + name)
        if not session['controlledInjection'] and session.get('injectionCount', 0) != 0:
            raise RuntimeError('Natural navigation loop was accidentally injected: ' + name)
    (out / 'summary.json').write_text(json.dumps(sessions, ensure_ascii=False, indent=2) + '\n')


def compare(variants, require_aba=False):
    indexed = {v['variant']: {s['session']: s for s in v['sessions']} for v in variants}
    candidate = indexed.get('FIXED', {})
    findings = []
    failures = []
    for name, fixed in candidate.items():
        audit = fixed['audited']
        # No allowance for sustained fixed defects; two frames is the explicitly
        # stated public-override recovery grace, already excluded in raw records.
        if audit['appearance_bad'] > 0:
            failures.append(name + ': fixed appearance defect after recovery grace')
        if audit['pixel_bad'] > 0:
            failures.append(name + ': fixed long stationary separator/top-background mismatch')
        row = {'session': name, 'controlled': fixed['controlledInjection'], 'fixed': audit}
        if require_aba:
            a = indexed.get('OLD_A', {}).get(name)
            b = indexed.get('OLD_B', {}).get(name)
            if not a or not b:
                failures.append(name + ': missing OLD_A/OLD_B pair')
                continue
            row.update(old_a=a['audited'], old_b=b['audited'])
            if fixed['controlledInjection']:
                a_score = a['audited']['controlled_recovery_bad']
                b_score = b['audited']['controlled_recovery_bad']
                score = audit['controlled_recovery_bad']
                reproduced = min(a_score, b_score) >= 3
                improved = min(a_score, b_score) - score >= 3
                # Broad window avoids pretending independent animation frame
                # counts are deterministic; both OLD legs must show the defect.
                repeatable = min(a_score, b_score) >= max(a_score, b_score) * 0.25
                row['controlled_lifecycle_regression'] = {'old_reproduced_both_legs': reproduced,
                    'fixed_recovery_improved': improved, 'aba_repeatable': repeatable,
                    'user_video_bug_reproduced': 'NOT_ESTABLISHED_BY_CONTROLLED_OVERRIDE'}
                if not (reproduced and improved and repeatable):
                    failures.append(name + ': controlled ABA lacked reproducible OLD vs FIXED sensitivity')
            else:
                row['natural_observation'] = 'Uninjected production loop; normal moving shadows logged separately, no user-video reproduction claim'
        findings.append(row)
    if len(candidate) != 8:
        failures.append('All 8 candidate sessions are mandatory')
    return {'schema': 1, 'passed': not failures, 'aba_required': require_aba,
            'interpretation': 'Controlled lifecycle sensitivity and natural render safety are separate conclusions; item shadows do not alone identify pixels as a separator.',
            'thresholds': {'controlled_override_recovery_grace_frames': 2,
                'fixed_allowed_eligible_appearance_bad_frames': 0, 'fixed_allowed_eligible_pixel_bad_frames': 0,
                'long_thin_stationary_line_width_fraction': 0.80,
                'top_background_mismatch_width_fraction': 0.50,
                'old_minimum_sustained_controlled_bad_frames_each_leg': 3},
            'findings': findings, 'failures': failures}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--artifacts-dir', type=Path, default=ROOT / 'build/navigation-chrome-render')
    parser.add_argument('--source-only', action='store_true')
    parser.add_argument('--verify-regression', action='store_true', help='Require exact OLD_A/FIXED/OLD_B controlled-regression sensitivity')
    parser.add_argument('--extra-declaration', action='append', default=[], help='Additional candidate-only DesignSystem declaration signature, verbatim')
    parser.add_argument('--runtime', help='Installed runtime identifier or version; default newest available iOS >=17')
    parser.add_argument('--device-type', help='Installed iPhone device type name or identifier (>=430pt)')
    parser.add_argument('--keep-simulator', action='store_true')
    parser.add_argument('--timeout', type=int, default=1800, help='Each real xcodebuild test timeout')
    args = parser.parse_args()
    out = args.artifacts_dir.expanduser().resolve()
    out.mkdir(parents=True, exist_ok=True)
    report = {'status': 'STARTED', 'rendered': False, 'source_only': args.source_only,
              'baseline': 'exact remote73df082 / local ' + BASELINE_COMMIT,
              'verify_regression': args.verify_regression, 'variants': [],
              'limitations': ['Not full App/VPN; actual production navigation and complete theme run on minimal SwiftUI pages.',
                  'drawHierarchy is in-process hierarchy pixel evidence, not the physical/compositor framebuffer; screen.mov is independent Simulator compositor evidence.',
                  'Controlled public UINavigationItem override is a deterministic lifecycle stressor, NOT proof the user-video race reproduced.',
                  'Production FullScreenDragBack is content translation plus dismiss; UIKit percentComplete may stay zero until dismiss.',
                  '320x568, 390x844, 430x932 are logical navigation viewports within a real >=430pt Simulator, not three physical device models.']}
    udid = None
    started = time.monotonic()
    code = 0
    try:
        baseline = BASELINE.read_text()
        baseline_meta = json.loads(BASELINE_META.read_text())
        candidate, candidate_meta = extract((ROOT / DS).read_text(), (ROOT / TS).read_text(), args.extra_declaration)
        report.update(baseline_sources=baseline_meta, candidate_sources=candidate_meta,
                      fixture_sha256={name: sha((FIXTURE / name).read_bytes()) for name in [
                          'NavigationChromeRenderHarness.swift', 'NavigationChromeRenderUITests.swift',
                          'NavigationChromeBaseline73df082.swift']},
                      runner_sha256=sha(Path(__file__).read_bytes()),
                      project_generator_sha256=sha((ROOT / 'tools/test_navigation_dock_render.py').read_bytes()))
        report['source_checks'] = source_checks(candidate, candidate_meta, baseline, baseline_meta)
        for label, source in [('OLD_A', baseline), ('FIXED', candidate), ('OLD_B', baseline)]:
            create_project(out / label / 'fixture', source)
        if args.source_only:
            report['status'] = 'SOURCE_ONLY_NOT_RENDERED'
            print('SOURCE_ONLY_NOT_RENDERED: exact production extraction + project generation only')
        else:
            if platform.system() != 'Darwin' or not shutil.which('xcrun') or not shutil.which('xcodebuild'):
                raise RuntimeError('Real rendering requires macOS + xcrun + xcodebuild. Use --source-only ONLY for explicit non-render checks.')
            runtime, device = choose_simulator(args.runtime, args.device_type)
            udid = run(['xcrun', 'simctl', 'create', 'NavigationChrome-' + uuid.uuid4().hex[:8],
                        device['identifier'], runtime['identifier']]).strip()
            report['simulator'] = {'udid': udid, 'runtime': runtime, 'device_type': device}
            run(['xcrun', 'simctl', 'boot', udid])
            run(['xcrun', 'simctl', 'bootstatus', udid, '-b'], timeout=240)
            run(['xcrun', 'simctl', 'status_bar', udid, 'override', '--time', '9:41', '--dataNetwork', 'wifi', '--wifiBars', '3', '--batteryState', 'charged', '--batteryLevel', '100'])
            sequence = [('OLD_A', baseline), ('FIXED', candidate), ('OLD_B', baseline)] if args.verify_regression else [('FIXED', candidate)]
            for label, source in sequence:
                # Remove prior evidence/preferences, guaranteeing fresh comparable runs.
                subprocess.run(['xcrun', 'simctl', 'uninstall', udid, 'org.navigationchrome.render.app'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                report['variants'].append(execute_variant(label, source, udid, out / label, args.timeout))
            comparison = compare(report['variants'], require_aba=args.verify_regression)
            (out / 'comparison.json').write_text(json.dumps(comparison, ensure_ascii=False, indent=2) + '\n')
            report['comparison'] = comparison
            report['rendered'] = True
            if not comparison['passed']:
                raise RuntimeError('Dynamic evidence comparison failed; see comparison.json')
            report['status'] = 'PASS'
    except Exception as exc:
        code = 1
        report.update(status='FAIL', error=str(exc))
        print('FAIL:', exc, file=sys.stderr)
    finally:
        if udid and not args.keep_simulator:
            for action in ['shutdown', 'delete']:
                try:
                    run(['xcrun', 'simctl', action, udid], timeout=90)
                except Exception as exc:
                    report.setdefault('cleanup_errors', []).append(str(exc))
        report['elapsed_seconds'] = round(time.monotonic() - started, 3)
        (out / 'manifest.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
        print('Artifacts:', out)
    return code


if __name__ == '__main__':
    sys.exit(main())
