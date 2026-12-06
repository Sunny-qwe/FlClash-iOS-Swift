#!/usr/bin/env python3
"""DNS profile/global contracts. Default: extract real production Swift and run it
with macOS swiftc + SwiftUI. --source-only is wiring/byte-protection ONLY: no
Swift typecheck, state execution, persistence, apply, keyboard or visual QA.
The Swift harness uses in-memory persistence sinks, not the live VPN/stores.
"""
import argparse
import hashlib
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]


def read(path):
    return (ROOT / path).read_text()


def block(text, signature):
    """Extract a real Swift block, ignoring braces in strings and comments."""
    assert text.count(signature) == 1, signature
    start = text.index(signature)
    brace = text.index('{', start)
    tokens = re.finditer(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|[{}]', text[brace:])
    depth = 0
    for token in tokens:
        if token.group() == '{':
            depth += 1
        elif token.group() == '}':
            depth -= 1
            if depth == 0:
                return text[start:brace + token.end()]
    raise AssertionError('unterminated Swift block: ' + signature)


def sha(text):
    return hashlib.sha256(text.encode()).hexdigest()


def protected_regions(custom, global_page, model, custom_store, override_store, more, profile):
    """Frozen business source, not an exemption of the old broad hash test."""
    top = block(custom, 'struct CustomProfileDnsView: View')
    editor = block(custom, 'struct CustomProfileOverrideListView: View')
    return {
        'profile_bindings': block(top, 'private var stringKeys:'),
        'profile_load_save': top[top.index('        .onAppear {'):],
        'dns_fields_metadata': block(custom, 'enum CustomProfileDnsFields'),
        'dns_import': block(custom, 'enum CustomProfileDnsImport'),
        'field_types_values': custom.split('enum CustomOverrideFieldKind', 1)[1].split('/// One section\'s override list', 1)[0],
        'row_editing_yaml_flatten': editor[editor.index('    @ViewBuilder\n    private func fieldRow'):],
        'text_options_rows': custom.split('// MARK: - Override editor sub-views', 1)[1].split('/// DNS-only add panel:', 1)[0],
        'enabled_fields': block(editor, 'private var enabledFields:'),
        'remaining_fields': block(editor, 'private var remainingFields:'),
        # The original closure moved into else; normalize leading indent only.
        'standard_selection': '\n'.join(line.lstrip() for line in block(editor, 'CustomOverrideAddSheet(remaining: remainingFields)').splitlines()),
        'standard_list': block(block(editor, 'private var standardList:'), 'List {'),
        'standard_add_sheet': block(custom, 'private struct CustomOverrideAddSheet: View'),
        'yaml_list_map_sniff_editors': custom.split('/// Quick edit: YAML text', 1)[1],
        'dns_model': block(model, 'enum CustomProfileDnsKey:') + block(model, 'struct CustomProfileDnsFallbackFilter:') + block(model, 'struct CustomProfileDns:'),
        'setDns_and_scope': block(custom_store, 'func setDns(') + block(custom_store, 'func profile(id:') + block(custom_store, 'func updateProfile('),
        'all_original_override_specs': block(override_store, 'static func specs(for section:'),
        'global_allowed_keys': override_store.split('static let dnsGlobalKeys:', 1)[1].split(']', 1)[0],
        'global_presentation': block(global_page, 'enum DnsOverridePresentation'),
        'global_add_sheet': block(global_page, 'private struct DnsOverrideAddSheet: View'),
        'global_body_apply': block(block(global_page, 'struct DnsSettingsView: View'), 'var body: some View'),
        'global_legacy_rows': block(global_page, 'private var enabledCategories:') + block(global_page, 'private var overrideList:'),
        'ntp_sniffer': more,
        'profile_apply_timing': block(profile, '.onDisappear {\n            // Autosave'),
    }


# Filled once from the exact delivered 73df082 snapshot (local baseline
# bcbc9fd), never from the modified working tree or a dynamic git HEAD.
FROZEN = {
    'profile_bindings': '73d41dbb8464d78ac1393f821b350855cef0a0478db8da9a79ae82c8be9cfa3e',
    'profile_load_save': '287a357d78ca24a1681218ed3a8cbda9eb5cb79cf6bd3050280d48f0fefe47c3',
    'dns_fields_metadata': '71224e9b0697b21a5146b99188ab973cde06c3be58387f043e1bfe9793fabe74',
    'dns_import': '14b7440e6727546d3fd8c5a527e29408e0a99e680548ad719ae595328a046230',
    'field_types_values': 'e04cb5c8b241687cbef8e4d50462a7e6ea7e209b23398729ee6d1534579dda02',
    'row_editing_yaml_flatten': '08612c819cab60bfc281b1cf0da20015400be535b5106e56c977420b9b725b39',
    'text_options_rows': 'df01cbf290754f9e9a03e99b5e154969bc04be16e54a9d4a07d24c1f45e6115b',
    'enabled_fields': '3a209aaa13d28473da55e0d8973f934234f67df76d77fd8b365bc583e49c4d28',
    'remaining_fields': '93bef4aa99e248c9674257b8f788eb742e4a77f774949f67ed26ae86d403fa94',
    'standard_selection': '7f422e7afbff18da078ccdd66e7abe6e1ac6f01217c7bb8906d366186cac02cc',
    'standard_list': '3e5753edbca40e20ed907d87b0342e70bf465ef7867f37108e11dd9ab1dce521',
    'standard_add_sheet': '585103bbf5e9f3150dad23c08499c014d7ffb9d302bc1a82da4ff60aa7391c82',
    'yaml_list_map_sniff_editors': 'cf525ff264a8ad2a340bf37619a38738ed3a58ab2c2416e582bb339634fbea53',
    'dns_model': 'c0aa76b75742a92dc79a06a685aeb17f42b09cf9bf562fc918ee1b24d2079dc5',
    'setDns_and_scope': '0f2a22857a4813d551a76a2d343a173bc1108afffc03363fdad449ea137a74ff',
    'all_original_override_specs': 'eabb9da09353de2b0c9738ab02111c9f848f1ccc63e8680cb546de26eb54bee2',
    'global_allowed_keys': '5012b7d2acdd735ba44b77788c805e3e505143819a57cf95a8ec7ff6b7234c90',
    'global_presentation': 'ecb3fc785af756b3e11f20eb246cff9d66a74bbb471f2f61ac0711384caa90a6',
    'global_add_sheet': 'befb87038205f585412bc181098aac9e7c871609c6411e249b962f635017df1d',
    'global_body_apply': '24dab14c651e90bb10a27e92d6c457d3f423d91bca68cd3c9f7a3be126b4cfe5',
    'global_legacy_rows': 'e94f1bc7d5806191ebdc227dfb523ea632e91cd450ee0761f926f70c9149efa4',
    'ntp_sniffer': 'f7498fb502a378682b51773b05bf9caa9cdef3c13f5aff325077548257f0b1e1',
    'profile_apply_timing': 'e33aa40fa8bc16f82c609ecde425ab69b7cb88ad2eac67f715573ad2bea777fe',
}


def source_checks(custom, page, model, custom_store, override_store, more, profile):
    # Restore only fixed reviewed bar metadata for historical business hashes.
    # Live UI contracts and runtime Swift below still read the real page.
    from advanced_page_chrome_guards import reverse_reviewed_page_chrome
    global_page_for_hash = reverse_reviewed_page_chrome('ConcordiOS/Views/DnsSettingsView.swift', page)
    from all_pages_business_guard import reverse_all_page_navigation
    custom_for_hash = reverse_all_page_navigation('ConcordiOS/Views/CustomProfileDnsView.swift', custom)
    more_for_hash = reverse_all_page_navigation('ConcordiOS/Views/CustomProfileMoreView.swift', more)
    regions = protected_regions(custom_for_hash, global_page_for_hash, model, custom_store, override_store, more_for_hash, profile)
    assert set(regions) == set(FROZEN)
    for name, text in regions.items():
        assert sha(text) == FROZEN[name], 'pre-existing business source changed: ' + name
    top = block(custom, 'struct CustomProfileDnsView: View')
    editor = block(custom, 'struct CustomProfileOverrideListView: View')
    dns_page = block(editor, 'private var dnsPage:')
    policy = block(custom, 'enum CustomProfileDnsPresentation')
    sheet = block(custom, 'private struct CustomProfileDnsAddSheet: View')
    assert 'presentation: .dns' in top and 'title == "DNS"' not in custom
    assert 'var presentation: CustomOverrideListPresentation = .standard' in editor
    assert 'if presentation == .dns' in editor and 'if presentation == .standard' in editor
    assert 'presentation:' not in more  # NTP/sniffer keep the default policy.
    assert 'DnsSettingsView(' not in custom and 'scope: nil' not in custom
    assert 'store.setDns(newValue, keys: keys, in: profile)' in top
    assert 'store.setDns(dns, keys: newValue, in: profile)' in top
    assert 'CustomProfileDnsView(profileID: profile.id)' in profile
    assert 'case .customProfile(let id, let isNew):' in read('ConcordiOS/Views/ProfilesView.swift')
    assert 'CustomProfileView(profileID: id, isNew: isNew)' in read('ConcordiOS/Views/ProfilesView.swift')
    assert 'case .advancedDns: DnsSettingsView()' in read('ConcordiOS/Views/ToolsView.swift')
    assert 'navigate(.advancedDns)' in read('ConcordiOS/Views/AdvancedConfigView.swift')
    assert 'DnsEmptyState(title:' in dns_page and 'DnsEmptyState(title:' in page
    assert 'List {' not in dns_page and 'square.stack' not in dns_page
    assert 'dnsAddButton' in dns_page and 'dnsList' in dns_page
    assert '.scrollContentBackground(.hidden)' in block(editor, 'private var dnsList:')
    assert block(editor, 'private var dnsList:').count('.listRowBackground(Color.clear)') == 2
    assert 'showQuickEdit = true' in editor and 'square.and.pencil' in editor
    assert 'CustomOverrideQuickEditSheet(title: title, keys: $keys, fields: fields)' in editor
    assert editor.count('.sheet(isPresented: $showAddSheet)') == 1
    assert 'CustomProfileDnsPresentation.select(field, from: fields, keys: &keys)' in editor
    assert 'remaining.count == 1' in policy and 'dnsGlobalKeys' not in policy
    assert not re.search(r'Store|applyOverrides|UserDefaults|onAppear|onChange', policy)
    for signature in ['static func matches(', 'static func availableFields(']:
        assert 'wrappedValue' not in block(policy, signature)
    assert '.accessibilityIdentifier("dns.emptyIllustration")' in page
    assert '.accessibilityIdentifier("dns.shared.addButton")' in page
    assert 'DockedSearchBar(text: $searchText)' in sheet
    assert '.safeAreaInset(edge: .bottom, spacing: 0)' in sheet
    assert 'ContentUnavailableView.search(text: searchText)' in sheet
    assert sheet.count('onSelect(field)') == 1 and 'Button {\n                                    onSelect(field)' in sheet
    assert not re.search(r'onAppear|onChange|setDns|addKey|applyOverrides|keys\.insert|value\.wrappedValue\s*=', sheet)
    for signature in ['struct DnsEmptyState<', 'struct DnsAddButton:', 'struct DnsEmptyIllustration:']:
        shared = block(page, signature)
        assert not re.search(r'Store|scope|onAppear|onChange|applyOverrides|setDns', shared)
    assert block(page, 'struct DnsEmptyIllustration:').count('                serverUnit') == 2
    assert len(re.findall(r'^    case \w+ = ', block(model, 'enum CustomProfileDnsKey:'), re.M)) == 31
    assert 'enabledKeys.subtracting(knownKeys).sorted()' in page
    assert 'OverrideKeyRow(section: .dns, scope: .constant(nil), spec: spec)' in page
    print('PASS: SOURCE-ONLY wiring, explicit DNS policy, 31/15 scopes, shared empty state, bottom search, YAML reachability and frozen business bytes')


def build_swift(custom, page, model, custom_store, override_store, profile):
    """Copy real algorithms verbatim; only IO/ObservableObject hosts are stubs."""
    client = read('ConcordiOS/Models/ConcordClient.swift')
    swift = 'import Foundation\nimport SwiftUI\nimport Combine\n'
    for text, signatures in [
        (client, ['enum JSONValue: Codable, Equatable']),
        (profile, ['extension JSONValue {']),
        (override_store, ['enum OverrideSection:', 'enum OverrideFieldKind', 'struct OverrideKeySpec']),
        (model, ['enum CustomProfileYamlValue', 'struct CustomProfileSniffProtocol:',
                 'enum CustomProfileDnsKey:', 'struct CustomProfileDnsFallbackFilter:', 'struct CustomProfileDns:']),
        (custom, ['enum CustomOverrideFieldKind', 'enum CustomOverrideValue:', 'struct CustomOverrideField:',
                  'enum CustomProfileDnsFields', 'enum CustomProfileDnsPresentation']),
    ]:
        for signature in signatures:
            swift += block(text, signature) + '\n'
    start = override_store.index('static let dnsGlobalKeys:')
    end = override_store.index(']', start) + 1
    swift += '''
final class OverrideStore: ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    var global: [String: [String: JSONValue]] = [:]
    var profiles: [String: [String: [String: JSONValue]]] = [:]
    var saveCount = 0
    func save() { saveCount += 1 } // In-memory persistence sink; no real IO/apply.
'''
    swift += override_store[start:end] + '\n'
    for signature in ['static func specs(for section:', 'func state(scope:', 'func setValue(scope:',
                      'func addKey(scope:', 'func removeKey(scope:']:
        swift += block(override_store, signature) + '\n'
    swift += '}\n' + block(page, 'enum DnsOverridePresentation') + '\n'
    swift += '''
// Minimal identity/section host, not a replacement profile serialization test.
struct CustomProfile {
    struct Overrides {
        var dns = CustomProfileDns()
        var dnsKeys: Set<CustomProfileDnsKey> = []
    }
    var id = UUID()
    var updatedAt = Date()
    var overrides = Overrides()
}
final class CustomProfileStore {
    var profiles: [CustomProfile]
    var saveCount = 0
    init(profiles: [CustomProfile]) { self.profiles = profiles }
    func save() { saveCount += 1 } // Replaces only disk IO, never the algorithms.
'''
    for signature in ['func profile(id:', 'func updateProfile(', 'func setDns(']:
        swift += block(custom_store, signature) + '\n'
    swift += '}\n'
    editor = block(custom, 'struct CustomProfileOverrideListView: View')
    swift += 'enum CustomProfileOverrideListView {\n' + block(editor, 'static func flatten(') + '\n}\n'
    swift += block(custom, 'extension CustomProfileOverrideListView {') + '\n'
    swift += block(custom, 'enum CustomProfileDnsImport') + '\n'
    return swift + SWIFT_TESTS


SWIFT_TESTS = r'''
@main struct Tests {
    @MainActor static func main() {
        let original = OverrideStore.specs(for: .dns)
        let display = DnsOverridePresentation.specs
        precondition(original.count == 31 && display.count == 31)
        for (a, b) in zip(original, display) {
            precondition(a.key == b.key && a.kind == b.kind && a.defaultValue == b.defaultValue)
            precondition(a.options == b.options && a.optionLabels == b.optionLabels)
            precondition(a.min == b.min && a.max == b.max)
        }
        var a = CustomProfileDns()
        let b = CustomProfileDns(listen: "B:5353", useHosts: false)
        let bSnapshot = b
        var fieldWrites = 0
        let binding = Binding<CustomProfileDns>(get: { a }, set: { a = $0; fieldWrites += 1 })
        let fields = CustomProfileDnsFields.fields(dns: binding)
        let ordered = fields.map(\.key)
        precondition(ordered == original.map(\.key))
        precondition(Set(ordered) == Set(CustomProfileDnsKey.allCases.map(\.rawValue)))
        for (field, spec) in zip(fields, original) {
            precondition(field.label == spec.label && field.description == spec.description)
            precondition(field.options == spec.options)
            precondition(field.defaultValue == CustomOverrideValue.fromJSON(spec.defaultValue, kind: field.kind))
            switch (field.kind, spec.kind) {
            case (.bool, .toggle), (.int, .number), (.text, .text), (.options, .options),
                 (.stringList, .stringList), (.stringMap, .stringMap): break
            default: preconditionFailure("profile field kind changed: \(field.key)")
            }
        }
        let store = OverrideStore()
        store.global = ["dns": ["nameserver": .array([.string("global-sentinel")]), "enable": .bool(true)]]
        let globalBefore = store.global
        let savedA = CustomProfile()
        var savedB = CustomProfile()
        savedB.overrides.dns = b
        savedB.overrides.dnsKeys = [.listen, .useHosts]
        let profileStore = CustomProfileStore(profiles: [savedA, savedB])
        var keys: Set<String> = []
        // Opening, filtering (including empty/zero results) and cancelling have
        // no selection callback. Execute the very rules used by the add panel.
        for query in ["", "  \n", "FAKE-IP-RANGE6", "IPv6 超时", "不匹配任何字段"] {
            _ = CustomProfileDnsPresentation.availableFields(fields, excluding: keys, query: query)
        }
        precondition(fieldWrites == 0 && keys.isEmpty && a == CustomProfileDns())
        precondition(profileStore.saveCount == 0 && store.saveCount == 0 && store.global == globalBefore)
        let query: (String) -> [CustomOverrideField] = {
            CustomProfileDnsPresentation.availableFields(fields, excluding: keys, query: $0)
        }
        precondition(query("  \n").map(\.key) == ordered)
        precondition(query("FAKE-IP-RANGE6").map(\.key) == ["fake-ip-range6"])
        precondition(query("IPv6 超时").map(\.key) == ["ipv6-timeout"])
        precondition(query("不匹配任何字段").isEmpty)
        // One search result is NOT the last remaining key (31 remain).
        precondition(!CustomProfileDnsPresentation.select(query("FAKE-IP-RANGE6")[0], from: fields, keys: &keys))
        precondition(query("FAKE-IP-RANGE6").isEmpty && fieldWrites == 1)
        for field in fields where !keys.contains(field.key) {
            let count = keys.count
            let close = CustomProfileDnsPresentation.select(field, from: fields, keys: &keys)
            precondition(close == (count == 30))
            precondition(keys.count == count + 1 && field.value.wrappedValue == field.defaultValue)
        }
        precondition(keys.count == 31 && query("").isEmpty && fieldWrites == 31)
        let hosts = fields.first { $0.key == "use-hosts" }!
        hosts.value.wrappedValue = .bool(false)
        let writesBeforeDuplicate = fieldWrites
        precondition(!CustomProfileDnsPresentation.select(hosts, from: fields, keys: &keys))
        precondition(fieldWrites == writesBeforeDuplicate && a.useHosts == false)
        var unknown = hosts
        unknown.key = "not-a-dns-key"
        precondition(!CustomProfileDnsPresentation.select(unknown, from: fields, keys: &keys))
        precondition(fieldWrites == writesBeforeDuplicate)
        keys.remove(hosts.key)
        precondition(query("").map(\.key) == [hosts.key])
        precondition(CustomProfileDnsPresentation.select(hosts, from: fields, keys: &keys))
        precondition(a.useHosts == true) // Re-add uses the existing true default.
        let dnsKeys = Set(keys.compactMap(CustomProfileDnsKey.init(rawValue:)))
        profileStore.setDns(a, keys: dnsKeys, in: savedA)
        precondition(profileStore.profile(id: savedA.id)!.overrides.dns == a)
        precondition(profileStore.profile(id: savedA.id)!.overrides.dnsKeys == dnsKeys)
        precondition(profileStore.profile(id: savedB.id)!.overrides.dns == bSnapshot)
        precondition(profileStore.profile(id: savedB.id)!.overrides.dnsKeys == [.listen, .useHosts])
        precondition(b == bSnapshot && store.global == globalBefore && store.profiles.isEmpty)
        precondition(profileStore.saveCount == 1 && store.saveCount == 0)
        profileStore.setDns(a, keys: [], in: savedA)
        precondition(profileStore.profile(id: savedA.id)!.overrides.dns.yamlPairs(for: []).isEmpty)
        precondition(profileStore.profile(id: savedB.id)!.overrides.dns == bSnapshot)
        keys.removeAll()
        precondition(query("").map(\.key) == ordered)
'''
SWIFT_TESTS += r'''
        let globalCandidates = DnsOverridePresentation.availableSpecs(excluding: [])
        precondition(globalCandidates.count == 15)
        precondition(Set(globalCandidates.map(\.key)) == OverrideStore.dnsGlobalKeys)
        precondition(DnsOverridePresentation.categories.map { $0.keys.count } == [8, 2, 5])
        precondition(!globalCandidates.contains { $0.key == "enable" })
        precondition(display.contains { $0.key == "enable" })
        precondition(store.state(scope: nil, section: .dns)["enable"] == .bool(true))
        let profileBeforeGlobalEdit = profileStore.profile(id: savedA.id)!.overrides.dns
        store.addKey(scope: nil, section: .dns, key: "use-hosts")
        precondition(store.state(scope: nil, section: .dns)["use-hosts"] == .bool(true))
        precondition(store.state(scope: nil, section: .dns)["enable"] == .bool(true))
        precondition(profileStore.profile(id: savedA.id)!.overrides.dns == profileBeforeGlobalEdit)
        precondition(profileStore.profile(id: savedB.id)!.overrides.dns == bSnapshot)
        precondition(profileStore.saveCount == 2 && store.saveCount == 1)
        store.removeKey(scope: nil, section: .dns, key: "enable")
        precondition(store.state(scope: nil, section: .dns)["enable"] == nil)
        precondition(!DnsOverridePresentation.availableSpecs(excluding: []).contains { $0.key == "enable" })
        let flat = CustomProfileOverrideListView.flatten(["fallback-filter": .object(["geoip": .bool(false)])])
        precondition(flat == ["fallback-filter.geoip": .bool(false)])
        let yaml = CustomProfileOverrideListView.nestYAML(pairs: [("fallback-filter.geoip", .bool(false))])
        precondition(yaml == "fallback-filter:\n  geoip: false\n")
        precondition(CustomOverrideValue.fromJSON(.object([:]), kind: .bool) == nil)
        precondition(CustomOverrideValue.fromJSON(.array([]), kind: .int) == nil)
        var importDns = bSnapshot
        var importKeys: Set<CustomProfileDnsKey> = [.listen, .useHosts]
        CustomProfileDnsImport.apply(json: .object(["not-known": .string("x"), "ipv6": .object([:])]),
                                     to: &importDns, keys: &importKeys)
        precondition(importDns == bSnapshot && importKeys == [.listen, .useHosts])
        let off = CustomProfileDns(useHosts: false)
        let offYaml = CustomProfileYamlValue.map(off.yamlPairs(for: [.useHosts])).lines(indent: 0)
        precondition(offYaml == ["use-hosts: false"])
        precondition(CustomProfileDns().yamlPairs(for: [.useHosts]).isEmpty)
        print("PASS: extracted production Swift: all 31 metadata/default bindings; search, last-key/duplicate/re-add; A/B/global isolation; no query writes; 15 global adds and legacy removal; YAML nesting and nil/false")
    }
}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-only', action='store_true', help='explicitly limited source/byte checks; no Swift execution')
    args = parser.parse_args()
    paths = ['Views/CustomProfileDnsView.swift', 'Views/DnsSettingsView.swift', 'Models/CustomProfile.swift',
             'Models/CustomProfileStore.swift', 'Models/OverrideStore.swift', 'Views/CustomProfileMoreView.swift',
             'Views/CustomProfileView.swift']
    custom, page, model, custom_store, override_store, more, profile = [read('ConcordiOS/' + path) for path in paths]
    source_checks(custom, page, model, custom_store, override_store, more, profile)
    if args.source_only:
        print('LIMITATION: SOURCE-ONLY; no Swift compilation/execution, persistence/apply, navigation, sheets, keyboard or visual verification')
        return
    if sys.platform != 'darwin' or not shutil.which('swiftc'):
        raise SystemExit('macOS swiftc + SwiftUI required; --source-only is only an explicitly limited local check')
    swift = build_swift(custom, page, model, custom_store, override_store, profile)
    with tempfile.TemporaryDirectory() as temp:
        source = pathlib.Path(temp) / 'DnsProfilePresentationTests.swift'
        binary = pathlib.Path(temp) / 'tests'
        source.write_text(swift)
        subprocess.run(['swiftc', '-parse-as-library', str(source), '-o', str(binary)], check=True, timeout=180)
        subprocess.run([str(binary)], check=True, timeout=60)
    print('LIMITATION: in-memory IO hosts only; no real persistence, VPN apply, SwiftUI navigation/sheets, keyboard or device visual verification')


if __name__ == '__main__':
    main()
