import SwiftUI

// MARK: - Global DNS overrides (Tools → 进阶配置 → DNS)
// Presentation only: the shared store, DNS base overlay, per-profile
// precedence and the existing value editors are deliberately unchanged.
// The empty page and add sheet follow the user's second reference video.

enum DnsOverridePresentation {
    struct Category: Identifiable {
        let title: String
        let keys: [String]
        var id: String { title }
    }

    // Explicit order, not Set / dictionary order; only these 15 keys may
    // be added globally. Previously saved per-profile-only keys stay editable.
    static let categories: [Category] = [
        Category(title: "选项", keys: [
            "listen", "use-hosts", "use-system-hosts", "ipv6",
            "respect-rules", "prefer-h3", "cache-algorithm", "enhanced-mode",
        ]),
        Category(title: "Fake-IP", keys: ["fake-ip-filter", "fake-ip-filter-mode"]),
        Category(title: "Nameserver", keys: [
            "default-nameserver", "nameserver", "fallback",
            "proxy-server-nameserver", "direct-nameserver",
        ]),
    ]

    static let description = "添加的项覆写 URL 和文件配置的 DNS。"

    static var specs: [OverrideKeySpec] {
        OverrideStore.specs(for: .dns).map { spec in
            let labels = [
                "listen": "监听", "use-hosts": "使用Hosts",
                "use-system-hosts": "使用系统Hosts", "respect-rules": "遵守规则",
                "prefer-h3": "Prefer H3", "enhanced-mode": "DNS模式",
                "fake-ip-filter": "Fake-IP过滤", "fake-ip-filter-mode": "Fake-IP过滤模式",
                "default-nameserver": "Default Nameserver", "nameserver": "Nameserver",
                "fallback": "Fallback", "proxy-server-nameserver": "Proxy Server Nameserver",
                "direct-nameserver": "Direct Nameserver",
            ]
            // Change display strings only; never alter keys, defaults or choices.
            return OverrideKeySpec(
                key: spec.key, label: labels[spec.key] ?? spec.label,
                kind: spec.kind, defaultValue: spec.defaultValue,
                options: spec.options, optionLabels: spec.optionLabels,
                min: spec.min, max: spec.max,
                description: spec.key == "respect-rules"
                    ? "遵守规则需配置 Proxy Server Nameserver。" : spec.description
            )
        }
    }

    static func availableSpecs(excluding enabledKeys: Set<String>, query: String = "") -> [OverrideKeySpec] {
        specs.filter {
            OverrideStore.dnsGlobalKeys.contains($0.key)
                && !enabledKeys.contains($0.key)
                && matches($0, query: query)
        }
    }

    static func visibleApplyMessage(_ message: String?) -> String? {
        guard let message else { return nil }
        let successMessages: Set<String> = [
            "示例模式：覆盖已保存在本地，切换到实时核心并重启 VPN 后生效",
            "覆盖已保存，下次启动 VPN 时生效",
            "覆盖已应用（立即生效）",
            "已保存，下次启动 VPN 时生效（MTU 与拥塞控制）；VPN 运行时不立即应用——重载配置会关闭运行中的隧道。",
        ]
        // Unknown messages remain visible, including future kinds of failure.
        return successMessages.contains(message) ? nil : message
    }

