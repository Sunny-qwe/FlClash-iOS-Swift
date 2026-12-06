#!/usr/bin/env python3
"""Filters video regression checks.

Default mode compiles/runs the ACTUAL Foundation-only Swift model + helper
extracted from FiltersView.swift. Missing swiftc is a failure. --source-only
explicitly limits this to source/provenance checks, not an iOS build or UI test.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'ConcordiOS/Views/FiltersView.swift'
UPSTREAM_COMMIT = 'deba70d80d2af509171f9c6465de9d14719f0399'
UPSTREAM_HASHES = {
    'models/config.dart': 'dfcd62590f1504a3e3f693665d8560a0e77a4d1a11659e7e900ffa21964d22a9',
    'views/config/filters.dart': 'e4630ab320bbb2674c57ad5413d98a8d6b39024f3909d6ef7d83198e300a6e7f',
}
# Baselines pinned BEFORE edits, from source snapshot 0b2a47a of published 7195b8b.
MODEL_STORE_SHA = '59901f37eb5db1eced920943f0844a651c1d1cfeb8c9da1a5d0a7bc51b9a71eb'
GROUP_METHODS_SHA = 'dadfc80b73024ddff32751a554883f62d789f158afd09da6506324d512cb5507'
# Independent fixed fixture transcribed from the public upstream commit above.
# NOT calculated from the implementation under test.
EXPECTED_DEFAULTS = [
    ('Hong Kong', r'(?i)🇭🇰|港|(?<![a-z])hk(?![a-z])|hong\s*kong'),
    ('Taiwan', r'(?i)🇹🇼|台湾|台灣|台北|新北|彰化|(?<![a-z])tw(?![a-z])|taiwan'),
    ('Japan', r'(?i)🇯🇵|日本|东京|東京|大阪|埼玉|(?<![a-z])jp(?![a-z])|japan|tokyo|osaka'),
    ('Singapore', r'(?i)🇸🇬|新加坡|狮城|獅城|(?<![a-z])sg(?![a-z])|singapore'),
    ('United States', r'(?i)🇺🇸|美国|美國|美西|美东|美東|洛杉矶|圣何塞|西雅图|硅谷|纽约|(?<![a-z])usa?(?![a-z])|united\s*states'),
    ('South Korea', r'(?i)🇰🇷|韩国|韓國|首尔|首爾|(?<![a-z])kr(?![a-z])|korea|seoul'),
    ('United Kingdom', r'(?i)🇬🇧|英国|英國|伦敦|倫敦|(?<![a-z])(uk|gb)(?![a-z])|united\s*kingdom|britain|london'),
    ('Remaining Traffic', r'(?i)剩余|剩餘|已用|流量\s*[:：]|traffic|remaining'),
    ('Expiry Date', r'(?i)到期|过期|過期|有效期|expir'),
    ('Traffic Reset', r'(?i)重置|reset'),
    ('Website & Notices', r'(?i)官网|官網|网址|網址|域名|公告|套餐|客服|群组|群組|频道|頻道|website|telegram|(?<![a-z])tg(?![a-z])'),
]


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def digest(text):
    return hashlib.sha256(text.encode('utf-8')).hexdigest()


def source_checks(source, upstream):
    protected = source[source.index('struct NamedFilter:'):source.index('// BEGIN FILTER VIDEO LOGIC')]
    check(digest(protected) == MODEL_STORE_SHA, 'NamedFilter/store changed from pre-edit baseline')
    methods = source[source.index('    private func load() async {'):source.index('// MARK: - Named-filter form')]
    check(digest(methods) == GROUP_METHODS_SHA, 'Per-group load/save business methods changed')
    print('PASS pinned pre-edit model/store and per-group business hashes')

    helper = source.split('// BEGIN FILTER VIDEO LOGIC', 1)[1].split('// END FILTER VIDEO LOGIC', 1)[0]
    pairs = re.findall(r'NamedFilter\(label: "([^"]+)", regex: #"(.*?)"#\)', helper)
    check(pairs == EXPECTED_DEFAULTS, 'Presets differ from the pinned upstream fixture')
    check(UPSTREAM_COMMIT in helper, 'Missing pinned upstream commit')
    for name, expected in UPSTREAM_HASHES.items():
        check(expected in helper, 'Missing source provenance hash: ' + name)
        if upstream is not None:
            check(hashlib.sha256((upstream / name).read_bytes()).hexdigest() == expected,
                  'Upstream source hash mismatch: ' + name)
    print('PASS 11 public upstream defaults, order/regex and source provenance')

    root = source[source.index('struct FiltersView:'):source.index('// MARK: - Named-filter form')]
    form = source[source.index('private struct NamedFilterFormView:'):]
    for obsolete in ['FiltersTab', 'showNamedSearch', '.pickerStyle(.segmented)', 'ContentUnavailableView']:
        check(obsolete not in root, 'Obsolete root chrome remains: ' + obsolete)
    for token in ['safeAreaInset(edge: .bottom', 'prompt: "搜索"', 'headerIcon("plus.circle")',
                  '.foregroundStyle(FiltersVideoStyle.regex)', '.lineLimit(1)',
                  '.height(220)', '.fraction(0.5625)', '.fraction(0.9)',
                  '.presentationDragIndicator(.visible)', 'showGroupFilters = true',
                  'showReorder = true', '.onMove', 'namedStore.save()',
                  'namedStore.delete(selectedNamed)', 'namedStore.upsert(saved)',
                  'hasPersistedFile: FileManager.default.fileExists(atPath: url.path)',
                  'isEmpty: namedStore.filters.isEmpty']:
        check(token in root, 'Missing presentation/reachability/data guard: ' + token)
    check(root.index('Text(filter.label)') < root.index('Image(systemName: selected ?'), 'Checkbox must trail text')
    for token in ['Text(isNew ? "添加" : "编辑")', 'formAction("xmark"', 'formAction("checkmark"',
                  'TextField("必填"', '.focused($focusedField, equals: .label)',
                  '.submitLabel(.next)', '.submitLabel(.done)', '.scrollDismissesKeyboard(.interactively)',
                  'guard !isChecking else { return }', 'FiltersVideoLogic.inputIssue(',
                  'await ruleStore.validateFilters([regex])', 'NSRegularExpression(pattern: regex)',
                  'ruleStore.filterIssues.map', 'onSave(saved)', 'saved.regex = regex',
                  'discardChangesGuard(isDirty: isDirty || isChecking']:
        check(token in form, 'Missing form validation/keyboard behavior: ' + token)
    check('.disabled(isChecking ||' not in form, 'Empty submit must reach validation, not be disabled')
    check(form.index('FiltersVideoLogic.inputIssue(') < form.index('await ruleStore.validateFilters'), 'Validate required fields first')
    check(form.index('ruleStore.filterIssues.map') < form.index('onSave(saved)'), 'Do not save before RPC errors are handled')
    print('PASS layout, empty-state, menu reachability, keyboard and failure-path source contracts')


def swift_checks(source):
    compiler = shutil.which('swiftc')
    if not compiler:
        raise RuntimeError('swiftc is required for default mode; use --source-only explicitly for source checks. No Swift compilation performed.')
    model = source[source.index('struct NamedFilter:'):source.index('/// The global named-filter list')]
    helper = source.split('// BEGIN FILTER VIDEO LOGIC', 1)[1].split('// END FILTER VIDEO LOGIC', 1)[0]
    expected_json = json.dumps([{'label': l, 'regex': r} for l, r in EXPECTED_DEFAULTS], ensure_ascii=False)
    harness = r'''
func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}
for persisted in [false, true] {
    for empty in [false, true] {
        require(FiltersVideoLogic.shouldInstallDefaults(hasPersistedFile: persisted, isEmpty: empty) == (!persisted && empty), "First-use/empty persistence guard")
    }
}
require(FiltersVideoLogic.inputIssue(label: "  \n", regex: "ok", reservedLabels: [])?.field == .label, "Empty label")
require(FiltersVideoLogic.inputIssue(label: " Work \n", regex: "ok", reservedLabels: ["Work"])?.field == .label, "Trimmed duplicate label")
require(FiltersVideoLogic.inputIssue(label: "Work", regex: " \n ", reservedLabels: [])?.field == .regex, "Empty regex")
require(FiltersVideoLogic.inputIssue(label: "Work", regex: "(?i)hk", reservedLabels: []) == nil, "Valid input")
let defaults = FiltersVideoLogic.upstreamDefaults
let expected = try JSONSerialization.jsonObject(with: Data(EXPECTED_JSON.utf8)) as! [[String: String]]
require(defaults.count == expected.count, "Preset count")
require(Set(defaults.map(\.id)).count == defaults.count, "Unique identifiers")
for (item, fixture) in zip(defaults, expected) {
    require(item.label == fixture["label"] && item.regex == fixture["regex"], "Exact upstream default")
    _ = try NSRegularExpression(pattern: item.regex)
}
let record = NamedFilter(id: "existing-user-id", label: "User saved", regex: "custom.*")
let data = try JSONEncoder().encode([record])
let json = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]
require(Set(json[0].keys) == ["id", "label", "regex"], "Unchanged storage schema, no enabled state")
let decoded = try JSONDecoder().decode([NamedFilter].self, from: data)
require(decoded == [record], "Persisted user ID/label/regex round trip")
print("PASS real Swift helper: first-use matrix, label/regex validation, presets compile and Codable round trip")
'''.replace('EXPECTED_JSON', '#"' + expected_json + '"#')
    with tempfile.TemporaryDirectory(prefix='filters-video-') as tmp:
        path = Path(tmp)
        (path / 'main.swift').write_text('import Foundation\n' + model + helper + harness)
        subprocess.run([compiler, str(path / 'main.swift'), '-o', str(path / 'checks')], check=True, timeout=120)
        subprocess.run([str(path / 'checks')], check=True, timeout=30)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-only', action='store_true', help='Explicitly do not compile Swift; not a UI/build validation')
    parser.add_argument('--upstream-lib', type=Path, help='Additionally verify the pinned public upstream lib directory hashes')
    args = parser.parse_args()
    source = SOURCE.read_text()
    source_checks(source, args.upstream_lib)
    if args.source_only:
        print('SOURCE-ONLY: Swift compilation and device gestures/pixels NOT tested')
    else:
        swift_checks(source)
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (AssertionError, RuntimeError, OSError, subprocess.SubprocessError) as error:
        print('FAIL: ' + str(error), file=sys.stderr)
        sys.exit(1)
