#!/usr/bin/env python3
"""Profiles video regression. Default compiles extracted PRODUCTION Swift.
--source-only performs structural checks only, never a compile/UI claim.
Does not open the app, use a VPN, access subscriptions, or mutate user data.
"""
from pathlib import Path
import argparse
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
VIEWS = ROOT / 'ConcordiOS/Views'
profiles = (VIEWS / 'ProfilesView.swift').read_text()
custom = (VIEWS / 'CustomProfileView.swift').read_text()
scan = (VIEWS / 'ScanImportView.swift').read_text()
form = (VIEWS / 'UnifiedImportView.swift').read_text()
edit = (VIEWS / 'EditProfileView.swift').read_text()
store = (ROOT / 'ConcordiOS/Models/ProfileStore.swift').read_text()
imports = (ROOT / 'ConcordiOS/Models/UnifiedImport.swift').read_text()


def block(text, marker):
    """Extract an actual Swift brace block, ignoring comments/string literals."""
    start = text.index(marker)
    i = text.index('{', start)
    depth = 0
    state = 'code'
    comments = 0
    while i < len(text):
        c, n = text[i], text[i + 1:i + 2]
        if state == 'line':
            if c == '\n': state = 'code'
        elif state == 'comment':
            if c + n == '/*': comments += 1; i += 1
            elif c + n == '*/':
                comments -= 1; i += 1
                if comments == 0: state = 'code'
        elif state == 'string':
            if c == '\\': i += 1
            elif c == '"': state = 'code'
        elif c + n == '//': state = 'line'; i += 1
        elif c + n == '/*': state = 'comment'; comments = 1; i += 1
        elif c == '"': state = 'string'
        else:
            depth += (c == '{') - (c == '}')
            if depth == 0: return text[start:i + 1]
        i += 1
    raise AssertionError('Unclosed Swift block: ' + marker)


def source_checks():
    assert 'var navPath = NavigationPath()' in profiles
    assert 'navPath.append(.' not in profiles
    assert 'ownsNavigationStack: false' in profiles
    assert 'if ownsNavigationStack { NavigationStack { scannerContent } }' in scan
    assert 'pendingScannedText = text' in profiles
    assert 'if count == 0, let text = pendingScannedText' in profiles
    assert '.sheet(item: $reorderDraft)' in profiles
    assert '_profiles = State(initialValue: draft.profiles)' in profiles
    assert '.sheet(isPresented: $showReorder)' not in profiles
    assert 'ProfileOrdering.reconciledIDs' in block(store, 'func reorderProfiles(')
    assert 'current.first { $0.id == id }' in block(store, 'func reorderProfiles(')
    disappear = block(custom, '.onDisappear')
    assert 'deleteCustomProfile(' not in disappear
    assert 'deleteCustomProfile(' in block(custom, 'private func handleBack()')
    untouched = block(custom, 'private var isUntouched:')
    for field in ('proxyProviders', 'ruleProviders', 'exitTargets'):
        assert 'profile.' + field + '.isEmpty' in untouched
    assert '.fileImporter(' not in custom
    assert 'customProfileImportTypes' not in custom
    assert 'FileImportPresenter.shared.present' in custom
    assert 'let accessing = url.startAccessingSecurityScopedResource()' in custom
    assert 'if accessing { url.stopAccessingSecurityScopedResource() }' in custom
    assert 'ProfileImportValidation.isHTTPURL(trimmed)' in custom
    assert '200...299' in custom
    assert custom.count('ProfileGroupsEmptyIllustration()') == 1
    assert custom.count('private struct ProfileGroupsEmptyIllustration: View') == 1
    illustration = block(custom, 'private struct ProfileGroupsEmptyIllustration: View')
    assert 'var body: some View' in illustration
    assert '.accessibilityHidden(true)' in illustration
    assert 'Text("策略组为空")' in custom
    assert '.focused($linkFocused)' in form
    assert 'ageRevealed.toggle()' in form
    assert 'submitError = "链接不能为空"' in form
    assert '.disabled(!canImport)' not in form
    for wire in ('await importer.importText(', 'single: !isBatch', 'duplicateProfile', 'importer.activatedName != nil'):
        assert wire in form, wire
    for wire in ('await save()', 'updateProfileFile(', 'updateProfileMeta(', 'await applyIfActive()', 'showDiscardAlert = true'):
        assert wire in edit, wire
    for wire in ('profileStore.activate(profile)', 'profileStore.deleteProfile(profile)', 'await profileStore.update(profile)', 'profileStore.exportFileURL(for: profile)'):
        assert wire in profiles, wire
    print('PASS source: data-driven reorder, navigation handoff, no child-push deletion, real import/edit/update/export wiring')


