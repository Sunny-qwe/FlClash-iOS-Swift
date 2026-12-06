#!/usr/bin/env python3
"""Reference profiles regression; explicit --source-only is NON-COMPILING.
Default requires swiftc and runs the existing extracted-production Swift tests.
Neither mode launches iOS, renders SwiftUI, reads keys, or touches user data.
The SHA values were captured from the clean local b8dd976 source snapshot
(e3d1a54) BEFORE the reference UI edits; do not regenerate from edited code.
"""
from pathlib import Path
import argparse
import hashlib
import runpy
import shutil

ROOT = Path(__file__).resolve().parents[1]
legacy = runpy.run_path(str(ROOT / 'tools/test_profiles_video.py'))
block = legacy['block']
SHA = {
    'profiles|final class FileImportPresenter:': 'af6902e28821daf3b5b4db411cbd50303a92cb00b54d028abcf7118f21739faa',
    'profiles|struct FileImportDiagnostics {': '520417317f7cce920c4160c3a10894e59ec75064d90e80649ccde825aac499f2',
    'profiles|private struct ProfileExportDocument:': '04047acd84276e04a1ac7f58cb9b3972f7f9b2b749637820369631202ca33249',
    'profiles|enum ProfileNavDestination:': '5f0e217eac42e540629530efdf9d44002745344c54819e95da35ba7a8286b40f',
    'profiles|private func activateCustom(': '6a08778fd2c1685cf0b4ef78c1dca4198b4dcc7d6c68e4d5923d6985b58f408a',
    'profiles|private func activate(': 'e6525e355a2ed7aa7933e9b33f109e7c002d44afd48e0d2a5bf6f5fde1f831ff',
    'profiles|private func sync(': '6643289f6048c3c8872b0656cc1d7cf2db3cb1e1e3b865a1c257cded9a09a248',
    'profiles|private func updateAll(': 'ec73d0740645b58f3da832c2fef55af4a732f01bbd6de61655f66916ec819afb',
    'profiles|private func customProfileUsers(': 'bb8c702f6aec1903ce80a277af3d22ce717f6485858bdfc84357aec55c52ccc1',
    'profiles|private func deleteCustomMessage(': '5f6ae5f0843c04676f18cbdff9f9b97375576e4754831d5cb082ff704bd485f6',
    'profiles|private func deleteMessage(': '0953877be22145a08927476510a8e6b5da83644bd6392ecc2e5807eed22c4e83',
    'profiles|private func handlePickedFile(': 'b4c7c59d2cbd0cc215ea94cb77ad2ad493cb379383614d2f6c47c4a853e915e3',
    'profiles|private func copyLink(': '47beb43eb377e1d785c20ffcfa08dff4b2bccf0612d4542622d34c02affffc46',
    'profiles|private func export(': 'ee6ce546cb8d642ea8d8e7896f664903b50007083d0e2122c8ae7709a539c9b0',
    'profiles|private struct ProfileReorderDraft:': 'b67a2221b359c87567ac8f4c7ffed037d0f18418338762aca398bacda9a0690b',
    'form|private var duplicateProfile:': 'b681f88cc56c58646da35c526a16c509c2caaa0c30b70911c4626cfda8e17342',
    'form|private func performImport()': 'c5126436a6ab46499b5cf4edfe4b0cfd6b31cdb7cdee2dc8b1803f12eb17b013',
    'custom|private var isUntouched:': '1f64fb66ee7e684284b81df4daaa022c19302d0760a9eabf408990ba0a88480c',
    'custom|private func handleBack()': '5ef44ab0c46173a6dcbc4f8dbc55634ef739538cb96108b65d7f0cec3bd5d338',
    'custom|private func importFromURL(': '8a14a835f9f85455c7996b177a2ee47a80dd5147f307351f0b687945f49319e1',
    'custom|private func importFromFile(': '846d9b901d0e576966476eae0e6e5fd8498c8858e97630f6e6410bde46fcef7d',
    'custom|private func receiveImport(': 'daed45480f470582bf9dd894c08d48e2a3f808f33c44a6d4c45d9cd7510e8e02',
    'custom|private func applyPendingImport()': '49f7a978360c66516a01309a74377f1d3a67182ac5273f39f7fa40ce7a171868',
    'custom|enum CustomProfileYAMLImporter {': '9212cf1d4c3c33b5e19ac5f1c2db7d5caaff6a38f321574bd701562cfcefd452',
}
MODEL_SHA = {
    'ProfileStore.swift': 'c7c8bf7cf6ac3249ff37dc404d81ec3f5a463f68411c5441c4229cc2c7e9b71f',
    'UnifiedImport.swift': 'aa81bad2d0208bae990b64edaa353a1b15b7e51af16c2f15e0747f8d388255a4',
    'CustomProfileStore.swift': '21452854fd6450ca2e999cb46a33186ec65d567c21d06ff91299899a1a9c66cd',
}


