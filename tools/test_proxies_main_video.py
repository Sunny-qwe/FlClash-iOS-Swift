#!/usr/bin/env python3
"""Main Proxies Android-video regression (not Tools → custom proxies).

Default: source contracts + compile/run the actual production ProxyStyleStore
on macOS (Foundation/CoreGraphics/Combine), including presentation metrics and
real UserDefaults persistence/reload. --source-only explicitly performs only
structural checks; Linux/tree-sitter is NOT Swift type compilation or UI QA.
No subscription, endpoint, node name or delay is copied from either recording.
"""
from __future__ import annotations
import argparse
import hashlib
import platform
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VIEW = ROOT / "ConcordiOS/Views/ProxiesView.swift"
STORE = ROOT / "ConcordiOS/Models/ProxyStyleStore.swift"


def require(ok: bool, message: str) -> None:
    if not ok:
        raise AssertionError(message)


def span(source: str, begin: str, end: str) -> str:
    require(source.count(begin) == 1, "nonunique start: " + begin)
    start = source.index(begin)
    require(source.count(end) == 1, "nonunique end: " + end)
    return source[start:source.index(end, start)]


def source_checks(view: str, store: str) -> None:
    # Frozen from local snapshot 0b2a47a / published baseline 7195b8b.
    # Never compare against current HEAD: CI must detect real accidental edits.
    frozen = [
        (span(view, "    private var visibleGroups:", "    private var selectedVisibleGroup:"),
         "63d8d90f1478e5b8184dee0d95558a962e45d09c5dcbb644fdd34d457bdf32aa",
         "search/hide-timeout/sort and real group enumeration"),
        (span(view, "    private func nodeMenu(", "/// A group's icon image,"),
         "49075ad79fe17033f62dae23178d8e43c1aa2c5b25360aa724141c9fd9249164",
         "context actions/select/selectSmart/add-to-local/profile save"),
        (store[store.index("// MARK: - Group icon pack"):],
         "289173d572160d68b74338633de1f5b1432b4541673369c3f2f033eacd14b05b",
         "protected IconPackStore business"),
    ]
    for text, expected, label in frozen:
        require(hashlib.sha256(text.encode()).hexdigest() == expected, label + " changed")
    node = span(view, "private struct ProxyNodeCard:", "/// Delay-test colours")
    for token in ['.font(.system(size: 15, weight: .regular))',
                  'ProxyStyleStore.nodeMetrics(for: cardType).nameLines',
                  'ProxyStyleStore.nodeMetrics(for: cardType).nameHeight',
                  '.truncationMode(.tail)', '.frame(maxWidth: .infinity, alignment: .leading)',
                  'Button(action: onTest)', 'DelayText(latencyMs: latencyMs, testing: testing, queued: queued)',
                  'if pinned', 'else if selected', 'if cardType == .loose']:
        require(token in node, "node presentation missing " + token)
    require('.fontWeight(.semibold)' not in node.split('if pinned')[0], "node name became heavy")
    menu = span(view, "    private struct ProxiesMoreMenuView:", "    // MARK: - Tab style")
    for token in ['case style, sort, layout, size, iconStyle', 'rootMenu', 'submenuPanel(section)',
                  '.offset(y: submenuOffset(section))', 'case .iconStyle: index = 4',
                  'styleStore.iconStyle = style', 'styleStore.hideTimeout.toggle()',
                  'styleStore.layout = layout', 'styleStore.cardType = type',
                  'styleStore.style = style', 'styleStore.sort = option',
                  'onScrollToSelected()', '.frame(width: 160)', '.frame(width: 180)']:
        require(token in menu, "menu missing " + token)
    for token in ['Task { await proxyStore.testLatency(node: node, testURL: nodeTestURL(group)) }',
                  'Task { await proxyStore.testLatency(group: group, nodeNames: searchMatchedNodeNames(forGroupNamed: group.name)) }',
                  'await selectNode(node, in: group)', 'latencyMs: node.latencyMs',
                  'testing: proxyStore.testingNodes.contains(node.name)',
                  'queued: proxyStore.queuedNodes.contains(node.name)',
                  'proxyStore.toggleExpanded(group.name)', 'groupOrderStore.saveOrder(names, for: profileId)',
                  'showGroupOrderSheet = true', 'searchText = ""', 'searchFieldFocused = false',
                  'case .tab:', 'case .list:', 'case .icons:', 'ForEach(iconSegments(width: width))',
                  'iconFolder != .leafNodes && folderGroups.isEmpty',
                  'LazyVGrid(columns: gridColumns(width: width), spacing: 8)',
                  'Image(systemName: "arrowtriangle.right.fill")',
                  'Image(systemName: "arrowtriangle.down.fill")',
                  'testing: proxyStore.testingGroups.contains(group.name)']:
        require(token in view, "live operation/layout missing " + token)
    reload = span(store, '    func reload() {', '    /// Pure presentation metrics')
    require(reload.index('let storedHideTimeout') < reload.index('        style = storedStyle'),
            'reload must snapshot all keys before didSet saves')
    require('case "色块", "filled", "standard": return .filled' in store,
            'stored filled icon silently migrated to plain')
    print('PASS source contracts: typography, three styles/layouts/sizes, layered menu, live wiring, frozen business')


