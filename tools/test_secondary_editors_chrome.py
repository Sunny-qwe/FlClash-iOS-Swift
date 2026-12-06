#!/usr/bin/env python3
"""SOURCE-ONLY contracts for the four secondary quick-edit sheets.

Run: python3 tools/test_secondary_editors_chrome.py --source-only

SHA-256 baselines were captured from the working-tree bytes BEFORE this UI
migration (not from HEAD and not from the edited parser). Only these four
files are read. This checks source wiring and byte preservation, not Swift
compilation, UIKit behavior, executed parser semantics or screenshot parity.
"""
from pathlib import Path
import argparse
import hashlib
import re

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--source-only", action="store_true", required=True)
parser.parse_args()
VIEWS = Path(__file__).resolve().parents[1] / "ConcordiOS/Views"

# filename: (sheet, save method, draft binding, parser hash, outside-sheet hash)
BASELINES = {
    "HostsView.swift": (
        "HostsQuickEditSheet", "commit", "text",
        "06b775752b09ca4a93ddfcc22d1554c127aa8bb94d1c6c8b50c2128532e4e259",
        "fe0373fbb2a054d2901a6ef1c9d7d69e45df794a4398f765c1a32e23fa29a26e",
    ),
    "NetworkSettingsView.swift": (
        "RouteQuickEditSheet", "commit", "text",
        "1c781e024e3d4860b8e7aed7363c41e9eae80205189864bb0ea3408ca602a131",
        "f1286527a7fd26fbf5fd6e124ffc68d5cbd56717a0616b8164d8ab0b4c8e6bce",
    ),
    "CustomProxyGroupFormView.swift": (
        "CustomGroupQuickEditSheet", "save", "text",
        "6eb1ec2dc8d7ecae4835be042a17d99fc8e116446b2a4eb6ef2342d561a1f9cd",
        "7fd32590d0d9eaeedc0c7db35340b7e81735a843008381735bd7f79cfef61635",
    ),
    "CustomRulesView.swift": (
        "CustomRulesQuickEditSheet", "save", "draft",
        "51710a4b7fa3fdcefcf331862288af069a304a06c1b0ec3455065cbfd12c7f91",
        "010d131386da1b1839b669488cc50fbd7527dfbdb1c84abf2628c02413b77c7b",
    ),
}


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def sha256(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


sheets = {}
for filename, (sheet, save, binding, parser_hash, outside_hash) in BASELINES.items():
    source = (VIEWS / filename).read_bytes().decode("utf-8")
    start = source.index("private struct " + sheet + ": View {")
    end = source.index("\n}\n", start) + len("\n}\n")
    section = source[start:end]
    save_match = re.search(r"^    private func " + save + r"\(\) \{.*?^    \}", section, re.M | re.S)
    require(save_match is not None, f"{sheet}: missing original save method")
    require(sha256(save_match.group()) == parser_hash, f"{sheet}: parser/save bytes changed")
    hash_source = source
    if filename == 'HostsView.swift':
        from all_pages_business_guard import reverse_all_page_navigation
        hash_source = reverse_all_page_navigation('ConcordiOS/Views/' + filename, source)
    if filename in {'NetworkSettingsView.swift', 'CustomRulesView.swift'}:
        # Only reviewed literal page chrome is reversed; all historical hashes
        # remain unchanged. Parser/UI assertions above/below use actual source.
        from advanced_page_chrome_guards import reverse_reviewed_page_chrome
        hash_source = reverse_reviewed_page_chrome('ConcordiOS/Views/' + filename, source)
    hash_start = hash_source.index("private struct " + sheet + ": View {")
    hash_end = hash_source.index("\n}\n", hash_start) + len("\n}\n")
    require(sha256(hash_source[:hash_start] + hash_source[hash_end:]) == outside_hash,
            f"{sheet}: changes outside the authorized standalone sheet / reviewed page chrome")
    body_start = section.index("    var body: some View {")
    body = section[body_start:save_match.start()]
    require(body.count("ReferenceTextEditorSurface(") == 1, f"{sheet}: one shared surface required")
    for token in ["NavigationStack {", f"text: ${binding}", "onBack: { dismiss() }", f"onSave: {save}"]:
        require(token in body, f"{sheet}: missing {token}")
    for forbidden in ["TextEditor(", ".toolbar", "ToolbarItem(", "UpstreamWhiteCircleBarButton(",
                      ".navigationTitle(", ".navigationBarTitleDisplayMode(", "Divider("]:
        require(forbidden not in body, f"{sheet}: legacy editor/chrome remains: {forbidden}")
    sheets[sheet] = section
    print(f"PASS: {sheet}: shared surface/back/save binding, no native toolbar; parser SHA-256 {parser_hash}; original outside-sheet bytes protected after reviewed UI-only reversal where applicable")

for sheet, initializer, title in [
    ("HostsQuickEditSheet", 'text = hosts.map { "\\($0.host): \\($0.ip)" }.joined(separator: "\\n")', 'title: "快速编辑"'),
    ("RouteQuickEditSheet", 'text = items.joined(separator: "\\n")', 'title: "common.quickEdit".l10n'),
]:
    section = sheets[sheet]
    for token in [title, "canSave: phase == .content", "isEditable: phase == .content", "@State private var parseError: String?",
                  "@State private var phase: QuickEditPhase = .loading", "if let parseError {",
                  "UpstreamErrorBanner(message: parseError)", ".overlay {", "if phase == .loading {",
                  "ThreeShapeLoadingIndicator()", ".padding(.top, 56)",
                  '.task {\n                ' + initializer + '\n                try? await Task.sleep(for: .milliseconds(600))\n                if !Task.isCancelled { phase = .content }\n            }']:
        require(token in section, f"{sheet}: loading/error/initialization contract missing: {token}")
    require(section.index("UpstreamErrorBanner(message: parseError)") < section.index(".overlay {"),
            f"{sheet}: error banner must stay in the shared surface footer")

for sheet, explanation in [
    ("CustomGroupQuickEditSheet", "只接受策略组的已知字段；未知项或类型不对会报错并保留原内容。"),
    ("CustomRulesQuickEditSheet", "每行一条规则，例如 DOMAIN-SUFFIX,example.com,DIRECT。SUB-RULE 行会被跳过。"),
]:
    section = sheets[sheet]
    for token in ['title: "快速编辑"', "canSave: true", "if let error {", "Text(error)",
                  ".foregroundStyle(.red)", f'Text("{explanation}")', ".formSheetChrome()"]:
        require(token in section, f"{sheet}: footer/presentation contract missing: {token}")
    require(section.index("Text(error)") < section.index(".onAppear"), f"{sheet}: error must remain in footer")

require(".onAppear { text = initialText }" in sheets["CustomGroupQuickEditSheet"], "group initialization changed")
require('CustomProfileYamlValue.map(draft.definitionPairs()).lines(indent: 0)\n            .joined(separator: "\\n") + "\\n"' in sheets["CustomGroupQuickEditSheet"], "group YAML serialization changed")
require('.onAppear {\n                draft = (profile?.rules ?? []).map(\\.yamlLine).joined(separator: "\\n")\n                if !draft.isEmpty { draft += "\\n" }\n            }' in sheets["CustomRulesQuickEditSheet"], "rules initialization changed")
print("PASS: original initializers, 600ms loading/cancellation gate, error footers, explanations and formSheetChrome callsites retained")
print("LIMITATION: SOURCE-ONLY; no Swift build, parser execution, iOS rendering, find/replace/undo/redo interaction, keyboard/safe-area or device QA")