def source_checks():
    legacy['source_checks']()
    from all_pages_business_guard import reverse_all_page_navigation
    profiles_for_hash = reverse_all_page_navigation('ConcordiOS/Views/ProfilesView.swift', legacy['profiles'])
    for key, expected in SHA.items():
        name, marker = key.split('|', 1)
        source_for_hash = profiles_for_hash if name == 'profiles' else legacy[name]
        actual = hashlib.sha256(block(source_for_hash, marker).encode()).hexdigest()
        assert actual == expected, f'PROTECTED PRODUCTION BODY CHANGED: {key}: {actual}'
    for name, expected in MODEL_SHA.items():
        actual = hashlib.sha256((ROOT / 'ConcordiOS/Models' / name).read_bytes()).hexdigest()
        assert actual == expected, f'PROTECTED MODEL CHANGED: {name}'
    print(f'PASS source: {len(SHA)} exact production blocks and {len(MODEL_SHA)} complete model files match baseline SHA-256')
    profiles, form, custom = (legacy[n] for n in ('profiles', 'form', 'custom'))
    add = block(profiles, 'private var addProfileMenuItems:')
    assert add.count('ReferenceScreenshotMenuItem(') == 4
    for wire in ('ProfileNavDestination.scan', 'FileImportPresenter.shared.present',
                 'handlePickedFile(.success(url))', 'autoImport: false',
                 'customStore.addProfile(name: "未命名")', 'ProfileNavDestination.customProfile(profile.id, true)'):
        assert wire in add, wire
    root_bar = block(profiles, 'private var profilePageBar:')
    assert 'size: 24, weight: .semibold' in root_bar
    assert '.frame(height: 56)' in root_bar
    for wire in ('await updateAll()', 'ProfileReorderDraft(', 'showAddMenu.toggle()', 'plus.circle'):
        assert wire in root_bar, wire
    assert 'Menu {' not in root_bar and 'Menu {' not in add
    add_overlay = block(profiles, '.overlayPreferenceValue(ProfileAddMenuAnchorKey.self)')
    assert 'ReferenceAnchoredMenuOverlay(anchor: rect, availableSize: geometry.size,' in add_overlay
    assert 'items: addProfileMenuItems, identifier: "profiles.addMenu"' in add_overlay
    assert 'showAddMenu = false' in add_overlay
    assert '.anchorPreference(key: ProfileAddMenuAnchorKey.self' in profiles
    shared_overlay = block(profiles, 'struct ReferenceAnchoredMenuOverlay:')
    assert 'ReferenceScreenshotMenu(items: items, width: width,' in shared_overlay
    assert 'ReferenceMenuLayout.width(available: availableSize.width,' in shared_overlay
    assert '.onTapGesture(perform: onDismiss)' in shared_overlay
    assert 'static let rootWidth: CGFloat = 169' in block(profiles, 'enum ReferenceMenuLayout')
    for marker in ('private func customProfileCard(', 'private func profileCard('):
        card = block(profiles, marker)
        assert '.frame(minHeight: 64)' in card
        assert 'size: 17, weight: .semibold' in card
        assert 'expiryDateString' not in card, 'No screenshot-absent expiry badge'
        assert '.shadow(' not in card, 'No screenshot-absent floating card shadow'
    assert '.presentationDetents([.fraction(0.5625), .fraction(0.9)], selection: $selectedDetent)' in form
    assert '@State private var selectedDetent: PresentationDetent = .fraction(0.5625)' in form
    assert '.presentationContentInteraction(.resizes)' in form
    assert '.height(submitError' not in form
    assert 'text.badge.plus' in form and 'text.badge.minus' in form
    assert '.background(ConcordTheme.cardBackground, in: Circle())' in form
    assert '.background(ConcordTheme.cardBackground, in: Capsule())' in form
    assert '.font(.system(size: 17, weight: .regular))' in form
    assert '.font(.system(size: 16, weight: .regular))' in form
    assert '.interactiveDismissDisabled(importer.isImporting || isDirty)' in form
    assert 'Button(action: requestClose)' in form and 'showDiscardConfirmation = true' in form
    assert 'await performImport()' in block(form, '.task')
    assert 'else { linkFocused = true }' not in block(form, '.task')
    assert 'if let duplicate = duplicateProfile' not in form, 'No duplicate permanent warning'
    assert 'if let error = importFailure' in form, 'Real errors must remain visible'
    for field in ('linkFocused', 'nameFocused', 'ageFocused'):
        assert f'.onChange(of: {field})' in form
    assert 'ReferenceScreenshotMenu(items: menuItems(for: presentedMenu, profile: profile), width: 168)' in custom
    assert '有 \\(issues.count) 个问题需要处理' not in custom
    assert 'case title, imports, groups' in custom
    assert custom.count('ReferenceScreenshotMenuItem(') == 6
    assert custom.count('ProfileGroupsEmptyIllustration()') == 1
    reorder = block(profiles, 'private struct ProfileReorderSheet:')
    assert 'Button { dismiss() }' in reorder
    assert '.presentationDetents([.fraction(0.5625), .fraction(0.9)])' in reorder
    assert 'onSave(profiles, customs.map(\\.id))' in reorder
    more = (ROOT / 'ConcordiOS/Views/CustomProfileMoreView.swift').read_text()
    method = block(more, 'private func selectExitTarget(')
    assert hashlib.sha256(method.encode()).hexdigest() == 'ae0cae8db73e1ca7f9b17d43d0f4c6323aa23b0c273040bdc3dc8ba6b7dc737f'
    assert 'ReferenceWhitePageBar(title: "更多"' in more
    assert 'chevron.right' not in block(more, 'private func moreRow(')
    print('PASS source: anchored left-icon menu consumers, reference dimensions, real actions, keyboard/dirty/error handling')
    all_views = '\n'.join(path.read_text() for path in (ROOT / 'ConcordiOS/Views').glob('*.swift'))
    import re
    for name in ('ReferenceScreenshotMenuItem', 'ReferenceScreenshotMenu', 'ReferenceWhitePageBar'):
        declarations = re.findall(r'\bstruct\s+' + name + r'(?=[\s:<{])', all_views)
        assert len(declarations) == 1, f'{name}: require exactly one real declaration, got {len(declarations)}'
    menu = block(profiles, 'struct ReferenceScreenshotMenu:')
    assert 'HStack(spacing: 12)' in menu
    assert menu.index('Image(systemName: item.systemImage)') < menu.index('Text(item.title)')
    assert '.disabled(!item.isEnabled)' in menu and 'Button(action: item.action)' in menu
    # Legacy content consumers retain width 168; calibrated root uses 169 above.
    assert 'minHeight: 47' in menu and 'var width: CGFloat = 168' in menu
    assert 'item.dividerBefore' in menu and 'ConcordTheme.cardBackground' in menu
    assert 'Menu {' not in menu
    print('PASS source: all 3 shared component types exist exactly once; real menu actions, left icons, divider and disabled state')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-only', action='store_true')
    args = parser.parse_args()
    if not args.source_only and not shutil.which('swiftc'):
        parser.exit(2, 'FAIL: swiftc unavailable. Default mode cannot pass without Swift compilation. Use --source-only explicitly for limited structural/SHA checks.\n')
    source_checks()
    if args.source_only:
        print('LIMITATION: SOURCE-ONLY; no Swift compilation/type checking, simulator, runtime import, keyboard, drag/reorder, device crash or pixel verification')
    else:
        legacy['swift_tests']()
        print('LIMITATION: extracted production Swift compiled; SwiftUI app build/render/device behavior still NOT verified')


if __name__ == '__main__':
    main()