SWIFT_TESTS = r'''
func expect(_ ok: @autoclosure () -> Bool, _ note: String) {
    if !ok() { fatalError(note) }
}
for (width, base) in [(CGFloat(320), 2), (390, 2), (430, 2), (768, 3), (1024, 4), (1366, 6)] {
    expect(ProxyStyleStore.columns(for: .standard, width: width) == base, "standard columns")
    expect(ProxyStyleStore.columns(for: .tight, width: width) == base + 1, "tight columns")
    expect(ProxyStyleStore.columns(for: .loose, width: width) == max(1, base - 1), "loose columns")
}
let compact = ProxyStyleStore.nodeMetrics(for: .compact)
let standard = ProxyStyleStore.nodeMetrics(for: .standard)
let loose = ProxyStyleStore.nodeMetrics(for: .loose)
expect(compact.nameLines == 1 && compact.nameHeight == 20 && compact.height == 66, "compact slot")
expect(standard.nameLines == 2 && standard.nameHeight == 40 && standard.height == 86, "standard slot")
expect(loose.nameLines == 2 && loose.nameHeight == 40 && loose.height == 110, "loose details slot")
expect(ProxyStyleStore.Style.allCases.count == 3, "all styles retained")
expect(ProxyStyleStore.Layout.allCases == [.loose, .standard, .tight], "layout menu order")
expect(ProxyStyleStore.CardType.allCases == [.loose, .standard, .compact], "size menu order")
for key in ["色块", "filled", "standard"] {
    expect(ProxyStyleStore.migratedIconStyle(from: key) == .filled, "filled migration")
}
for key in ["纯图标", "plain"] {
    expect(ProxyStyleStore.migratedIconStyle(from: key) == .plain, "plain migration")
}
for key in ["隐藏", "hidden"] {
    expect(ProxyStyleStore.migratedIconStyle(from: key) == .hidden, "hidden migration")
}
expect(ProxyStyleStore.migratedIconStyle(from: nil) == .plain, "unchanged unset default")
func persistenceChecks() {
    let defaults = UserDefaults.standard
    let keys = ["style", "sort", "layout", "cardType", "iconStyle", "hideTimeout"].map { "ConcordiOS.proxies." + $0 }
    let original = keys.map { ($0, defaults.object(forKey: $0)) }
    defer {
        for (key, value) in original {
            if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }
    for key in keys { defaults.removeObject(forKey: key) }
    let store = ProxyStyleStore()
    expect(store.style == .list && store.layout == .standard && store.cardType == .standard, "existing defaults")
    for style in ProxyStyleStore.Style.allCases {
        for layout in ProxyStyleStore.Layout.allCases {
            for type in ProxyStyleStore.CardType.allCases {
                for icon in ProxyStyleStore.IconStyle.allCases {
                    store.style = style; store.layout = layout; store.cardType = type
                    store.iconStyle = icon; store.sort = .delay; store.hideTimeout = true
                    let reopened = ProxyStyleStore()
                    expect(reopened.style == style && reopened.layout == layout && reopened.cardType == type,
                           "persisted layout/style/size")
                    expect(reopened.iconStyle == icon && reopened.sort == .delay && reopened.hideTimeout,
                           "persisted icon/sort/hide")
                }
            }
        }
    }
    // Simulate a backup restoring all six values behind the existing instance.
    defaults.set("tab", forKey: keys[0]); defaults.set("名称", forKey: keys[1])
    defaults.set("宽松", forKey: keys[2]); defaults.set("宽松", forKey: keys[3])
    defaults.set("色块", forKey: keys[4]); defaults.set(false, forKey: keys[5])
    store.reload()
    expect(store.style == .tab && store.sort == .name && store.layout == .loose, "restore first half")
    expect(store.cardType == .loose && store.iconStyle == .filled && !store.hideTimeout, "restore second half")
}
persistenceChecks()
print("PASS Swift production presentation rules + 81 persistence combinations + restore snapshot")
'''


def swift_checks(store: str) -> None:
    swiftc = shutil.which('swiftc')
    require(platform.system() == 'Darwin' and swiftc is not None,
            'default requires macOS + swiftc (CoreGraphics/Combine); use --source-only for structural checks only')
    production = 'import Foundation\nimport CoreGraphics\nimport Combine\n' + span(
        store, 'enum ProxySort:', '// MARK: - Group icon pack')
    with tempfile.TemporaryDirectory(prefix='proxies-main-video-') as tmp:
        source = Path(tmp) / 'main.swift'
        executable = Path(tmp) / 'ProxiesMainVideoRegression'
        source.write_text(production + '\n' + SWIFT_TESTS)
        subprocess.run([swiftc, str(source), '-o', str(executable)], check=True)
        subprocess.run([str(executable)], check=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-only', action='store_true', help='structure/wiring only, NOT Swift compilation')
    args = parser.parse_args()
    view, store = VIEW.read_text(), STORE.read_text()
    source_checks(view, store)
    if args.source_only:
        print('SOURCE-ONLY: Swift compilation, SwiftUI rendering and device/VPN behavior NOT executed')
    else:
        swift_checks(store)


if __name__ == '__main__':
    main()
