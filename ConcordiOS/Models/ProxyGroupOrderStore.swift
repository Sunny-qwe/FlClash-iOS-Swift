import Foundation

// MARK: - Proxy group display order (v0.2.209)
//
// The 代理 page lists groups in the config's proxy-groups: order, and
// the page has no drag-to-reorder of its own. This store holds a
// per-profile custom order, keyed by group NAME, in UserDefaults —
// separate from the config file, so a subscription refresh (which
// keeps the host's own groups, v0.2.209) never wipes it, and so
// reordering never rewrites YAML (the line-967 lesson: a hand edit
// to the config can break the whole file). Groups absent from the
// stored order keep their relative config order at the end; stored
// names that no longer exist are dropped. No stored order means
// config order, exactly as before.

final class ProxyGroupOrderStore: ObservableObject {
    /// Bumped on every save/reset so views that read the order
    /// refresh. Views read it through `ordered(...)`, which touches
    /// this property during body evaluation.
    @Published private(set) var revision: Int = 0

    private static let defaults = UserDefaults.standard

    private static func key(for profileId: UUID?) -> String {
        "ConcordiOS.proxyGroupOrder." + (profileId?.uuidString ?? "none")
    }

    /// The stored order for this profile, or [] when the user never
    /// reordered (config order applies).
    func order(for profileId: UUID?) -> [String] {
        Self.defaults.stringArray(forKey: Self.key(for: profileId)) ?? []
    }

    func saveOrder(_ names: [String], for profileId: UUID?) {
        Self.defaults.set(names, forKey: Self.key(for: profileId))
        revision += 1
    }

    func resetOrder(for profileId: UUID?) {
        Self.defaults.removeObject(forKey: Self.key(for: profileId))
        revision += 1
    }

    /// Items in the stored order. Items absent from the stored order
    /// keep their relative input order at the end; stored names with
    /// no matching item are dropped. Returns the input unchanged
    /// when nothing was ever stored.
    func ordered<T>(_ items: [T], byName name: (T) -> String, for profileId: UUID?) -> [T] {
        // Read revision so SwiftUI subscribes: this runs during body
        // evaluation (via visibleGroups), so a save/reset refreshes
        // the page.
        _ = revision
        let stored = order(for: profileId)
        guard !stored.isEmpty else { return items }
        var rank: [String: Int] = [:]
        rank.reserveCapacity(stored.count)
        for (index, storedName) in stored.enumerated() {
            if rank[storedName] == nil { rank[storedName] = index }
        }
        return items.enumerated().sorted { a, b in
            let rankA = rank[name(a.element)]
            let rankB = rank[name(b.element)]
            switch (rankA, rankB) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.offset < b.offset
            }
        }.map { $0.element }
    }
}
