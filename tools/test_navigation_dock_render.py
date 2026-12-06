#!/usr/bin/env python3
"""Render the extracted production SwiftUI dock; default NEVER skips Simulator.

macOS: python3 tools/test_navigation_dock_render.py --artifacts-dir build/navigation-dock-render
Add --verify-regression to render a one-line, reverse-alignment negative control.
--source-only explicitly generates/inspects sources; it is NOT a rendering pass.
No ConcordCore/Rust/Tailscale or third-party Python dependencies are involved.
"""
from pathlib import Path
import argparse
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = Path(__file__).resolve().parent / 'fixture'
ALIGNMENT = '.frame(width: geometry.size.width, height: barHeight, alignment: .topLeading)'


def unique_replace(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError('Production measurement anchor drifted: ' + repr(old))
    return text.replace(old, new, 1)


def declaration(source, signature):
    """Extract a top-level Swift declaration, not a reimplementation.

    The regex lexes comments and string literals so their braces are ignored.
    Anchors and extracted declaration hashes are included in manifest.json.
    """
    if source.count(signature) != 1:
        raise RuntimeError('Expected exactly one production declaration: ' + signature)
    start = source.index(signature)
    opening = source.index('{', start)
    token = re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"""[\s\S]*?"""|"(?:\\.|[^"\\])*"|[{}]')
    depth = 0
    for match in token.finditer(source, opening):
        if match.group() == '{':
            depth += 1
        elif match.group() == '}':
            depth -= 1
            if depth == 0:
                return source[start:match.end()]
    raise RuntimeError('Unterminated production declaration: ' + signature)


def extracted_sources(source, verify_regression):
    signatures = ['enum ReferenceDockGeometry {', 'struct ReferenceDockDrag {',
                  'enum AppTab: Int, CaseIterable {',
                  'private struct ReferenceNavigationDock: View {',
                  'private struct ReferenceDockPressStyle: ButtonStyle {']
    chunks = {s: declaration(source, s) for s in signatures}
    dock = chunks[signatures[3]]
    dock = unique_replace(dock,
        '                    .offset(x: CGFloat(lens.center - lens.width / 2)',
        '                    .background(DockFrameProbe(name: "lens"))\n'
        '                    .offset(x: CGFloat(lens.center - lens.width / 2)')
    dock = unique_replace(dock, '                    .buttonStyle(ReferenceDockPressStyle())',
        '                    .buttonStyle(ReferenceDockPressStyle())\n'
        '                    .background(DockFrameProbe(name: "button-\\(tab.rawValue)"))')
    dock = unique_replace(dock, '                    .accessibilityLabel(tab.title)',
        '                    .accessibilityLabel(tab.title)\n'
        '                    .accessibilityIdentifier("dock-tab-\\(tab.rawValue)")')
    dock = unique_replace(dock, '        .background(surface, in: Capsule())',
        '        .background(surface, in: Capsule())\n'
        '        .background(DockFrameProbe(name: "dock"))')
    legacy = ''
    if verify_regression:
        legacy = unique_replace(dock, ALIGNMENT,
            '.frame(width: geometry.size.width, height: barHeight)')
        legacy = unique_replace(legacy, 'private struct ReferenceNavigationDock: View {',
            'private struct LegacyReferenceNavigationDock: View {')
    output = 'import SwiftUI\nimport UIKit\n\n' + '\n\n'.join(
        chunks[s] if s != signatures[3] else dock for s in signatures)
    if legacy:
        output += '\n\n#if VERIFY_REGRESSION\n' + legacy + '\n#endif\n'
    hashes = {s: hashlib.sha256(v.encode()).hexdigest() for s, v in chunks.items()}
    return output, hashes