def swift_tests():
    compiler = shutil.which('swiftc')
    if not compiler:
        raise SystemExit('swiftc required for production Swift tests; --source-only is NON-COMPILING and limited')
    # These exact production declarations/method bodies are compiled, not
    # Python rewrites. Foundation helpers have no App Group/UI/network access.
    declarations = [block(store, 'enum ProfileOrdering {'), block(store, 'enum ProfileImportValidation {'),
                    block(profiles, 'enum ProfileNavDestination:'), block(imports, 'enum ImportKind:'),
                    block(imports, 'enum ImportLineKind {')]
    methods = ['static let nodeSchemes =', 'static func kind(of ', 'static func looksLikeYamlDocument(',
               'static func looksLikeYamlLine(', 'static func singleItemKind(', 'static func nonEmptyLines(']
    first = imports.index(methods[0]); end = imports.index('\n\n', first)
    classifier = imports[first:end] + '\n' + '\n'.join(block(imports, m) for m in methods[1:])
    swift = 'import Foundation\n' + '\n'.join(declarations) + '\nenum ProductionClassifier {\n' + classifier + '\n}\n' + r'''
@main struct Tests {
    static func main() {
        let a = UUID(), b = UUID(), c = UUID(), deleted = UUID()
        precondition(ProfileOrdering.reconciledIDs(requested: [b, deleted, b, a], existing: [a,b,c]) == [b,a,c])
        precondition(ProfileOrdering.reconciledIDs(requested: [], existing: [a,b,a]) == [a,b])
        precondition(ProfileOrdering.reconciledIDs(requested: [a], existing: []) == [])
        for value in ["https://example.invalid/sub", " HTTP://example.com/sub?token=test ", "https://example.invalid:443/sub"] {
            precondition(ProfileImportValidation.isHTTPURL(value), value)
        }
        for value in ["", "https://", "httpx://example.invalid", "file:///tmp/config.yaml", "https://bad host/sub", "example.invalid/sub"] {
            precondition(!ProfileImportValidation.isHTTPURL(value), value)
        }
        precondition(ProductionClassifier.kind(of: "HTTPS://example.invalid/sub") == .subscription)
        precondition(ProductionClassifier.kind(of: "vless://example.invalid") == .nodeLink)
        precondition(ProductionClassifier.kind(of: "junk") == .unknown)
        precondition(ProductionClassifier.looksLikeYamlDocument("rules:\n - MATCH,DIRECT"))
        precondition(!ProductionClassifier.looksLikeYamlDocument("https://example.invalid/sub"))
        precondition(ProductionClassifier.singleItemKind("proxies: []") == .yaml)
        precondition(ProductionClassifier.singleItemKind("\nhttps://example.invalid/sub\n") == .subscription)
        precondition(ProductionClassifier.nonEmptyLines(" \n a \n\n b\n") == ["a", "b"])
        precondition(ProfileNavDestination.customProfile(a, true) != .customProfile(a, false))
        print("PASS production Swift: live-ID reorder, URL validation, navigation identities, actual import classification")
    }
}
'''
    with tempfile.TemporaryDirectory() as temp:
        src = Path(temp) / 'ProfilesTests.swift'
        binary = Path(temp) / 'profiles-tests'
        src.write_text(swift)
        subprocess.run([compiler, '-parse-as-library', str(src), '-o', str(binary)], check=True)
        subprocess.run([str(binary)], check=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-only', action='store_true')
    args = parser.parse_args()
    source_checks()
    if args.source_only:
        print('LIMITATION: structural source checks only; no Swift compilation, iOS rendering, device crash reproduction or pixel QA')
    else:
        swift_tests()
