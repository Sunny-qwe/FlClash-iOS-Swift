#!/usr/bin/env python3
"""Configuration-only rules/providers repair contracts, baseline bcbc9fd
(exact 73df082 snapshot). --source-only checks frozen bytes and UI wiring only.
Default compiles/runs ACTUAL extracted production Foundation algorithms, not
Python equivalents. SwiftUI display still requires the complete iOS target,
ProfilesView reference components, DesignSystem and Apple SDK; no render claim.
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
RULES = 'ConcordiOS/Views/CustomRulesView.swift'
PROVIDERS = 'ConcordiOS/Views/CustomProvidersView.swift'
MODEL = 'ConcordiOS/Models/CustomProfile.swift'
STORE = 'ConcordiOS/Models/CustomProfileStore.swift'
PRESETS = 'ConcordiOS/Models/AddedRulesStore.swift'


def read(path):
    return (ROOT / path).read_text()


def block(text, signature):
    assert text.count(signature) == 1, ('ambiguous block', signature)
    start = text.index(signature)
    brace = text.index('{', start)
    depth = 0
    for token in re.finditer(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|[{}]', text[brace:]):
        if token.group() == '{':
            depth += 1
        elif token.group() == '}':
            depth -= 1
            if depth == 0:
                return text[start:brace + token.end()]
    raise AssertionError('unterminated: ' + signature)


def regions(rules, providers, model, store, presets, profile):
    top = block(rules, 'struct CustomRulesView: View')
    form = block(rules, 'struct CustomRuleFormView: View')
    ptop = block(providers, 'struct CustomProvidersView: View')
    result = {}
    for signature in ['private var profile:', 'private var rules:', 'private var filteredRules:',
                      'private func issues(', 'private func ruleRow(', 'private func duplicate(',
                      'private func duplicateSelected(', 'private func deleteSelected(']:
        result['rules:' + signature] = block(top, signature)
    # Retain the original List/store-operation hash. Only the separately
    # verified UI safety gate for filtered indices is reversed before hashing.
    rule_list = block(block(top, 'var body: some View'), 'List {')
    for changed, original in [
        ('guard isRuleReorderAllowed, let profile else { return }', 'guard let profile else { return }'),
        ('\n                    .moveDisabled(!isRuleReorderAllowed)', '')
    ]:
        assert rule_list.count(changed) == 1, 'filtered reorder safety gate drifted'
        rule_list = rule_list.replace(changed, original, 1)
    result['rules:list_move'] = rule_list
    body = block(top, 'var body: some View')
    result['rules:sheets_alerts_presets'] = body[body.index('.sheet(isPresented: $showAddRule)'):]
    for signature in ['init(profileID:', 'private var profile:', 'private var basicTargets:',
                      'private var groupTargets:', 'private var localTargets:',
                      'private var targetInvalid:', 'private var providerInvalid:', 'private func save(']:
        result['rule_form:' + signature] = block(form, signature)
    # ONLY visible labels normalize; all field conditions/bindings remain frozen.
    result['rule_form:fields'] = block(form, 'Form {').replace('Section("基础信息")', 'Section("基本信息")')
    result['rule_form:type_row'] = block(form, 'private var typeRow:').replace('Text("代理类型")', 'Text("类型")')
    for signature in ['private var contentRow:', 'private var providerRow:', 'private var targetRow:',
                      '.alert("删除规则"', '.sheet(isPresented: $showTypePicker)',
                      '.sheet(isPresented: $showTargetPicker)', '.sheet(isPresented: $showProviderPicker)']:
        result['rule_form:' + signature] = block(form, signature)
    for signature in ['private struct CustomRuleTypePickerSheet:', 'private struct CustomRuleTargetPickerSheet:',
                      'private struct CustomRuleProviderPickerSheet:', 'private struct CustomRulesQuickEditSheet:']:
        result[signature] = block(rules, signature)
    for signature in ['private var profile:', 'private var definedProxyProviders:', 'private var definedRuleProviders:',
                      'private var missingProxyNames:', 'private var missingRuleNames:', 'private var isEmpty:']:
        result['providers:' + signature] = block(ptop, signature)
    pbody = block(ptop, 'var body: some View')
    result['providers:list_delete'] = block(pbody, 'List {')
    result['providers:alerts_sheet'] = pbody[pbody.index('.alert("提供方不存在"'):]
    # Covers source-summary, missing rows, complete CRUD, validation, HTTP/file,
    # links/fallbacks, rule behavior/format, all ten options/reset/clear/save.
    result['providers:all_original_business_tail'] = providers.split('    /// Where a provider is referenced,', 1)[1]
    result['model:whole'] = model
    result['store:whole'] = store
    result['presets:whole'] = presets
    result['profile:autosave_live_apply'] = block(profile, '.onDisappear {\n            // Autosave')
    return result


# Literal SHA-256 generated ONLY using git show bcbc9fd:<path>, never updated
# from repaired source and never accepted dynamically from HEAD at test time.
FROZEN = {
    'rules:private var profile:': 'c4a96ee8e3a2fdb22effd275af59309537b09bd85d30b42cfdc404f36f9eba49',
    'rules:private var rules:': '6ed5e6d1b9f3864f779b8004ff37e25a16fcc570fb9af41a4561c7ebf856f1d5',
    'rules:private var filteredRules:': '82dfb859d8d2df62c6b53f6b6010704dbc667d9bd8f4fad63747fb6393873197',
    'rules:private func issues(': '5f17cd1663b6e5335c3a47d6ed4d8f26937a3908841cb8c17be74296a6d796dd',
    'rules:private func ruleRow(': 'd65d61975a1eda61859f29a1fdc67ce4c211588cce7b5b87ea2c9158401ff03d',
    'rules:private func duplicate(': 'e504f1f65c7b2704be4b9e73ed1a4c7e9764c47219ebcd10e17ed9458e7deaf4',
    'rules:private func duplicateSelected(': 'f01ae5573e9be6a809ef056a6a1b3a17f61914bda10795a431436084de62ed13',
    'rules:private func deleteSelected(': 'b2e8a8f3a6d1d4f409a52d4ede8e2cc4eac8d108b484c4dc329822137518d196',
    'rules:list_move': '70e9e5a67c4a4a9e0436fed67c6897aebcb4cae5848545c7d9ac274cccf90c67',
    'rules:sheets_alerts_presets': 'ad502f3df7917a0cdc427f90fca9986c67b0c4e2b9a73803b238a74bf7cbe5c6',
    'rule_form:init(profileID:': '982c31cdf5fd481ad9d65b0627fa87b963e49392c421f4196544dbfb65fb1b0b',
    'rule_form:private var profile:': 'c4a96ee8e3a2fdb22effd275af59309537b09bd85d30b42cfdc404f36f9eba49',
    'rule_form:private var basicTargets:': '10a5b0d388fba5293e45142e8485dc051898b049c061400bfc36a3c5a633f9a1',
    'rule_form:private var groupTargets:': '7a7bd94ab36e287f9e9a6c255b587bcfc06fb9f398f51eb410c3ecc0f34b8ebb',
    'rule_form:private var localTargets:': '8b6cb93beb553e811faaefd4d2a2cfe9f1a0613cdf445082c07564aab5801d34',
    'rule_form:private var targetInvalid:': 'f11ef78fe3591ddf9bdde9fbd0c187b52edd4436491b3a935bb23bd4d35fca02',
    'rule_form:private var providerInvalid:': 'a3cd527686c0c23d0879470e7aea6bf39fa9504142785b017019b6ba3d9d27ce',
    'rule_form:private func save(': 'b2182ffbf6af0702665d5ef919cdd1c4a0258217d57c2ff42ab64fcf629ecdff',
    'rule_form:fields': 'a1ee1c090739f3cc00229f637d9111eebb0d0ceab07abe8ff0cd2d887cff2794',
    'rule_form:type_row': '5abfa0e93716d763b8f8f9c623539a2e957df3abf03c58ba70fe595e8441533e',
    'rule_form:private var contentRow:': 'cbb1279b8548670ca80485e8a7de53f2161236a81251adc69fbbdacab94dc3bf',
    'rule_form:private var providerRow:': '0ceb8e14425e64e3c404e378ddfb21afb23fcb6d0fd9b6d94a9a70c72026850e',
    'rule_form:private var targetRow:': '2f440f3b28dd373eb7565906edab320af116fc57118df1a393fea37e90e7bd24',
    'rule_form:.alert("删除规则"': 'f57112691bfd8b86e1637f62021906b7901c8adf23b1481524420ab463923f1a',
    'rule_form:.sheet(isPresented: $showTypePicker)': '4aad87eabe72b60b9d4cd33f713cb2474a79d8d69ab668926333889050d11bd1',
    'rule_form:.sheet(isPresented: $showTargetPicker)': '1b7eef85086088a34689f68f3293e622c23b586063334d848d19b8c83c2381dd',
    'rule_form:.sheet(isPresented: $showProviderPicker)': '7102313e293eee99f51736a1cfc4c2333ae6cd28546c318e76f39d15d9f46bdc',
    'private struct CustomRuleTypePickerSheet:': '5161c3d64779ca1796722483bb5f5967ea54be15dae88c0170feab1a8d5fe24f',
    'private struct CustomRuleTargetPickerSheet:': '61f4508f3915e14f8770a279de7e993cabf1538d09459b1329ae6eb616e59826',
    'private struct CustomRuleProviderPickerSheet:': 'a2d94c9d780fb8e28f7885a4b7ff806cffdc0aa40fd65fdccfd1b997713906b0',
    'private struct CustomRulesQuickEditSheet:': '7b14c7db7722778f66479d6e1f6cd5abf4587449e9c8c87b1449038d506dda83',
    'providers:private var profile:': 'c4a96ee8e3a2fdb22effd275af59309537b09bd85d30b42cfdc404f36f9eba49',
    'providers:private var definedProxyProviders:': '1c5268e149ed2cee8aadedb75f71c258e8f2438b13cf5cac3ddd81e2fc7034ad',
    'providers:private var definedRuleProviders:': '68310baaad702ef5d73e8a1a6ffe43786a882d82318672164848ffe3fe5e1061',
    'providers:private var missingProxyNames:': '4c6cd7f8211d0d733b272507e7085aa9f4c1acb62fcb14681215e96b5af9421c',
    'providers:private var missingRuleNames:': '39e307eadf50211aeb44d1b90586e503303813af9d4dcf21989c31beb728d160',
    'providers:private var isEmpty:': '87a5134a64936f2e34b3eeed71b6fb77fca761217e4b3428e8112165bd2a52e4',
    'providers:list_delete': 'd8b8a4da9217713fc3ffb205043eefc85d6425e5fa691adedae7c08f7ca4c609',
    'providers:alerts_sheet': 'a4ae3af31f5873cac78caef61e6f7138e08870f5c3e1e1dbeb31e2b314f2c51a',
    'providers:all_original_business_tail': 'b97c51679c4a487cc9bd26669f406c74e2a3093ebf2e067ec569215a679e34a6',
    'model:whole': '9a7802227028d4aab00dbc4c3b9ceb170702f201f6daa3220e099bf393bf12f5',
    'store:whole': '21452854fd6450ca2e999cb46a33186ec65d567c21d06ff91299899a1a9c66cd',
    'presets:whole': 'cf5f5e29e069f365d88f55509b35286fdd2ae1bbedf41eb313e8e479c2b41fa7',
    'profile:autosave_live_apply': 'e33aa40fa8bc16f82c609ecde425ab69b7cb88ad2eac67f715573ad2bea777fe',
}


def source_checks(rules, providers, model, store, presets, profile):
    actual = regions(rules, providers, model, store, presets, profile)
    assert set(actual) == set(FROZEN), 'protected region set differs'
    for name, text in actual.items():
        digest = hashlib.sha256(text.encode()).hexdigest()
        assert digest == FROZEN[name], 'business bytes differ from bcbc9fd: ' + name
    assert 'CustomRulesView(profileID: profile.id)' in profile
    assert 'CustomProvidersView(profileID: profile.id)' in profile
    rtop = block(rules, 'struct CustomRulesView: View')
    ptop = block(providers, 'struct CustomProvidersView: View')
    for top in [rtop, ptop]:
        body = block(top, 'var body: some View')
        assert '.background(ConcordTheme.pageBackground.ignoresSafeArea())' in body
        assert '.scrollContentBackground(.hidden)' in body
        assert '.toolbar(.hidden, for: .navigationBar)' in body
        assert '.safeAreaInset(edge: .top, spacing: 0)' in body
        assert '.overlayPreferenceValue(CustomProfilePagesMenuAnchorKey.self)' in body
        assert 'ReferenceAnchoredMenuOverlay(' in body
        assert 'Menu {' not in body and 'ToolbarItem(' not in body
        assert 'Color.white' not in top and 'Color(.systemBackground)' not in top
        assert 'AddedRulesView(' not in top and 'RuleProvidersView(' not in top
    assert 'CustomProfilePagesEmptyState(title: "规则为空", artwork: .rules)' in rtop
    assert 'CustomProfilePagesEmptyState(title: "暂无外部资源", artwork: .providers)' in ptop
    assert 'list.bullet"' not in rtop and 'square.stack"' not in ptop
    assert 'DockedSearchBar(text: $query, prompt: "搜索规则")' in rtop
    reorder_gate = block(rtop, 'private var isRuleReorderAllowed:')
    assert 'query.trimmingCharacters(in: .whitespaces).isEmpty' in reorder_gate
    assert 'guard isRuleReorderAllowed, let profile else { return }' in rtop
    assert '.moveDisabled(!isRuleReorderAllowed)' in rtop
    assert 'if selecting, !selectedIDs.isEmpty' in rtop
    assert 'duplicateSelected()' in rtop and 'showDeleteSelectedConfirm = true' in rtop
    menu = block(rtop, 'private var pageMenuItems:')
    for title, action in [('添加', 'showAddRule = true'), ('快捷操作', 'showPresets = true'), ('快速编辑', 'showQuickEdit = true')]:
        assert 'title: "' + title + '"' in menu and action in menu
    assert 'if !rules.isEmpty' in menu and 'sorting.toggle()' in menu and 'selecting.toggle()' in menu
    pmenu = block(ptop, 'private var pageMenuItems:')
    assert 'isRule: false, isNew: true' in pmenu and 'isRule: true, isNew: true' in pmenu
    form = block(rules, 'struct CustomRuleFormView: View')
    assert 'CustomProfilePagesSheetBar(title: isNew ? "添加规则" : "编辑规则"' in form
    assert 'onClose: { dismiss() }, onSave: save' in form
    assert '.presentationDetents([.fraction(0.5625), .fraction(0.9)])' in form
    for signature in ['struct CustomProfilePagesEmptyState:', 'struct CustomProfilePagesIllustration:', 'struct CustomProfilePagesSheetBar:']:
        component = block(rules, signature)
        assert not re.search(r'Store|UserDefaults|updateProfile|onAppear|onChange|Color\.white|\.fill\(\.white', component)
    assert 'accessibilityAction(named: Text("添加"), onAdd)' in rules
    assert 'case rules, providers' in rules
    print(f'PASS source-only: {len(actual)} literal bcbc9fd SHA contracts; configuration routes, themed chrome, real menus and forms')


def swift_harness(rules, providers, model, store, presets):
    # All value types/algorithms below are copied verbatim from production.
    # Host structs only supply fixture inputs; no IO, live stores or VPN.
    swift = 'import Foundation\n'
    for signature in ['enum CustomProfileYamlValue', 'enum CustomProfileRuleAction:',
                      'struct CustomProfileRule:', 'enum CustomProfileProviderKind:',
                      'struct CustomProfileProviderHealthCheck:', 'struct CustomProfileProviderOverride:',
                      'struct CustomProfileProviderOptions:', 'struct CustomProfileProviderRef:']:
        swift += block(model, signature) + '\n'
    constant = re.search(r'    static let defaultTestURL = [^\n]+', store).group()
    swift += 'enum CustomProfileStore {\n' + constant + '\n}\n'
    swift += block(providers, 'private enum CustomProviderOption:') + '\n'
    swift += 'struct RulesHost { let rules: [CustomProfileRule]; let query: String\n'
    swift += block(block(rules, 'struct CustomRulesView: View'), 'private var filteredRules:')
    swift += '\n' + block(block(rules, 'struct CustomRulesView: View'), 'private var isRuleReorderAllowed:')
    swift += '\nfunc matches() -> [CustomProfileRule] { filteredRules }\nfunc canReorder() -> Bool { isRuleReorderAllowed }\n}\n'
    swift += '''struct FixtureProfile {
let proxyProviders: [CustomProfileProviderRef]
let ruleProviders: [CustomProfileProviderRef]
let referencedProxyProviders: Set<String>
let referencedRuleProviders: Set<String>
}
struct ProvidersHost {
let profile: FixtureProfile?
'''
    top = block(providers, 'struct CustomProvidersView: View')
    for signature in ['private var definedProxyProviders:', 'private var definedRuleProviders:',
                      'private var missingProxyNames:', 'private var missingRuleNames:', 'private var isEmpty:',
                      'private func sourceSummary(']:
        swift += block(top, signature) + '\n'
    swift += '''func snapshot() -> ([String], [String], [String], [String], Bool) {
(definedProxyProviders.map(\\.name), definedRuleProviders.map(\\.name), missingProxyNames, missingRuleNames, isEmpty)
}
func summary(_ ref: CustomProfileProviderRef) -> String? { sourceSummary(ref) }
}
'''
    loopback = re.search(r'    static let loopbackPresetRules: \[String\] = \[[\s\S]*?\n    \]', presets).group()
    swift += 'enum AddedRulesStore {\n' + loopback + '\n}\n'
    swift += block(presets, 'enum RulePreset:') + '\n'
    swift += r'''
func check(_ value: @autoclosure () -> Bool, _ message: String) {
    if !value() { fatalError(message) }
}
check(RulesHost(rules: [], query: "").canReorder(), "unfiltered sorting remains available")
check(RulesHost(rules: [], query: "   ").canReorder(), "whitespace follows actual filter semantics")
check(!RulesHost(rules: [], query: "DIRECT").canReorder(), "filtered indices cannot reorder stored rules")
check(!RulesHost(rules: [], query: " B ").canReorder(), "trimmed nonempty filter blocks reorder")
let rule = CustomProfileRule.parse("RULE-SET,private-rules,DIRECT,no-resolve", id: "r")
check(rule.action == .ruleSet && rule.ruleProvider == "private-rules" && rule.noResolve, "RULE-SET parsed")
check(rule.yamlLine == "RULE-SET,private-rules,DIRECT,no-resolve", "RULE-SET round trip")
let src = CustomProfileRule.parse("IP-CIDR,10.0.0.0/8,DIRECT,src", id: "s")
check(src.src && src.yamlLine.hasSuffix(",src"), "src retained")
let sub = CustomProfileRule.parse("SUB-RULE,NETWORK,sub-main", id: "sub")
check(sub.action == .subRule && sub.realTarget == "sub-main", "SUB-RULE retained")
let script = CustomProfileRule.parse("SCRIPT,fn,DIRECT", id: "script")
check(script.action == .script && script.yamlLine == "SCRIPT,fn,DIRECT", "SCRIPT data not dropped")
for action in CustomProfileRuleAction.allCases {
    let draft = CustomProfileRule(id: action.rawValue, action: action, content: "fixture", target: "DIRECT",
                                  ruleProvider: "private-rules", subRule: "sub-main", customExit: true)
    check(!draft.yamlLine.isEmpty, "all kinds serialize")
    check(draft.resolvedYamlLine(resolveExit: { _ in "exit" }) ==
          (action == .subRule ? draft.yamlLine : draft.yamlLine(withTarget: "exit")), "custom exit per kind")
}
check(CustomProfileRuleAction.allCases.count == 38, "all 38 kinds retained")
let filtered = RulesHost(rules: [rule, src, script], query: " PRIVATE-RULES ").matches()
check(filtered.map(\.id) == ["r"], "actual filter trims and matches provider")
check(RulesHost(rules: [rule, src], query: "10.0.0.0").matches().map(\.id) == ["s"], "actual payload search")
check(RulesHost(rules: [rule, src], query: "   ").matches().count == 2, "empty query")
let proxy = CustomProfileProviderRef(id: "p", name: "z-proxy", url: "https://example.invalid/p")
let ruleProvider = CustomProfileProviderRef(id: "rp", name: "a-rules", kind: .file, path: "/fixture/rules.yaml", format: "mrs")
let profile = FixtureProfile(proxyProviders: [proxy], ruleProviders: [ruleProvider],
                             referencedProxyProviders: ["z-proxy", "missing-proxy"],
                             referencedRuleProviders: ["missing-rule", "a-rules"])
let host = ProvidersHost(profile: profile)
let snap = host.snapshot()
check(snap.0 == ["z-proxy"] && snap.1 == ["a-rules"], "proxy/rule categories remain separate")
check(snap.2 == ["missing-proxy"] && snap.3 == ["missing-rule"] && !snap.4, "missing refs retained")
check(ProvidersHost(profile: nil).snapshot().4, "absent profile is empty")
check(host.summary(proxy) == "https://example.invalid/p", "HTTP source summary")
check(host.summary(ruleProvider) == "/fixture/rules.yaml", "file source summary")
check(host.summary(CustomProfileProviderRef(name: "linked", linkedProfileId: UUID())) == "关联订阅", "linked summary")
check(proxy.hasReadableSource(resolvedPath: nil) && ruleProvider.hasReadableSource(resolvedPath: nil), "sources readable")
check(!CustomProfileProviderRef(name: "invalid").hasReadableSource(resolvedPath: nil), "missing source rejected")
let pairs = ruleProvider.definitionPairs(isRuleProvider: true, resolvedPath: "/resolved/rules.yaml", defaultTestURL: "https://example.invalid/204")
let yaml = CustomProfileYamlValue.map(pairs).lines(indent: 0).joined(separator: "\n")
check(yaml.contains("type: file") && yaml.contains("behavior: classical") && yaml.contains("format: mrs"), "rule defaults preserved")
check(yaml.contains("/resolved/rules.yaml"), "resolved file wins")
let empty = CustomProfileProviderOptions()
check(CustomProviderOption.allCases.count == 10, "all ten options")
for option in CustomProviderOption.allCases {
    check(!option.isSet(in: empty), "unset option")
    let added = option.reset(empty)
    check(option.isSet(in: added), "reset sets option")
    check(option.clear(added) == empty, "clear only option")
}
check(RulePreset.allCases.count == 7, "all seven presets")
for preset in RulePreset.allCases {
    check(!preset.rawRules.isEmpty, "preset nonempty")
    for line in preset.rawRules { check(!CustomProfileRule.parse(line).yamlLine.isEmpty, "real preset parser") }
}
print("PASS actual extracted Swift: 38 rule kinds, parsing/flags/exits/filter, 7 presets, provider categories/missing/file/HTTP/links and 10 option reset/clear")
'''
    return swift


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-only', action='store_true')
    args = parser.parse_args()
    values = [read(path) for path in [RULES, PROVIDERS, MODEL, STORE, PRESETS, 'ConcordiOS/Views/CustomProfileView.swift']]
    source_checks(*values)
    if args.source_only:
        print('LIMITATION: SOURCE-ONLY; no Swift compilation/typecheck, executed state/persistence/apply, iOS rendering, keyboard, drag, multiselect, dark-mode pixels or device QA')
        return 0
    compiler = shutil.which('swiftc')
    if not compiler:
        print('FAIL: swiftc unavailable; default algorithm mode cannot pass. --source-only is explicitly non-compiling.', file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory(prefix='custom-profile-pages-') as directory:
        source = pathlib.Path(directory) / 'ProductionAlgorithms.swift'
        output = pathlib.Path(directory) / 'production-algorithms'
        source.write_text(swift_harness(*values[:5]))
        subprocess.run([compiler, str(source), '-o', str(output)], check=True)
        subprocess.run([str(output)], check=True)
    print('LIMITATION: algorithm harness is not SwiftUI typecheck/App build, storage/live apply or native visual verification')
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (AssertionError, subprocess.CalledProcessError) as error:
        print('FAIL:', error, file=sys.stderr)
        sys.exit(1)
