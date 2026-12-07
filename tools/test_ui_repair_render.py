#!/usr/bin/env python3
"""Native production menu/group/DNS render regression. Default NEVER skips Xcode.
Only localization and mutable preference storage are dependency stubs. Layout,
colors, press effects, icons, menu overlay and DNS empty state are extracted.
--source-only generates sources and is explicitly NOT a runtime pass.
"""
from pathlib import Path
import argparse, hashlib, json, platform, shutil, sys, time, uuid
from test_navigation_dock_render import declaration, create_project, run
ROOT=Path(__file__).resolve().parents[1]
FIXTURE=ROOT/'tools/fixture'

def extract():
    ds=(ROOT/'ConcordiOS/Views/DesignSystem.swift').read_text()
    theme=(ROOT/'ConcordiOS/Models/ThemeStore.swift').read_text()
    profiles=(ROOT/'ConcordiOS/Views/ProfilesView.swift').read_text()
    dns=(ROOT/'ConcordiOS/Views/DnsSettingsView.swift').read_text()
    parts={}
    for source, signatures in [(ds,['enum UpstreamLightPalette {','enum ConcordTheme {','extension Color {',
        'enum MotionDuration {','enum UpstreamHaptics {','struct UpstreamBackButton: View {',
        'struct UpstreamSwellTintButtonStyle: ButtonStyle {','struct MergedPressEffect<Content: View>: View {',
        'struct UpstreamSharedPressButtonStyle: ButtonStyle {','struct UpstreamSwellButtonStyle: ButtonStyle {',
        'enum UpstreamBarBackgroundRole {','struct UpstreamBarButtonGroup: View {',
        'enum FlClashShapes {','struct Cookie12Shape: Shape {']),
        (theme,['enum ThemeAccent: String, CaseIterable, Identifiable {','enum ThemeColorStyle: String, CaseIterable, Identifiable {']),
        (profiles,['struct ReferenceScreenshotMenuItem {','struct ReferenceScreenshotMenu: View {',
        'private struct ReferenceMenuContentHeightKey: PreferenceKey {','enum ReferenceMenuLayout {',
        'struct ReferenceAnchoredMenuOverlay: View {']),
        (dns,['struct DnsEmptyState<AddButton: View>: View {','struct DnsAddButton: View {','struct DnsEmptyIllustration: View {'])]:
        for signature in signatures: parts[signature]=declaration(source,signature)
    return '\n\n'.join(parts.values()),{s:hashlib.sha256(v.encode()).hexdigest() for s,v in parts.items()}

def instrument_component_geometry(production, hashes):
    """One reversible, read-only probe in this component harness ONLY."""
    signature='struct ReferenceScreenshotMenu: View {'
    expected=('a3ad5beac58ff5ea7a41fa41c2388e' 'c8173bcf4a65c09872bb9db83db6085778')
    original=declaration(production,signature)
    source_hash=hashlib.sha256(original.encode()).hexdigest()
    if hashes.get(signature) != expected or source_hash != expected:
        raise RuntimeError('Unreviewed production menu declaration for geometry probe')
    # Match the actual framed viewport/card-background seam, not row content.
    slot=('        .frame(width: width, height: min(maxHeight ?? .greatestFiniteMagnitude,\n'
          '                                       contentHeight > 0 ? contentHeight : ReferenceMenuLayout.minimumHeight(items)))\n'
          '        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 28))')
    probe='        .background(UIFrameProbe(name:"overlayMenu"))\n'
    if original.count(slot) != 1 or production.count(original) != 1 or probe in production:
        raise RuntimeError('Expected one uninstrumented menu viewport probe slot')
    instrumented_menu=original.replace(slot,slot.replace('        .background(ConcordTheme.cardBackground',
                                                        probe+'        .background(ConcordTheme.cardBackground',1),1)
    if instrumented_menu.count(probe) != 1:
        raise RuntimeError('Expected exactly one component menu geometry probe')
    restored=instrumented_menu.replace(probe,'',1)
    if restored.encode() != original.encode():
        raise RuntimeError('Removing geometry probe did not restore exact production declaration')
    instrumented=production.replace(original,instrumented_menu,1)
    if instrumented.count(probe) != 1 or instrumented.replace(probe,'',1).encode() != production.encode():
        raise RuntimeError('Component instrumentation changed bytes outside the reviewed probe')
    readback=declaration(instrumented,signature)
    if readback != instrumented_menu:
        raise RuntimeError('Instrumented production declaration readback mismatch')
    return instrumented,{
        'scope':'COMPONENT_HARNESS_ONLY_READ_ONLY_GEOMETRY_NOT_PRODUCTION_APP',
        'signature':signature,'production_declaration_sha256':source_hash,
        'instrumented_declaration_sha256':hashlib.sha256(instrumented_menu.encode()).hexdigest(),
        'production_source_sha256':hashlib.sha256(production.encode()).hexdigest(),
        'instrumented_source_sha256':hashlib.sha256(instrumented.encode()).hexdigest(),
        'probe_sha256':hashlib.sha256(probe.encode()).hexdigest(),
        'probe_count':1,'stripped_declaration_equals_production':True,
        'stripped_source_equals_production':True,'production_files_modified':False,
        'geometry_source':'UIFrameProbe.frame(in:.global) at framed viewport before card background',
        'limitations':'Generated Harness.swift IS instrumented; not unchanged production or full-app evidence.'}

