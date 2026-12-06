#!/usr/bin/env python3
"""Added-rules video presentation + real grammar regression.

Run with swiftc on macOS; --source-only is explicitly not compilation/UI QA.
The extracted tests execute production Swift, not a Python copy of the grammar.
"""
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
page = (ROOT / 'ConcordiOS/Views/AddedRulesView.swift').read_text()
store = (ROOT / 'ConcordiOS/Models/AddedRulesStore.swift').read_text()


def block(text, signature):
    start = text.index(signature)
    brace = text.index('{', start)
    depth, end = 1, brace + 1
    while depth:
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    return text[start:end]


def array(text, signature):
    start = text.index(signature)
    opening = text.index('[', text.index('=', start) + 1)
    closing = text.index(']', opening) + 1
    return text[start:closing]


main = block(page, 'struct AddedRulesView: View')
form = block(page, 'private struct AddedRuleVideoFormSheet: View')
presets = block(page, 'private struct AddedRuleVideoPresetSheet: View')
presentation = block(page, 'enum AddedRulesVideoPresentation')
draft = block(page, 'struct RuleFormDraft: Identifiable')
assert '在脚本之后插入' not in main
assert '附加规则（' not in main and 'ContentUnavailableView(' not in main
assert '.upstreamPageBar(title: "附加规则")' in main
assert 'rulesToolbarActions' in main and 'ToolbarItem(placement: .topBarTrailing)' not in main
assert 'symbol: "archivebox.fill"' in main and 'symbol: "plus.circle"' in main
assert 'DockedSearchBar(text: $searchText)' in main
assert '.safeAreaInset(edge: .bottom, spacing: 0)' in main
assert 'AddedRulesEmptyIllustration()' in main and 'Text("暂无规则")' in main
assert 'AddedRuleVideoFormSheet(draft:' in main and 'AddedRuleVideoPresetSheet {' in main
assert 'rulesStore.save()' in main and 'await liveApplyAfterSave()' in main
assert 'LiveApplyRestartBanner(isBusy: isRestartingVpn)' in main
assert 'LiveApplyAfterSave.apply(client: client)' in main
assert 'LiveApplyAfterSave.restartTunnel()' in main and 'restartError = error' in main
for token in ['.onMove {', '.onDelete {', 'Button("多选"', 'disabled: true', 'disabled: false', 'selectAllVisible()', 'ExitTargetsSection(', 'selectExitTarget']:
    assert token in main, token
assert 'var type: String = "DOMAIN-SUFFIX"' in draft
assert 'draft.type = "DOMAIN"' in main
assert 'var target: String = "DIRECT"' in draft
assert 'Text("基础信息")' in form and 'fieldLabel("代理类型"' in form
assert 'Text("内容")' in form and 'fieldLabel("分流策略"' in form
assert form.count('.menuOrder(.fixed)') == 2
assert 'Picker("代理类型", selection: $draft.type)' in form
assert 'Picker("分流策略", selection: $draft.target)' in form
assert 'Button("自定义出口")' in form
assert 'TextField("分组、节点或出口名", text: $draft.target)' in form
submit = block(form, 'private func submit()')
assert submit.index('guard AddedRulesVideoPresentation.submissionError') < submit.index('onSave(draft)') < submit.index('dismiss()')
assert '.disabled(' not in form
assert 'contentField.background(contentIsInvalid ? errorFill : Color.clear)' in form
assert 'added-rule-error' in form and '.discardChangesGuard(' in form
for flag in ['noResolve', 'src', 'extendedMatching', 'requiresResolve']:
    assert '$draft.' + flag in form
assert 'ForEach(RulePreset.allCases' in presets and 'ForEach(preset.rawRules' in presets
assert '.monospaced' in presets and '.lineLimit(1)' in presets
assert 'AddedRulesVideoPresentation.symbol(for: preset)' in presets
assert 'onAdd(preset)' in presets
assert 'UserDefaults' not in presentation and 'added-rules.json' not in presentation
order = re.findall(r'"([A-Z][A-Z0-9-]*)"', array(presentation, 'static let videoTypeOrder ='))
known = re.findall(r'"([A-Z][A-Z0-9-]*)"', array(store, 'static let ruleTypes ='))
assert len(order) == 34 and len(set(order)) == 34
assert len(known) == 41 and set(order) <= set(known)
assert order[-7:] == ['PROCESS-NAME-WILDCARD', 'UID', 'NETWORK', 'DSCP', 'AND', 'OR', 'NOT']
assert 'AddedRulesStore.ruleTypes.filter' in presentation
print('PASS: video wiring, 34 observed types + all 41 grammar types, native menu checks, defaults, persistence/live-apply/edit/delete/disable/reorder/multiselect/exits')
if '--source-only' in sys.argv:
    print('LIMITATION: source checks only; no Swift compilation, native UI or VPN execution')
    raise SystemExit(0)
if not shutil.which('swiftc'):
    raise SystemExit('swiftc required; --source-only is only for explicitly limited local checks')

swift = 'import Foundation\n'
swift += block(store, 'enum RulePreset: String, CaseIterable') + '\n'
swift += 'enum AddedRulesStore {\n'
for signature in ['static let loopbackPresetRules:', 'static let ruleTypes =', 'static let commaPayloadTypes:', 'static let knownFlags:']:
    swift += array(store, signature) + '\n'