    static func matches(_ spec: OverrideKeySpec, query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        let originalLabel = OverrideStore.specs(for: .dns).first { $0.key == spec.key }?.label ?? ""
        return [spec.label, spec.key, originalLabel, spec.description ?? ""]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

struct DnsSettingsView: View {
    @ObservedObject private var overrideStore = OverrideStore.shared
    @State private var showAddSheet = false

    private var enabledKeys: Set<String> {
        Set(overrideStore.state(scope: nil, section: .dns).keys)
    }

    private var remainingSpecs: [OverrideKeySpec] {
        DnsOverridePresentation.availableSpecs(excluding: enabledKeys)
    }

    // Keep saved legacy keys visible/removable without offering them in Add.
    private var enabledCategories: [DnsOverridePresentation.Category] {
        let categories = DnsOverridePresentation.categories
        let knownKeys = Set(categories.flatMap(\.keys))
        let legacy = enabledKeys.subtracting(knownKeys).sorted()
        return legacy.isEmpty ? categories : categories + [.init(title: "其他", keys: legacy)]
    }

    var body: some View {
        ZStack {
            ConcordTheme.pageBackground.ignoresSafeArea()
            if enabledKeys.isEmpty {
                emptyState
            } else {
                overrideList
            }
        }
        .font(.body)
        .upstreamPageBar(title: "DNS")
        .sheet(isPresented: $showAddSheet) {
            DnsOverrideAddSheet()
                .formSheetChrome()
                .presentationBackground(ConcordTheme.pageBackground)
        }
        // Success is deliberately silent, as in the video. Do not erase the
        // shared status or suppress errors just to obtain an empty screen.
        .safeAreaInset(edge: .bottom) {
            if let message = DnsOverridePresentation.visibleApplyMessage(overrideStore.applyMessage) {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(ConcordTheme.pageBackground)
                    .accessibilityIdentifier("dns.applyError")
            }
        }
        .onDisappear {
            Task { await overrideStore.applyOverrides() }
        }
    }

    private var emptyState: some View {
        DnsEmptyState(title: "暂无覆写项", description: DnsOverridePresentation.description) {
            addButton
        }
        .accessibilityIdentifier("dns.emptyState")
    }

    private var addButton: some View {
        DnsAddButton(title: "添加覆写项") { showAddSheet = true }
            .accessibilityIdentifier("dns.addOverride")
    }

    private var overrideList: some View {
        List {
            ForEach(enabledCategories) { category in
                let keys = category.keys.filter { enabledKeys.contains($0) }
                if !keys.isEmpty {
                    Section(category.title) {
                        ForEach(keys, id: \.self) { key in
                            if let spec = DnsOverridePresentation.specs.first(where: { $0.key == key }) {
                                OverrideKeyRow(section: .dns, scope: .constant(nil), spec: spec)
                            }
                        }
                    }
                }
            }
            if !remainingSpecs.isEmpty {
                Section {
                    addButton
                        .frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            Section {
                Text(DnsOverridePresentation.description)
                    .font(.footnote)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 16)
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
    }
}

// MARK: - Shared DNS presentation (no store, scope or apply dependencies)

struct DnsEmptyState<AddButton: View>: View {
    let title: String
    let description: String
    let addButton: AddButton

    init(title: String, description: String, @ViewBuilder addButton: () -> AddButton) {
        self.title = title
        self.description = description
        self.addButton = addButton()
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    DnsEmptyIllustration()
                        .padding(.bottom, 32)
                    Text(title)
                        .font(.body.weight(.semibold))
                        .padding(.bottom, 8)
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                    addButton
                        .padding(.top, 28)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct DnsAddButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "plus.circle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(.label))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(ConcordTheme.cardBackground, in: Capsule())
        }
        .buttonStyle(UpstreamSwellButtonStyle(longestSide: 140))
        .accessibilityIdentifier("dns.shared.addButton")
    }
}

struct DnsEmptyIllustration: View {
    var body: some View {
        ZStack {
            Cookie12Shape()
                .fill(ConcordTheme.accent.opacity(0.15))
                .frame(width: 120, height: 120)
            VStack(spacing: 5) {
                serverUnit
                serverUnit
            }
            Text("∿")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(ConcordTheme.accent.opacity(0.45))
                .rotationEffect(.degrees(-20))
                .offset(x: -65, y: -65)
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .bold))
                .rotationEffect(.degrees(20))
                .offset(x: -73, y: 35)
            Circle()
                .frame(width: 6, height: 6)
                .offset(x: 80, y: 31)
            Circle()
                .frame(width: 10, height: 10)
                .offset(x: 70, y: 59)
        }
        .foregroundStyle(ConcordTheme.accent)
        .frame(width: 180, height: 160)
        .accessibilityIdentifier("dns.emptyIllustration")
        .accessibilityHidden(true)
    }

    private var serverUnit: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .frame(width: 54, height: 25)
            .overlay(alignment: .leading) {
                Circle()
                    .fill(ConcordTheme.cardBackground.opacity(0.65))
                    .frame(width: 7, height: 7)
                    .padding(.leading, 10)
            }
    }
}

private struct DnsOverrideAddSheet: View {
    @ObservedObject private var store = OverrideStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private var remainingSpecs: [OverrideKeySpec] {
        let enabledKeys = Set(store.state(scope: nil, section: .dns).keys)
        return DnsOverridePresentation.availableSpecs(excluding: enabledKeys)
    }

    private func visibleSpecs(in category: DnsOverridePresentation.Category) -> [OverrideKeySpec] {
        category.keys.compactMap { key in
            remainingSpecs.first {
                $0.key == key && DnsOverridePresentation.matches($0, query: searchText)
            }
        }
    }

    private var hasSearchResults: Bool {
        remainingSpecs.contains { DnsOverridePresentation.matches($0, query: searchText) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(spacing: 32) {
                    if !hasSearchResults {
                        ContentUnavailableView.search(text: searchText)
                            .padding(.top, 24)
                    }
                    ForEach(DnsOverridePresentation.categories) { category in
                        let specs = visibleSpecs(in: category)
                        if !specs.isEmpty {
                            UpstreamCardSection(header: category.title) {
                                ForEach(Array(specs.enumerated()), id: \.element.key) { index, spec in
                                    if index > 0 { UpstreamDivider(leading: 16) }
                                    addRow(spec)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .font(.body)
        .background(ConcordTheme.pageBackground)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            DockedSearchBar(text: $searchText)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(ConcordTheme.pageBackground.opacity(0.95))
        }
        .presentationContentInteraction(.resizes)
        .accessibilityIdentifier("dns.addSheet")
    }

    private var header: some View {
        ZStack {
            Text("添加覆写项")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            HStack {
                UpstreamWhiteCircleBarButton(systemName: "xmark", label: "关闭") {
                    dismiss()
                }
                .accessibilityIdentifier("dns.closeAddSheet")
                Spacer()
            }
        }
        .frame(minHeight: 48)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func addRow(_ spec: OverrideKeySpec) -> some View {
        Button {
            // Selection removes only this row; keep the sheet open for more.
            // Searching to one result must NOT dismiss while other keys remain.
            let isLastKey = remainingSpecs.count == 1
            store.addKey(scope: nil, section: .dns, key: spec.key)
            if isLastKey { dismiss() }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(spec.label)
                    .foregroundStyle(Color(.label))
                if let description = spec.description {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, spec.description == nil ? 0 : 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(UpstreamInkButtonStyle(revealDelay: .milliseconds(150)))
        .accessibilityIdentifier("dns.add.\(spec.key)")
    }
}