def production_back_toolbar():
    # Reuse the real native-toolbar policy, including compiler/availability
    # guards. Only substitute the content slot to retain frame instrumentation
    # and the custom-action/default-dismiss test variants; never copy the policy.
    ds=(ROOT/'ConcordiOS/Views/DesignSystem.swift').read_text()
    modifier=declaration(ds,'private struct UpstreamNavBarModifier: ViewModifier {')
    toolbar=declaration(modifier,'.toolbar {')
    if toolbar.count('{ leadingContent }') != 3:
        raise RuntimeError('Production back toolbar content slots changed')
    body=toolbar[toolbar.index('{')+1:toolbar.rindex('}')]
    body=body.replace('{ leadingContent }','{ backControl }')
    return ('@ToolbarContentBuilder\n    private var productionBackToolbar: some ToolbarContent {'+body+'\n    }',
            hashlib.sha256(toolbar.encode()).hexdigest())

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--artifacts-dir',type=Path,default=ROOT/'build/ui-repair-render')
    p.add_argument('--source-only',action='store_true')
    p.add_argument('--timeout',type=int,default=900)
    a=p.parse_args();out=a.artifacts_dir.resolve();out.mkdir(parents=True,exist_ok=True)
    m={'status':'STARTED','rendered':False,'source_only':a.source_only,
       'coverage':['320/390/430 production group+menu','native menu selection/outside dismiss',
       'profile/global shared DNS empty state and add','accessibility text','dark mode','legacy same-color control',
       'production two-line provider labels at 168/169pt, normal/AX3, 320/390/430 logical widths',
       'production provider overlay bounds and capped ScrollView last-item native taps',
       'production UpstreamBackButton 44pt circle samples, native/page-owned hosts, custom action/default dismiss'],
       'pass_scope':'Only named extracted-component assertions and screenshot capture; NOT full-app or exhaustive visual acceptance',
       'limitations':['Standalone extracted components, not full app or DNS persistence.',
       'Localization and preference storage are explicit dependency stubs; actual production theme/geometry/press are extracted.',
       'One >=430pt Simulator with centered logical width variants; not separate device models.']}
    udid=None;started=time.time();code=0
    try:
        production,hashes=extract();m['declaration_sha256']=hashes
        component_production,instrumentation=instrument_component_geometry(production,hashes)
        m['component_instrumentation']=instrumentation
        generated=out/'harness';project=create_project(generated,False)
        # The generator compiles Harness.swift. Its other production reference
        # is deliberately not a second build input (no duplicate declarations).
        (generated/'ProductionDock.swift').write_text('import SwiftUI\nimport UIKit\n'+production+'\n')
        harness=(FIXTURE/'UIRepairRenderHarness.swift').read_text()
        toolbar,toolbar_hash=production_back_toolbar()
        marker='// PRODUCTION_BACK_TOOLBAR'
        if harness.count(marker) != 1:
            raise RuntimeError('Expected one production back-toolbar injection slot')
        harness=harness.replace(marker,toolbar)
        m['back_toolbar_source_sha256']=toolbar_hash
        (generated/'Harness.swift').write_text('import SwiftUI\nimport UIKit\n'+component_production+'\n'+harness)
        shutil.copyfile(FIXTURE/'UIRepairRenderUITests.swift',generated/'RenderTests.swift')
        m['generated_sha256']=hashlib.sha256((generated/'Harness.swift').read_bytes()).hexdigest()
        m['tests_sha256']=hashlib.sha256((generated/'RenderTests.swift').read_bytes()).hexdigest()
        m['required_screenshot_count']=41  # original 11 retained; 30 new scoped captures
        if extract() != (production,hashes):
            raise RuntimeError('Production declarations changed during extraction; rerun against a stable tree')
        m['extraction_consistent']=True
        if a.source_only:
            m['status']='SOURCE_ONLY_NOT_RENDERED'
            print('SOURCE-ONLY: no Swift compilation, simulator, pixels or taps verified.')
        else:
            if platform.system()!='Darwin' or not shutil.which('xcrun') or not shutil.which('xcodebuild'):
                raise RuntimeError('Full macOS Xcode and Simulator required; no silent skip')
            runtimes=json.loads(run(['xcrun','simctl','list','runtimes','--json']))['runtimes']
            ready=[r for r in runtimes if r.get('isAvailable') and '.iOS-' in r['identifier']]
            if not ready:raise RuntimeError('No installed iOS Simulator runtime')
            runtime=max(ready,key=lambda r:tuple(int(x) for x in r['version'].split('.')))
            types=json.loads(run(['xcrun','simctl','list','devicetypes','--json']))['devicetypes']
            preferred=['iPhone 16 Plus','iPhone 15 Plus','iPhone 16 Pro Max','iPhone 17 Pro Max']
            device=next((d for n in preferred for d in types if d['name']==n),None)
            if not device:raise RuntimeError('No supported >=430pt iPhone type')
            udid=run(['xcrun','simctl','create','UIRepair-'+uuid.uuid4().hex[:8],device['identifier'],runtime['identifier']]).strip()
            m['simulator']={'udid':udid,'device':device['name'],'runtime':runtime['identifier']}
            run(['xcrun','simctl','boot',udid]);run(['xcrun','simctl','bootstatus',udid,'-b'],timeout=240,log=out/'simulator-boot.log')
            result=out/'Render.xcresult'
            if result.exists():result.rename(out/('Render.previous-'+uuid.uuid4().hex[:8]+'.xcresult'))
            screenshots=out/'screenshots'
            if screenshots.exists():screenshots.rename(out/('screenshots.previous-'+uuid.uuid4().hex[:8]))
            error=None
            try:
                run(['xcodebuild','test','-project',str(project),'-scheme','DockRender','-configuration','Debug',
                     '-sdk','iphonesimulator','-destination','platform=iOS Simulator,id='+udid,
                     '-parallel-testing-enabled','NO','-derivedDataPath',str(out/'DerivedData'),
                     '-resultBundlePath',str(result),'CODE_SIGNING_ALLOWED=NO'],timeout=a.timeout,log=out/'xcodebuild.log')
            except Exception as e:error=e
            if result.exists():
                try:run(['xcrun','xcresulttool','export','attachments','--path',str(result),'--output-path',str(out/'screenshots')],timeout=120,log=out/'attachment-export.log')
                except Exception as e:
                    if error is None:error=e
            if error:raise error
            pngs=list((out/'screenshots').rglob('*.png'));m['screenshot_count']=len(pngs)
            if len(pngs)<41:raise RuntimeError('Missing component screenshots (11 original + 30 new required): '+str(len(pngs)))
            if extract() != (production,hashes):
                raise RuntimeError('Production declarations changed during runtime verification; rerun')
            m.update(status='PASS',rendered=True)
            print('PASS: scoped production component assertions/taps and 41 screenshots; NOT full-app or exhaustive visual acceptance')
    except Exception as e:
        m.update(status='FAIL',error=str(e));code=1;print('FAIL:',e,file=sys.stderr)
    finally:
        if udid:
            for action in ['shutdown','delete']:
                try:run(['xcrun','simctl',action,udid],timeout=90)
                except Exception as e:m.setdefault('cleanup_errors',[]).append(str(e))
        m['elapsed_seconds']=round(time.time()-started,2)
        (out/'manifest.json').write_text(json.dumps(m,ensure_ascii=False,indent=2)+'\n')
    return code
if __name__=='__main__':sys.exit(main())