swift += 'static let knownTypes: Set<String> = Set(ruleTypes)\n'
swift += block(store, 'static func validationError(for text:') + '\n'
swift += block(store, 'private static func quotedParts(') + '\n}\n'
swift += draft + '\n' + presentation + '\n'
swift += r'''
@main struct Tests {
    static func main() {
        let display = AddedRulesVideoPresentation.ruleTypes
        precondition(display.count == 41 && Set(display) == AddedRulesStore.knownTypes)
        precondition(Array(display.prefix(34)) == AddedRulesVideoPresentation.videoTypeOrder)
        precondition(Array(display.suffix(7)) == ["SUB-RULE", "RULE-SET", "MATCH", "FINAL", "SCRIPT", "URL-REGEX", "USER-AGENT"])
        precondition(AddedRulesVideoPresentation.targets == ["DIRECT", "REJECT", "REJECT-DROP", "PASS", "PASS-RULE", "COMPATIBLE", "GLOBAL"])
        precondition(RulePreset.allCases.map { AddedRulesVideoPresentation.title(for: $0) } == ["屏蔽 QUIC", "屏蔽 STUN", "屏蔽 DNS over TLS", "防止代理回环", "局域网直连", "Apple 与 Microsoft 直连", "BT 下载直连"])
        precondition(RulePreset.allCases.count == 7)
        for preset in RulePreset.allCases {
            precondition(!AddedRulesVideoPresentation.symbol(for: preset).isEmpty)
            for raw in preset.rawRules {
                precondition(AddedRulesStore.validationError(for: raw) == nil, raw)
                precondition(RuleFormDraft.parse(raw)?.text == raw, raw)
            }
        }
        var d = RuleFormDraft()
        precondition(d.type == "DOMAIN-SUFFIX" && d.target == "DIRECT")
        precondition(AddedRulesVideoPresentation.submissionError(for: d, providers: []) == "内容不能为空")
        d.content = " \n "
        precondition(AddedRulesVideoPresentation.submissionError(for: d, providers: []) == "内容不能为空")
        d.content = "example.com"
        precondition(AddedRulesVideoPresentation.submissionError(for: d, providers: []) == nil)
        d.target = "My custom exit"
        precondition(d.text == "DOMAIN-SUFFIX,example.com,My custom exit")
        precondition(AddedRulesVideoPresentation.submissionError(for: d, providers: []) == nil)
        d.type = "RULE-SET"; d.content = "missing"
        precondition(AddedRulesVideoPresentation.submissionError(for: d, providers: ["exists"]) != nil)
        d.content = "exists"
        precondition(AddedRulesVideoPresentation.submissionError(for: d, providers: ["exists"]) == nil)
        precondition(AddedRulesVideoPresentation.submissionError(for: d, providers: []) == nil)
        for type in ["MATCH", "FINAL"] {
            d.type = type; d.content = ""; d.target = "DIRECT"
            precondition(AddedRulesVideoPresentation.submissionError(for: d, providers: []) == nil)
            precondition(d.text == "\(type),DIRECT")
        }
        for raw in [
            "DOMAIN,example.com,DIRECT,no-resolve,src,extended-matching",
            "SCRIPT,script-name,DIRECT,requires-resolve",
            "AND,((NETWORK,UDP),(DST-PORT,443)),REJECT-DROP",
            "DOMAIN-REGEX,^a{1,3}\\.com$,DIRECT",
            "URL-REGEX,\"^https://a,b/\",DIRECT",
            "USER-AGENT,\"Agent,a*\",DIRECT",
            "MATCH,REJECT", "FINAL,GLOBAL"
        ] {
            precondition(AddedRulesStore.validationError(for: raw) == nil, raw)
            precondition(RuleFormDraft.parse(raw)?.text == raw, raw)
        }
        for raw in ["", "UNKNOWN,a,DIRECT", "DOMAIN,a,DIRECT,unknown-flag", "AND,((NETWORK,UDP)),DIRECT,no-resolve", "URL-REGEX,[,DIRECT"] {
            precondition(AddedRulesStore.validationError(for: raw) != nil, raw)
        }
        precondition(AddedRulesStore.loopbackPresetRules.count == 5)
        precondition(RulePreset.blockQuic.rawRules == ["AND,((NETWORK,UDP),(DST-PORT,443)),REJECT-DROP"])
        precondition(RulePreset.blockDot.rawRules == ["DST-PORT,853,REJECT"])
        precondition(RulePreset.lanDirect.rawRules == ["GEOSITE,private,DIRECT", "GEOIP,LAN,DIRECT,no-resolve"])
        print("PASS: production Swift menu ordering, all presets, parser round-trip, quoted/comma payloads, four flags, errors, providers, custom target and unchanged defaults")
    }
}
'''
with tempfile.TemporaryDirectory() as temp:
    source = pathlib.Path(temp) / 'AddedRulesVideoTests.swift'
    source.write_text(swift)
    binary = pathlib.Path(temp) / 'test'
    subprocess.run(['swiftc', '-parse-as-library', str(source), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
