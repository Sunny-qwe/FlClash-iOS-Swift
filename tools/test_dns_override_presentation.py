#!/usr/bin/env python3
"""Test production DNS presentation rules without booting the VPN.

Run on macOS with swiftc. --source-only performs explicitly limited wiring
checks on hosts without Swift; it is not a substitute for compilation/UI QA.
"""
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
    start = text.index(signature)
    brace = text.index('{', start)
    depth, end = 1, brace + 1
    while depth:
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    return text[start:end]


page = read('ConcordiOS/Views/DnsSettingsView.swift')
store = read('ConcordiOS/Models/OverrideStore.swift')
rows = read('ConcordiOS/Views/OverrideView.swift')
client = read('ConcordiOS/Models/ConcordClient.swift')
presentation = block(page, 'enum DnsOverridePresentation')
categories = presentation.split('static let categories:', 1)[1].split('static let description', 1)[0]
keys = re.findall(r'"([a-z][a-z0-9]*(?:-[a-z0-9]+)*)"', categories)
global_keys = re.findall(r'"([a-z][a-z0-9]*(?:-[a-z0-9]+)*)"', store.split('static let dnsGlobalKeys:', 1)[1].split(']', 1)[0])
assert len(keys) == 15 and len(set(keys)) == 15
assert set(keys) == set(global_keys)
assert [len(re.findall(r'"([a-z][a-z0-9]*(?:-[a-z0-9]+)*)"', group)) for group in re.findall(r'keys: \[(.*?)\]', categories, re.S)] == [8, 2, 5]
assert 'OverrideSectionEditor(' not in page
assert '.topBarTrailing' not in page
assert page.count('.sheet(isPresented: $showAddSheet)') == 1
assert 'struct OverrideKeyRow: View' in rows
assert 'init(section: OverrideSection, scope: Binding<String?>, spec: OverrideKeySpec)' in rows
assert 'OverrideKeyRow(section: .dns, scope: .constant(nil), spec: spec)' in page
assert 'enabledKeys.subtracting(knownKeys).sorted()' in page
assert 'DockedSearchBar(text: $searchText)' in page
assert '.safeAreaInset(edge: .bottom, spacing: 0)' in page
assert 'Task { await overrideStore.applyOverrides() }' in page
assert 'store.addKey(scope: nil, section: .dns, key: spec.key)' in page
assert 'let isLastKey = remainingSpecs.count == 1' in page
assert 'if isLastKey { dismiss() }' in page
assert 'overrideStore.applyMessage =' not in page
assert 'ConcordTheme.pageBackground.ignoresSafeArea()' in page
assert 'ContentUnavailableView(' not in block(page, 'private var emptyState: some View')
assert not re.search(r'UserDefaults|overrides\.json|dns\.json', presentation)
print('PASS: source wiring, 8/2/5 grouping, 15 unique keys, stable sheet host, shared editors and apply path')
if '--source-only' in sys.argv:
    print('LIMITATION: source checks only; Swift compilation and device UI were not tested')
    raise SystemExit(0)
if not shutil.which('swiftc'):
    raise SystemExit('swiftc required; use --source-only only for explicitly limited local checks')

swift = 'import Foundation\n'
for signature in ['enum OverrideSection:', 'enum OverrideFieldKind', 'struct OverrideKeySpec']:
    swift += block(store, signature) + '\n'
swift += block(client, 'enum JSONValue: Codable, Equatable') + '\n'
start = store.index('static let dnsGlobalKeys:')
end = store.index(']', start) + 1
swift += 'enum OverrideStore {\n' + store[start:end] + '\n'
swift += block(store, 'static func specs(for section:') + '\n}\n'
swift += presentation + '\n'
swift += r'''
@main struct Tests {
    static func main() {
        let groups = DnsOverridePresentation.categories
        precondition(groups.map(\.title) == ["选项", "Fake-IP", "Nameserver"])
        precondition(groups.map { $0.keys.count } == [8, 2, 5])
        let ordered = groups.flatMap(\.keys)
        precondition(Set(ordered) == OverrideStore.dnsGlobalKeys)
        let original = OverrideStore.specs(for: .dns)
        let display = DnsOverridePresentation.specs
        precondition(display.count == original.count && display.count == 31)
        for (a, b) in zip(original, display) {
            precondition(a.key == b.key)
            precondition(a.kind == b.kind && a.defaultValue == b.defaultValue)
            precondition(a.options == b.options && a.optionLabels == b.optionLabels)
            precondition(a.min == b.min && a.max == b.max)
        }
        precondition(DnsOverridePresentation.availableSpecs(excluding: []).map(\.key) == ordered)
        var enabled: Set<String> = []
        for key in ordered {
            precondition(DnsOverridePresentation.availableSpecs(excluding: enabled).contains { $0.key == key })
            enabled.insert(key)
            precondition(DnsOverridePresentation.availableSpecs(excluding: enabled).count == 15 - enabled.count)
        }
        precondition(DnsOverridePresentation.availableSpecs(excluding: enabled).isEmpty)
        enabled.remove("nameserver")
        precondition(DnsOverridePresentation.availableSpecs(excluding: enabled).map(\.key) == ["nameserver"])
        precondition(display.contains { $0.key == "enable" }) // Legacy keys still editable.
        precondition(!DnsOverridePresentation.availableSpecs(excluding: []).contains { $0.key == "enable" })
        let all = DnsOverridePresentation.availableSpecs(excluding: [])
        let query: (String) -> [OverrideKeySpec] = { q in all.filter { DnsOverridePresentation.matches($0, query: q) } }
        precondition(query("  \n").count == 15)
        precondition(query("PREFER H3").map(\.key) == ["prefer-h3"])
        precondition(query("监听地址").map(\.key) == ["listen"])
        precondition(query("enhanced-mode").map(\.key) == ["enhanced-mode"])
        precondition(query("遵守规则").map(\.key) == ["respect-rules"])
        precondition(query("不匹配任何设置项").isEmpty)
        precondition(DnsOverridePresentation.availableSpecs(excluding: ["prefer-h3"], query: "PREFER H3").isEmpty)
        precondition(DnsOverridePresentation.availableSpecs(excluding: ["prefer-h3"]).count == 14)
        precondition(all.first { $0.key == "respect-rules" }?.description == "遵守规则需配置 Proxy Server Nameserver。")
        precondition(DnsOverridePresentation.visibleApplyMessage(nil) == nil)
        for success in ["覆盖已保存，下次启动 VPN 时生效", "覆盖已应用（立即生效）", "示例模式：覆盖已保存在本地，切换到实时核心并重启 VPN 后生效"] {
            precondition(DnsOverridePresentation.visibleApplyMessage(success) == nil)
        }
        for error in ["应用失败：测试错误", "保存失败：存储空间不足", "未知的新状态"] {
            precondition(DnsOverridePresentation.visibleApplyMessage(error) == error)
        }
        print("PASS: production Swift rules: group order, all 31 defaults/choices unchanged, 15-key add/remove, search, legacy visibility, error preservation")
    }
}
'''
with tempfile.TemporaryDirectory() as temp:
    source = pathlib.Path(temp) / 'DnsPresentationTests.swift'
    source.write_text(swift)
    binary = pathlib.Path(temp) / 'test'
    subprocess.run(['swiftc', '-parse-as-library', str(source), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