def run(command, *, timeout=180, log=None):
    print('+', ' '.join(str(p) for p in command), flush=True)
    if log:
        with open(log, 'w') as handle:
            result = subprocess.run(command, stdout=handle, stderr=subprocess.STDOUT, timeout=timeout)
        if result.returncode:
            print(Path(log).read_text(errors='replace')[-16000:], file=sys.stderr)
            raise RuntimeError('Command failed (%s); see %s' % (result.returncode, log))
        return ''
    result = subprocess.run(command, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, timeout=timeout)
    if result.returncode:
        raise RuntimeError('Command failed: %s\n%s\n%s' % (command, result.stdout, result.stderr))
    return result.stdout


def create_project(directory, verify_regression):
    """A tiny native app + XCUITest project, generated without xcodegen."""
    directory.mkdir(parents=True, exist_ok=True)
    project = directory / 'DockRender.xcodeproj'
    project.mkdir(exist_ok=True)
    conditions = 'VERIFY_REGRESSION' if verify_regression else ''
    # Fixed PBX identifiers are local to this generated project.
    ids = {name: '%024X' % n for n, name in enumerate([
        'project', 'main', 'products', 'app', 'tests', 'appProduct', 'testProduct',
        'appSources', 'testSources', 'production', 'harness', 'testFile',
        'productionBuild', 'harnessBuild', 'testBuild', 'appConfigs', 'testConfigs',
        'projectConfigs', 'appDebug', 'testDebug', 'projectDebug', 'dependency', 'proxy'], 1)}
    def i(name):
        return ids[name]
    objects = []
    def obj(name, content):
        objects.append(i(name) + ' = {' + content + '};')
    obj('project', 'isa = PBXProject; attributes = {LastUpgradeCheck = 1600; TargetAttributes = {'
        + i('tests') + ' = {TestTargetID = ' + i('app') + ';};};}; buildConfigurationList = '
        + i('projectConfigs') + '; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; '
        'knownRegions = (en, Base); mainGroup = ' + i('main') + '; productRefGroup = '
        + i('products') + '; projectDirPath = ""; projectRoot = ""; targets = ('
        + i('app') + ',' + i('tests') + ');')
    obj('main', 'isa = PBXGroup; children = (' + ','.join(i(n) for n in
        ['production', 'harness', 'testFile', 'products']) + '); sourceTree = "<group>";')
    obj('products', 'isa = PBXGroup; children = (' + i('appProduct') + ',' + i('testProduct')
        + '); name = Products; sourceTree = "<group>";')
    for name, path in [('production', 'ProductionDock.swift'), ('harness', 'Harness.swift'), ('testFile', 'RenderTests.swift')]:
        obj(name, 'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = '
            + path + '; sourceTree = "<group>";')
    for name, path, kind in [('appProduct', 'DockRender.app', 'wrapper.application'),
                              ('testProduct', 'DockRenderUITests.xctest', 'wrapper.cfbundle')]:
        obj(name, 'isa = PBXFileReference; explicitFileType = ' + kind
            + '; includeInIndex = 0; path = ' + path + '; sourceTree = BUILT_PRODUCTS_DIR;')
    for build, ref in [('productionBuild', 'production'), ('harnessBuild', 'harness'), ('testBuild', 'testFile')]:
        obj(build, 'isa = PBXBuildFile; fileRef = ' + i(ref) + ';')
    for name, files in [('appSources', ['harnessBuild']), ('testSources', ['testBuild'])]:
        obj(name, 'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ('
            + ','.join(i(f) for f in files) + '); runOnlyForDeploymentPostprocessing = 0;')
    for name, product, cfg, sources, target_name, kind in [
        ('app', 'appProduct', 'appConfigs', 'appSources', 'DockRender', 'application'),
        ('tests', 'testProduct', 'testConfigs', 'testSources', 'DockRenderUITests', 'bundle.ui-testing')]:
        deps = i('dependency') if name == 'tests' else ''
        obj(name, 'isa = PBXNativeTarget; buildConfigurationList = ' + i(cfg)
            + '; buildPhases = (' + i(sources) + '); buildRules = (); dependencies = (' + deps
            + '); name = ' + target_name + '; productName = ' + target_name
            + '; productReference = ' + i(product) + '; productType = "com.apple.product-type.' + kind + '";')
    obj('proxy', 'isa = PBXContainerItemProxy; containerPortal = ' + i('project')
        + '; proxyType = 1; remoteGlobalIDString = ' + i('app') + '; remoteInfo = DockRender;')
    obj('dependency', 'isa = PBXTargetDependency; target = ' + i('app') + '; targetProxy = ' + i('proxy') + ';')
    common = ('CLANG_ENABLE_MODULES = YES; SWIFT_VERSION = 5.0; IPHONEOS_DEPLOYMENT_TARGET = 17.0; '
              'SDKROOT = iphoneos; TARGETED_DEVICE_FAMILY = 1; CODE_SIGNING_ALLOWED = NO; '
              'SWIFT_OPTIMIZATION_LEVEL = "-Onone"; DEBUG_INFORMATION_FORMAT = dwarf; '
              'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited) ' + conditions + '"; ')
    for cfg, target, bundle in [('appDebug', 'DockRender', 'app'), ('testDebug', 'DockRenderUITests', 'uitests')]:
        extra = ('INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES; '
                 'INFOPLIST_KEY_UILaunchScreen_Generation = YES; '
                 'INFOPLIST_KEY_UISupportedInterfaceOrientations = UIInterfaceOrientationPortrait;') if bundle == 'app' else 'TEST_TARGET_NAME = DockRender;'
        obj(cfg, 'isa = XCBuildConfiguration; name = Debug; buildSettings = {' + common
            + 'PRODUCT_NAME = ' + target + '; PRODUCT_BUNDLE_IDENTIFIER = org.navigationdock.render.' + bundle
            + '; GENERATE_INFOPLIST_FILE = YES; LD_RUNPATH_SEARCH_PATHS = ("$(inherited)",'
              '"@executable_path/Frameworks", "@loader_path/Frameworks"); ' + extra + '};')
    obj('projectDebug', 'isa = XCBuildConfiguration; name = Debug; buildSettings = {' + common + '};')
    for name, cfg in [('projectConfigs', 'projectDebug'), ('appConfigs', 'appDebug'), ('testConfigs', 'testDebug')]:
        obj(name, 'isa = XCConfigurationList; buildConfigurations = (' + i(cfg)
            + '); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug;')
    (project / 'project.pbxproj').write_text('// !$*UTF8*$!\n{archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n'
        + '\n'.join(objects) + '\n}; rootObject = ' + i('project') + ';}\n')
    schemes = project / 'xcshareddata/xcschemes'
    schemes.mkdir(parents=True, exist_ok=True)
    def ref(target, product, name):
        return ('<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="' + i(target)
                + '" BuildableName="' + product + '" BlueprintName="' + name
                + '" ReferencedContainer="container:DockRender.xcodeproj"/>')
    app_ref = ref('app', 'DockRender.app', 'DockRender')
    test_ref = ref('tests', 'DockRenderUITests.xctest', 'DockRenderUITests')
    (schemes / 'DockRender.xcscheme').write_text('<?xml version="1.0" encoding="UTF-8"?>\n'
        '<Scheme LastUpgradeVersion="1600" version="1.3"><BuildAction parallelizeBuildables="NO" buildImplicitDependencies="YES">'
        '<BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="NO" '
        'buildForArchiving="NO" buildForAnalyzing="YES">' + app_ref + '</BuildActionEntry>'
        '<BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" '
        'buildForArchiving="NO" buildForAnalyzing="YES">' + test_ref + '</BuildActionEntry></BuildActionEntries></BuildAction>'
        '<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" '
        'selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">'
        '<Testables><TestableReference skipped="NO">' + test_ref + '</TestableReference></Testables></TestAction>'
        '<LaunchAction buildConfiguration="Debug"><BuildableProductRunnable runnableDebuggingMode="0">'
        + app_ref + '</BuildableProductRunnable></LaunchAction></Scheme>')
    return project


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--artifacts-dir', type=Path, default=ROOT / 'build/navigation-dock-render')
    parser.add_argument('--source-only', action='store_true', help='Generate sources only; explicitly NOT render success')
    parser.add_argument('--verify-regression', action='store_true', help='Also require old default-centering defect to reproduce')
    parser.add_argument('--keep-simulator', action='store_true')
    parser.add_argument('--timeout', type=int, default=900, help='xcodebuild/test timeout seconds')
    args = parser.parse_args()
    out = args.artifacts_dir.expanduser().resolve()
    out.mkdir(parents=True, exist_ok=True)
    report = {'status': 'STARTED', 'rendered': False, 'source_only': args.source_only,
              'verify_regression': args.verify_regression,
              'coverage': ['390/selected0', '390/selected1', '390/selected2', '390/selected3',
                           '320/selected3', '430/selected3'],
              'limitations': ['Standalone production dock/theme; not full ContentView/routing.',
                  'Chinese localization and mutable theme preferences are explicit dependency stubs; palette, accent enum and theme role code are production extractions.',
                  '390/320/430pt centered logical viewports on one >=430pt, 3x iPhone Simulator.',
                  'Native XCUITest taps and rendered layout; not full drag/VoiceOver/dark/Dynamic Type QA.']}
    udid = None
    started = time.time()
    exit_code = 0
    try:
        source = (ROOT / 'ConcordiOS/ContentView.swift').read_text()
        production, hashes = extracted_sources(source, args.verify_regression)
        theme_source = (ROOT / 'ConcordiOS/Views/DesignSystem.swift').read_text()
        theme_store = (ROOT / 'ConcordiOS/Models/ThemeStore.swift').read_text()
        theme_chunks = [declaration(theme_source, signature) for signature in
                        ['enum UpstreamLightPalette {', 'enum ConcordTheme {', 'extension Color {']]
        theme_chunks += [declaration(theme_store, signature) for signature in
                         ['enum ThemeAccent: String, CaseIterable, Identifiable {',
                          'enum ThemeColorStyle: String, CaseIterable, Identifiable {']]
        production += '\n\n' + '\n\n'.join(theme_chunks)
        report['production_theme_sha256'] = hashlib.sha256(theme_source.encode()).hexdigest()
        report['theme_declaration_sha256'] = [hashlib.sha256(s.encode()).hexdigest() for s in theme_chunks]
        report['source_sha256'] = hashlib.sha256(source.encode()).hexdigest()
        report['declaration_sha256'] = hashes
        report['instrumentation'] = ['Non-layout GeometryReader backgrounds before offset on lens/buttons.',
            'Background on outer dock; Button accessibilityIdentifier only.',
            'All production geometry, label, layout, gesture and button-style code retained.']
        generated = out / 'harness'
        project = create_project(generated, args.verify_regression)
        (generated / 'ProductionDock.swift').write_text(production)
        # Keep private production declarations private: compile host and extraction in ONE file.
        (generated / 'Harness.swift').write_text(production + '\n\n' +
            (FIXTURE / 'NavigationDockRenderHarness.swift').read_text())
        shutil.copyfile(FIXTURE / 'NavigationDockRenderUITests.swift', generated / 'RenderTests.swift')
        if args.source_only:
            report['status'] = 'SOURCE_ONLY_NOT_RENDERED'
            print('SOURCE-ONLY: extraction/project generated; NO Swift compilation, Simulator, frames, taps or screenshots verified.')
        else:
            if platform.system() != 'Darwin' or not shutil.which('xcrun') or not shutil.which('xcodebuild'):
                raise RuntimeError('macOS with full Xcode + iOS Simulator required; default execution cannot skip. '
                                   'Use --source-only ONLY for explicitly non-rendering inspection.')
            runtimes = json.loads(run(['xcrun', 'simctl', 'list', 'runtimes', '--json']))['runtimes']
            available = [r for r in runtimes if r.get('isAvailable') and '.iOS-' in r['identifier']]
            if not available:
                raise RuntimeError('No available iOS Simulator runtime; install one in Xcode. No silent skip.')
            runtime = max(available, key=lambda r: tuple(int(v) for v in r['version'].split('.')))
            types = json.loads(run(['xcrun', 'simctl', 'list', 'devicetypes', '--json']))['devicetypes']
            # These models are >=430pt wide at 3x. Prefer an exact 430pt screen.
            preferred = ['iPhone 16 Plus', 'iPhone 15 Plus', 'iPhone 16 Pro Max',
                         'iPhone 17 Pro Max', 'iPhone 15 Pro Max']
            device = next((d for name in preferred for d in types if d['name'] == name), None)
            if device is None:
                raise RuntimeError('No supported >=430pt/3x iPhone simulator device type: ' + str(preferred))
            udid = run(['xcrun', 'simctl', 'create', 'NavigationDockRender-' + uuid.uuid4().hex[:8],
                        device['identifier'], runtime['identifier']]).strip()
            report['simulator'] = {'udid': udid, 'device': device['name'], 'runtime': runtime['identifier']}
            run(['xcrun', 'simctl', 'boot', udid])
            run(['xcrun', 'simctl', 'bootstatus', udid, '-b'], timeout=240, log=out / 'simulator-boot.log')
            result = out / 'Render.xcresult'
            if result.exists():
                # Result bundles must not exist before xcodebuild. Never delete unrelated files.
                backup = out / ('Render.previous-' + uuid.uuid4().hex[:8] + '.xcresult')
                result.rename(backup)
            screenshots = out / 'screenshots'
            if screenshots.exists():
                screenshots.rename(out / ('screenshots.previous-' + uuid.uuid4().hex[:8]))
            test_error = None
            try:
                run(['xcodebuild', 'test', '-project', str(project), '-scheme', 'DockRender',
                     '-configuration', 'Debug', '-sdk', 'iphonesimulator',
                     '-destination', 'platform=iOS Simulator,id=' + udid,
                     '-parallel-testing-enabled', 'NO', '-derivedDataPath', str(out / 'DerivedData'),
                     '-resultBundlePath', str(result), 'CODE_SIGNING_ALLOWED=NO'],
                    timeout=args.timeout, log=out / 'xcodebuild.log')
            except Exception as error:
                test_error = error
            # Always retain the native result bundle; export attachments even for a failed test.
            if result.exists():
                try:
                    run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', str(result),
                         '--output-path', str(out / 'screenshots')], timeout=120,
                        log=out / 'attachment-export.log')
                except Exception as error:
                    report['attachment_export_error'] = str(error)
                    if test_error is None:
                        test_error = error
            pngs = list((out / 'screenshots').rglob('*.png')) if (out / 'screenshots').exists() else []
            report['screenshot_count'] = len(pngs)
            if test_error:
                raise test_error
            if len(pngs) < (7 if args.verify_regression else 6):
                raise RuntimeError('Missing required real screenshots (need >=6, or >=7 with A/B), got ' + str(len(pngs)))
            report['rendered'] = True
            report['status'] = 'PASS'
            report['negative_control'] = 'REPRODUCED_EXPECTED_OLD_FAILURE' if args.verify_regression else 'NOT_REQUESTED'
            print('PASS: real SwiftUI frames, native accessibility frames, taps, selected lens and screenshot artifacts.')
    except Exception as error:
        report['status'] = 'FAIL'
        report['error'] = str(error)
        exit_code = 1
        print('FAIL:', error, file=sys.stderr)
    finally:
        if udid and not args.keep_simulator:
            for action in ['shutdown', 'delete']:
                try:
                    run(['xcrun', 'simctl', action, udid], timeout=90)
                except Exception as error:
                    report.setdefault('cleanup_errors', []).append(str(error))
        report['elapsed_seconds'] = round(time.time() - started, 2)
        (out / 'manifest.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
        print('Artifacts:', out)
    return exit_code


if __name__ == '__main__':
    sys.exit(main())
