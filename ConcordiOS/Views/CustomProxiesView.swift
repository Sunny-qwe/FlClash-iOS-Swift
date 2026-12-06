import SwiftUI

// MARK: - Shared form-sheet chrome + dirty-discard guard
//
// Upstream FlClash form sheets go through showFormSheet /
// showSnapSheet (plugins/prism_ui/lib/sheet.dart): detents
// [9/16, 0.9], tap-scrim dismiss, corner radius 38 (v0.2.233:
// was 28pt, the stats-sheet value at DashboardView.swift:540).
// Every form sheet in the Config/Settings area uses
// formSheetChrome().
// Upstream NestedFormSheet also intercepts dismiss and asks
// save-changes when the form is dirty. SwiftUI cannot intercept
// the swipe-down gesture itself, so while a form is dirty the
// swipe is blocked (interactiveDismissDisabled) and the Cancel
// button asks whether to discard — DiscardChangesGuard, applied
// to the form's root with the form's own isDirty flag.

/// Upstream form-sheet chrome: opens at the short detent, drags
/// to 90%, #FCF8F9 surface, 38pt top corners (v0.2.233: was 28pt
/// + pageBackground — the DNS video sheet audit; the detents
/// already matched), with the system drag handle visible.
extension View {
    func formSheetChrome() -> some View {
        presentationDetents([.fraction(0.5625), .fraction(0.9)])
            .presentationBackground(ConcordTheme.sheetBackground)
            .presentationCornerRadius(38)
            .presentationDragIndicator(.visible)
    }
}

/// Dirty-discard guard for edit-form sheets. `isDirty` is the
/// form's own flag; `showConfirm` drives the alert; `onDiscard`
/// dismisses the sheet. Cancel buttons call
/// `if isDirty { showConfirm = true } else { dismiss() }`.
struct DiscardChangesGuard: ViewModifier {
    var isDirty: Bool
    @Binding var showConfirm: Bool
    var onDiscard: () -> Void

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(isDirty)
            .alert("放弃未保存的修改？", isPresented: $showConfirm) {
                Button("放弃修改", role: .destructive) { UpstreamHaptics.tap(); onDiscard() }
                Button("继续编辑", role: .cancel) { UpstreamHaptics.tap() }
            } message: {
                Text("已做的修改尚未保存。")
            }
    }
}

extension View {
    func discardChangesGuard(isDirty: Bool, showConfirm: Binding<Bool>, onDiscard: @escaping () -> Void) -> some View {
        modifier(DiscardChangesGuard(isDirty: isDirty, showConfirm: showConfirm, onDiscard: onDiscard))
    }
}

// MARK: - Custom proxies (FlClash: Tools -> 进阶配置 -> 代理)
// User-defined proxies, merged into the active profile's YAML
// under `proxies:` (see CustomProxyStore — the config.apply
// overlay cannot carry proxies, the profile owns them). Each
// proxy is validated against the core (validate.proxies) before
// it is saved. Subscription updates re-apply them (ProfileStore).

// MARK: - Proxy-page-only video chrome (not shared form-sheet chrome)

private enum ProxyVideoStyle {
    static var background: Color {
        (!ThemeStore.shared.isDark && ConcordTheme.usesUpstreamDefaultPalette)
            ? ConcordTheme.pageBackground
            : (ThemeStore.shared.isDark ? ConcordTheme.pageBackground : Color(red: 238 / 255, green: 236 / 255, blue: 239 / 255))
    }
    static var card: Color { ConcordTheme.sheetBackground }
    static var errorBackground: Color {
        ThemeStore.shared.isDark ? Color.red.opacity(0.22) : Color(red: 255 / 255, green: 217 / 255, blue: 213 / 255)
    }
}

private enum ProxyFormLinkError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

/// Vector artwork, local to Tools → advanced proxies. It does not depend on
/// new assets/project entries and remains crisp with Dynamic Type/display scale.
private struct ProxyGlobeIllustration: View {
    var body: some View {
        ZStack {
            Circle().fill(Color.blue.opacity(0.14)).frame(width: 124, height: 124)
            Image(systemName: "globe")
                .font(.system(size: 55, weight: .semibold))
                .foregroundStyle(Color(red: 0, green: 0.49, blue: 1))
            Circle().fill(Color.blue).frame(width: 8, height: 8).offset(x: -72, y: -48)
            RoundedRectangle(cornerRadius: 6).fill(Color.blue.opacity(0.4))
                .frame(width: 19, height: 19).rotationEffect(.degrees(20)).offset(x: 65, y: -61)
            Path { path in
                path.move(to: CGPoint(x: 6, y: 151))
                path.addCurve(to: CGPoint(x: 32, y: 151), control1: CGPoint(x: 15, y: 127), control2: CGPoint(x: 24, y: 175))
            }
            .stroke(Color.blue.opacity(0.4), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
        .frame(width: 164, height: 164)
    }
}

private struct ProxyAddMenuAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct CustomProxiesView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var profileStore: ProfileStore
    @EnvironmentObject private var client: ConcordClient
    @StateObject private var store = CustomProxyStore()
    @ObservedObject private var customStore = CustomProfileStore.shared
    @State private var editing: CustomProxy?
    @State private var editingRawItem: RawProxyEditItem?
    @State private var message: String?
    @State private var createdProfileID: UUID?
    @State private var showCreatedEditor = false
    /// OpenVPN import (v0.2.155): link-import sheet, .ovpn
    /// file importer, and the parse warnings shown in the form
    /// the import opens (cleared whenever the form opens for
    /// anything else).
    @State private var showOpenVPNImportSheet = false
    @State private var importWarnings: [String] = []
    /// Docked search (v0.2.165, B): this page had no search at
    /// all — the pill filters both node lists by name.
    @State private var searchText = ""
    /// v0.2.192 (C-64, upstream custom_proxies.dart:471-486):
    /// multi-select mode — row taps toggle, the top bar shows
    /// delete + select-all, leaving the page clears the selection.
    @State private var selectedProxyIDs: Set<String> = []
    @State private var showDeleteSelectedConfirm = false
    /// v0.2.192 (C-63): the quick-edit sheet's text (one share
    /// link per line) and its presentation state.
    @State private var showQuickEdit = false
    @State private var quickEditText = ""
    private enum ProxyMenuPage: Equatable { case root, more }
    @State private var presentedProxyMenu: ProxyMenuPage?

    private var isSelecting: Bool { !selectedProxyIDs.isEmpty }

    /// The custom proxies matching the search, by name.
    private var visibleProxies: [CustomProxy] {
        guard !searchText.isEmpty else { return store.proxies }
        return store.proxies.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    /// Indices into `store.rawProxies` matching the search, by
    /// node name — indices, not values, so edit / delete keep
    /// addressing the real rows while filtered.
    private var visibleRawIndices: [Int] {
        store.rawProxies.indices.filter {
            searchText.isEmpty || rawProxyName(store.rawProxies[$0]).localizedCaseInsensitiveContains(searchText)
        }
    }

    /// A raw ("添加到本地") node's name, "" when unnamed.
    private func rawProxyName(_ definition: JSONValue) -> String {
        definition.objectValue?["name"]?.stringValue ?? ""
    }

    private var hasNodes: Bool { !store.proxies.isEmpty || !store.rawProxies.isEmpty }
    private var visibleSelectionIDs: Set<String> {
        Set(visibleProxies.map(\.id) + visibleRawIndices.map { "raw:\($0)" })
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ProxyVideoStyle.background.ignoresSafeArea()
            if hasNodes {
                proxyList
            } else {
                emptyState
            }
            DockedSearchBar(text: $searchText, prompt: "搜索")
                .padding(.horizontal, 16)
                .padding(.bottom, ConcordTheme.dockedSearchBottomMargin)
        }
        // Page-local bar keeps the real trigger and overlay in ONE view tree.
        // A toolbar preference cannot reliably escape UIKit's toolbar host, and
        // a content overlay underneath that bar cannot cover its trigger.
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) { proxyPageBar }
        .overlayPreferenceValue(ProxyAddMenuAnchorKey.self) { anchor in
            GeometryReader { geometry in
                if let presentedProxyMenu, let anchor {
                    ReferenceAnchoredMenuOverlay(anchor: geometry[anchor], availableSize: geometry.size,
                                                 items: proxyMenuItems(for: presentedProxyMenu),
                                                 identifier: "proxies.addMenu", expanded: presentedProxyMenu == .more) {
                        self.presentedProxyMenu = nil
                    }
                }
            }
        }
        .onChange(of: isSelecting) { _, selecting in
            if selecting { presentedProxyMenu = nil }
        }
        .onDisappear {
            presentedProxyMenu = nil
            selectedProxyIDs.removeAll()
        }
        .alert("删除所选的 \(selectedProxyIDs.count) 个代理？", isPresented: $showDeleteSelectedConfirm) {
            Button("删除", role: .destructive) {
                let ids = selectedProxyIDs
                store.proxies.removeAll { ids.contains($0.id) }
                let rawIndices = store.rawProxies.indices.filter { ids.contains("raw:\($0)") }
                store.rawProxies.remove(atOffsets: IndexSet(rawIndices))
                store.save()
                selectedProxyIDs.removeAll()
                Task { await bakeIntoProfile() }
            }
            Button("取消", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $showQuickEdit) {
            NavigationStack {
                LibraryTextEditorPage(initialName: "代理", initialText: quickEditText,
                                      requiresName: false, nameEditable: false) { _, edited in
                    await applyQuickEdit(edited)
                }
            }
        }
        .sheet(item: $editing) { proxy in
            CustomProxyFormView(proxy: proxy,
                                isNew: !store.proxies.contains(where: { $0.id == proxy.id }),
                                importWarnings: importWarnings,
                                onDecodeLink: decodeFormLink) { saved in
                await saveProxy(saved)
            }
            .presentationDetents([.fraction(0.5625), .fraction(0.9)])
            .presentationBackground(ProxyVideoStyle.background)
            .presentationCornerRadius(38)
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showOpenVPNImportSheet) {
            OpenVPNImportSheetView { result in openImported(result) }
                .formSheetChrome()
        }
        .sheet(item: $editingRawItem) { item in
            if store.rawProxies.indices.contains(item.index) {
                RawProxyEditView(definition: store.rawProxies[item.index]) { saved in
                    guard store.rawProxies.indices.contains(item.index) else { return }
                    store.rawProxies[item.index] = saved
                    store.save()
                    Task { await bakeIntoProfile() }
                } onDelete: {
                    deleteRawProxies(at: IndexSet(integer: item.index))
                }
                .formSheetChrome()
            }
        }
        .navigationDestination(isPresented: $showCreatedEditor) {
            if let createdProfileID {
                CustomProfileView(profileID: createdProfileID, isNew: true).concordNavBarBackground()
            }
        }
        .overlay(alignment: .top) {
            if let message {
                HStack(alignment: .top) {
                    Text(message).font(.footnote)
                    Spacer(minLength: 8)
                    Button { self.message = nil } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("关闭提示")
                }
                .padding(14)
                .background(ProxyVideoStyle.card, in: RoundedRectangle(cornerRadius: 20))
                .padding(16)
            }
        }
    }

    private var proxyPageBar: some View {
        HStack(spacing: 8) {
            if isSelecting {
                Button("取消选择") { selectedProxyIDs.removeAll() }
                    .buttonStyle(UpstreamTintButtonStyle())
            } else {
                UpstreamBackButton { dismiss() }
            }
            Text("代理")
                .font(.body.weight(.regular))
                .foregroundStyle(ConcordTheme.onSurface)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if isSelecting {
                Button { showDeleteSelectedConfirm = true } label: {
                    Image(systemName: "trash").foregroundStyle(.red)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("删除所选")
                .buttonStyle(UpstreamSwellButtonStyle())
                Button {
                    let visible = visibleSelectionIDs
                    selectedProxyIDs = selectedProxyIDs.isSuperset(of: visible)
                        ? selectedProxyIDs.subtracting(visible) : selectedProxyIDs.union(visible)
                } label: {
                    Image(systemName: "checkmark.square").frame(width: 44, height: 44)
                }
                .accessibilityLabel("全选可见代理")
                .buttonStyle(UpstreamSwellButtonStyle())
            } else {
                Button { presentedProxyMenu = presentedProxyMenu == nil ? .root : nil } label: {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(ConcordTheme.onSurface)
                        .frame(width: 44, height: 44)
                        .background(ProxyVideoStyle.card, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("添加代理菜单")
                .accessibilityIdentifier("proxies.add")
                .anchorPreference(key: ProxyAddMenuAnchorKey.self, value: .bounds) { $0 }
            }
        }
        .frame(height: 56)
        .padding(.horizontal, 16)
        .background(ProxyVideoStyle.background)
        .accessibilityIdentifier("proxies.pageBar")
    }

    private func proxyMenuItems(for page: ProxyMenuPage) -> [ReferenceScreenshotMenuItem] {
        switch page {
        case .root:
            var items = [
                ReferenceScreenshotMenuItem(title: "添加", systemImage: "plus", accessibilityID: "proxies.addMenu.add") {
                    presentedProxyMenu = nil
                    addProxy()
                },
                ReferenceScreenshotMenuItem(title: "快速编辑", systemImage: "square.and.pencil", accessibilityID: "proxies.addMenu.quickEdit") {
                    presentedProxyMenu = nil
                    Task { await openQuickEdit() }
                }
            ]
            if hasNodes {
                items.append(ReferenceScreenshotMenuItem(title: "更多", systemImage: "ellipsis",
                                                        accessibilityID: "proxies.addMenu.more", hasSubmenu: true) {
                    presentedProxyMenu = .more
                })
            }
            return items
        case .more:
            var items = [
                ReferenceScreenshotMenuItem(title: "返回", systemImage: "arrow.left", accessibilityID: "proxies.addMenu.back") {
                    presentedProxyMenu = .root
                },
                ReferenceScreenshotMenuItem(title: "完整自定义配置编辑器", systemImage: "doc.badge.gearshape", dividerBefore: true,
                                            accessibilityID: "proxies.addMenu.customEditor") {
                    presentedProxyMenu = nil
                    let created = customStore.addProfile(name: "profiles.new.defaultName".l10n)
                    createdProfileID = created.id
                    showCreatedEditor = true
                },
                ReferenceScreenshotMenuItem(title: "复制全部分享链接", systemImage: "link", isEnabled: !store.proxies.isEmpty,
                                            accessibilityID: "proxies.addMenu.copyLinks") {
                    presentedProxyMenu = nil
                    Task { await copyShareLinks(for: store.proxies) }
                },
                ReferenceScreenshotMenuItem(title: "导入 OpenVPN 链接", systemImage: "link", accessibilityID: "proxies.addMenu.openVPNLink") {
                    presentedProxyMenu = nil
                    showOpenVPNImportSheet = true
                },
                ReferenceScreenshotMenuItem(title: "导入 .ovpn 文件", systemImage: "doc.badge.plus", accessibilityID: "proxies.addMenu.openVPNFile") {
                    presentedProxyMenu = nil
                    FileImportPresenter.shared.present { url in handleOvpnPickedFile(.success([url])) }
                }
            ]
            if hasNodes {
                items.append(ReferenceScreenshotMenuItem(title: "选择代理", systemImage: "checkmark.circle", isEnabled: !visibleSelectionIDs.isEmpty,
                                                        accessibilityID: "proxies.addMenu.select") {
                    presentedProxyMenu = nil
                    selectedProxyIDs = visibleSelectionIDs
                })
            }
            return items
        }
    }

    @ViewBuilder private var auxiliaryActions: some View {
        Button {
            let created = customStore.addProfile(name: "profiles.new.defaultName".l10n)
            createdProfileID = created.id
            showCreatedEditor = true
        } label: { Label("完整自定义配置编辑器", systemImage: "doc.badge.gearshape") }
        Button { Task { await copyShareLinks(for: store.proxies) } } label: {
            Label("复制全部分享链接", systemImage: "link")
        }.disabled(store.proxies.isEmpty)
        Button { showOpenVPNImportSheet = true } label: {
            Label("导入 OpenVPN 链接", systemImage: "link")
        }
        Button {
            FileImportPresenter.shared.present { url in handleOvpnPickedFile(.success([url])) }
        } label: { Label("导入 .ovpn 文件", systemImage: "doc.badge.plus") }
        if hasNodes {
            Button { selectedProxyIDs = visibleSelectionIDs } label: {
                Label("选择代理", systemImage: "checkmark.circle")
            }.disabled(visibleSelectionIDs.isEmpty)
        }
    }

    private func addProxy() {
        UpstreamHaptics.tap()
        importWarnings = []
        editing = CustomProxy()
    }

    private func toggleSelection(_ id: String) {
        if selectedProxyIDs.contains(id) { selectedProxyIDs.remove(id) }
        else { selectedProxyIDs.insert(id) }
    }

    private var emptyState: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                ProxyGlobeIllustration().frame(width: 164, height: 164)
                    .accessibilityHidden(true)
                Text("暂无代理")
                    .font(.system(size: 17, weight: .semibold))
                    .padding(.top, 13)
                Button { addProxy() } label: {
                    Label("添加", systemImage: "plus.circle")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 17).frame(height: 44)
                        .background(ProxyVideoStyle.card, in: Capsule())
                }
                .buttonStyle(UpstreamSwellButtonStyle())
                .padding(.top, 24)
                .contextMenu { auxiliaryActions }
                .accessibilityHint("长按可打开完整配置编辑器与导入菜单")
            }
            .frame(maxWidth: .infinity)
            .position(x: geometry.size.width / 2, y: (geometry.size.height - 64) * 0.44)
        }
    }

    private var proxyList: some View {
        List {
            if !store.proxies.isEmpty {
                Section {
                    ForEach(visibleProxies) { proxy in
                        Button {
                            if isSelecting { toggleSelection(proxy.id) }
                            else { importWarnings = []; editing = proxy }
                        } label: {
                            HStack(spacing: 12) {
                                selectionMark(proxy.id)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(proxy.name).foregroundStyle(.primary)
                                    Text(proxy.type).font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                        .contextMenu {
                            Button("编辑") { importWarnings = []; editing = proxy }
                            Button("选择") { toggleSelection(proxy.id) }
                            Button("复制分享链接") { Task { await copyShareLinks(for: [proxy]) } }
                        }
                    }
                    .onDelete { offsets in
                        let ids = Set(offsets.map { visibleProxies[$0].id })
                        store.proxies.removeAll { ids.contains($0.id) }
                        selectedProxyIDs.removeAll()
                        store.save()
                        Task { await bakeIntoProfile() }
                    }
                } header: {
                    if !store.rawProxies.isEmpty { Text("自定义代理") }
                }
                .listRowBackground(ProxyVideoStyle.card)
            }
            // Raw definitions are real user data, NOT subscription decoration.
            // Keep every row visible and route edit/delete/selection to its
            // unfiltered index; no video-driven filtering or sample nodes.
            if !store.rawProxies.isEmpty {
                Section {
                    ForEach(visibleRawIndices, id: \.self) { index in
                        let definition = store.rawProxies[index]
                        Button {
                            if isSelecting { toggleSelection("raw:\(index)") }
                            else { editingRawItem = RawProxyEditItem(index: index) }
                        } label: {
                            HStack(spacing: 12) {
                                selectionMark("raw:\(index)")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(rawProxyName(definition).isEmpty ? "—" : rawProxyName(definition))
                                        .foregroundStyle(.primary)
                                    Text("\(definition.objectValue?["type"]?.stringValue ?? "—") · \(definition.objectValue?["server"]?.stringValue ?? "—"):\(rawPortText(definition))")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }.frame(minHeight: 48).contentShape(Rectangle())
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                        .contextMenu {
                            Button("编辑") { editingRawItem = RawProxyEditItem(index: index) }
                            Button("选择") { toggleSelection("raw:\(index)") }
                            Button("复制分享链接") { Task { await copyRawShareLink(definition) } }
                            Button("删除", role: .destructive) {
                                deleteRawProxies(at: IndexSet(integer: index))
                            }
                        }
                    }
                    .onDelete { offsets in
                        deleteRawProxies(at: IndexSet(offsets.map { visibleRawIndices[$0] }))
                    }
                } header: { Text("本地添加的节点（\(store.rawProxies.count) 个）") }
                .listRowBackground(ProxyVideoStyle.card)
            }
            if visibleProxies.isEmpty && visibleRawIndices.isEmpty {
                Text("没有匹配的代理").foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 16)
        .contentMargins(.bottom, ConcordTheme.dockedSearchContentInset)
    }

    @ViewBuilder private func selectionMark(_ id: String) -> some View {
        if isSelecting {
            Image(systemName: selectedProxyIDs.contains(id) ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selectedProxyIDs.contains(id) ? ConcordTheme.accent : .secondary)
                .frame(minWidth: 32, minHeight: 44)
        }
    }

    private func copyRawShareLink(_ definition: JSONValue) async {
        do {
            let links: [String]
            if TunnelManager.shared.isRunning || client.mode == .sample {
                links = try await client.convertEncodeLinks(proxies: [definition])
            } else {
                try await AppCore.shared.ensureStarted()
                links = try await AppCore.shared.convertEncodeLinks(proxies: [definition])
            }
            guard !links.isEmpty else { message = "该节点没有可分享的链接"; return }
            UIPasteboard.general.string = links.joined(separator: "\n")
            message = "分享链接已复制"
        } catch { message = "生成分享链接失败：\(error.localizedDescription)" }
    }

    /// The small form dialog decodes exactly one link without persisting it.
    /// A node with unrepresentable keys is rejected here (the batch editor
    /// retains such definitions on its raw track); never truncate options.
    private func decodeFormLink(_ link: String, id: String) async throws -> CustomProxy {
        let lines = link.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard lines.count == 1 else { throw ProxyFormLinkError.message("请输入一条代理分享链接") }
        let results = try await decodeLinksForEditing(lines)
        let definitions = results.flatMap { $0 }
        guard results.count == 1, definitions.count == 1 else { throw ProxyFormLinkError.message("无法解析该代理分享链接") }
        guard let decoded = Self.proxyFromDefinition(definitions[0], id: id), CustomProxy.types.contains(decoded.type) else {
            throw ProxyFormLinkError.message("该链接包含表单无法表达的参数，请使用主页面的快速编辑，参数将原样保留。")
        }
        return decoded
    }

    @MainActor private func decodeLinksForEditing(_ lines: [String]) async throws -> [[JSONValue]] {
        if client.mode == .sample || TunnelManager.shared.isRunning {
            return try await client.convertDecodeLinks(lines: lines)
        }
        try await AppCore.shared.ensureValidationSession()
        return try await AppCore.shared.convertDecodeLinks(lines: lines)
    }

    @MainActor private func validateProxiesForEditing(_ proxies: [JSONValue]) async throws -> [ConcordIssue] {
        if client.mode == .sample || TunnelManager.shared.isRunning {
            return try await profileStore.client.validateProxies(proxies: proxies)
        }
        try await AppCore.shared.ensureValidationSession()
        return try await AppCore.shared.validateProxies(proxies: proxies)
    }

    private func rawPortText(_ definition: JSONValue) -> String {
        guard let port = definition.objectValue?["port"] else { return "—" }
        if case .int(let value) = port { return String(value) }
        if case .double(let value) = port { return String(Int(value)) }
        return "—"
    }

    /// Deletes raw ("添加到本地") nodes for real: removed from
    /// the store, persisted, and re-baked out of the profile.
    private func deleteRawProxies(at offsets: IndexSet) {
        store.rawProxies.remove(atOffsets: offsets)
        selectedProxyIDs.removeAll()
        store.save()
        editingRawItem = nil
        Task { await bakeIntoProfile() }
    }

    /// .ovpn file import (v0.2.186): the old .fileImporter
    /// handler, unchanged — only the delivery changed (see the
    /// FileImportPresenter call at the two trigger buttons).
    private func handleOvpnPickedFile(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), !data.isEmpty,
                  let text = String(data: data, encoding: .utf8) else {
                importWarnings = []
                message = "导入失败：无法读取文件内容"
                return
            }
            do {
                let parsed = try OpenVPNImport.parseOvpn(text, suggestedName: url.deletingPathExtension().lastPathComponent)
                openImported(parsed)
            } catch {
                importWarnings = []
                message = "导入失败：\(error.localizedDescription)"
            }
        case .failure(let error):
            importWarnings = []
            message = "选择文件失败：\(error.localizedDescription)"
        }
    }

    /// Opens a parsed OpenVPN import in the form, prefilled,
    /// with its parse warnings (v0.2.155). The name is deduped
    /// against both the form proxies and the raw ("添加到本地")
    /// nodes — a duplicate proxy name would fail the core parse
    /// at bake time.
    private func openImported(_ result: OpenVPNImport.Result) {
        var proxy = result.proxy
        proxy.name = uniqueProxyName(proxy.name)
        importWarnings = result.warnings
        editing = proxy
    }

    /// A proxy name not already in the list (same style as
    /// SettingsView.uniqueProviderName): the base name, or
    /// base-2, base-3, …
    private func uniqueProxyName(_ base: String) -> String {
        let clean = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = clean.isEmpty ? "OpenVPN" : clean
        let existing = Set(store.proxies.map { $0.name }
            + store.rawProxies.compactMap { $0.objectValue?["name"]?.stringValue })
        guard existing.contains(stem) else { return stem }
        var index = 2
        while existing.contains("\(stem)-\(index)") { index += 1 }
        return "\(stem)-\(index)"
    }

    /// Validates against the core, then saves + re-bakes. Returns
    /// nil on success, or the failure message: the form stays
    /// open and shows it so the user can fix the node.
    private func saveProxy(_ proxy: CustomProxy) async -> String? {
        // Keep local feedback AND ask the core, even for an empty form.
        // Missing-name must not mask the real cipher/password/port/server error.
        var errors: [String] = []
        if let missing = proxy.missingRequiredField() {
            errors.append(missing == "名称" ? "名称为空" : "请先填写\(missing)。")
        }
        if store.proxies.contains(where: { $0.id != proxy.id && $0.name == proxy.name })
            || store.rawProxies.contains(where: { rawProxyName($0) == proxy.name }) {
            errors.append("存在同名节点「\(proxy.name)」")
        }
        do {
            let issues = try await validateProxiesForEditing([proxyJSONValue(proxy)])
            errors += issues.map { "内核无法解析该代理：\($0.message)" }
        } catch {
            errors.append("校验失败（核心未连接）：\(error.localizedDescription)")
        }
        guard errors.isEmpty else { return errors.map { "• \($0)" }.joined(separator: "\n") }
        if let index = store.proxies.firstIndex(where: { $0.id == proxy.id }) {
            store.proxies[index] = proxy
        } else {
            store.proxies.append(proxy)
        }
        store.save()
        return await bakeIntoProfile()
    }

    /// Copies share links for the given custom proxies
    /// (convert.encodeLinks, v0.2.189, G36): the core encodes
    /// each node as its standard URI (ss://, vmess://, …).
    /// One link per line on the clipboard. Routing follows
    /// the DNS pattern: the tunnel core when the VPN is up
    /// (or the sample mock), the in-app core — booted on
    /// demand — when the VPN is off.
    private func copyShareLinks(for proxies: [CustomProxy]) async {
        guard !proxies.isEmpty else { return }
        do {
            let links: [String]
            if TunnelManager.shared.isRunning || client.mode == .sample {
                links = try await client.convertEncodeLinks(proxies: proxies.map { proxyJSONValue($0) })
            } else {
                try await AppCore.shared.ensureStarted()
                links = try await AppCore.shared.convertEncodeLinks(proxies: proxies.map { proxyJSONValue($0) })
            }
            guard !links.isEmpty else {
                message = "没有可分享的链接（核心未返回任何链接）"
                return
            }
            UIPasteboard.general.string = links.joined(separator: "\n")
            message = links.count == 1 ? "分享链接已复制" : "已复制 \(links.count) 个分享链接"
        } catch {
            message = "生成分享链接失败：\(error.localizedDescription)"
        }
    }

    /// Opens the quick editor (v0.2.192, C-63): encodes the current
    /// custom proxies as share links (same routing as
    /// copyShareLinks) and opens them as editable text, one link
    /// per line.
    private func openQuickEdit() async {
        guard !store.proxies.isEmpty else {
            quickEditText = ""
            showQuickEdit = true
            return
        }
        do {
            let links: [String]
            if TunnelManager.shared.isRunning || client.mode == .sample {
                links = try await client.convertEncodeLinks(proxies: store.proxies.map { proxyJSONValue($0) })
            } else {
                try await AppCore.shared.ensureStarted()
                links = try await AppCore.shared.convertEncodeLinks(proxies: store.proxies.map { proxyJSONValue($0) })
            }
            guard !links.isEmpty else {
                message = "没有可分享的链接（核心未返回任何链接）"
                return
            }
            quickEditText = links.joined(separator: "\n")
            showQuickEdit = true
        } catch {
            message = "生成分享链接失败：\(error.localizedDescription)"
        }
    }

    /// Applies quick-edited share links (v0.2.192, C-63 —
    /// upstream _handleQuickEdit + ShareLinkEdit): decodes the
    /// lines, validates them against the core, and replaces the
    /// custom proxies. Returns an error message to show in the
    /// sheet, or nil on success (the sheet then dismisses). A
    /// node whose name matches a current proxy keeps that
    /// proxy's id, so group references to it survive the edit
    /// (upstream ShareLinkEdit keeps ids the same way).
    private func applyQuickEdit(_ text: String) async -> String? {
        let lines = text.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return "请先粘贴至少一行分享链接" }
        let results: [[JSONValue]]
        do {
            results = try await decodeLinksForEditing(lines)
        } catch {
            return "解析链接失败：\(error.localizedDescription)"
        }
        guard results.count == lines.count else { return "核心返回的链接解析结果不完整，请重试" }
        for (index, decoded) in results.enumerated() where decoded.isEmpty {
            return "第 \(index + 1) 行不是有效的分享链接"
        }
        let definitions = results.flatMap { $0 }
        do {
            let issues = try await validateProxiesForEditing(definitions)
            if let first = issues.first {
                return "节点校验未通过：\(first.message)"
            }
        } catch {
            return "校验失败（核心未连接）：\(error.localizedDescription)"
        }
        var existingIDs: [String: String] = [:]
        for proxy in store.proxies where existingIDs[proxy.name] == nil {
            existingIDs[proxy.name] = proxy.id
        }
        var converted: [CustomProxy] = []
        var rawDefinitions: [JSONValue] = []
        var seenNames = Set<String>()
        for definition in definitions {
            guard let name = definition.objectValue?["name"]?.stringValue, !name.isEmpty else {
                return "有节点缺少名称，请检查链接"
            }
            guard seenNames.insert(name).inserted else {
                return "存在同名节点「\(name)」，请改名后重试"
            }
            if let proxy = Self.proxyFromDefinition(definition, id: existingIDs[name] ?? UUID().uuidString) {
                converted.append(proxy)
            } else {
                // Keys the form cannot express: keep the definition
                // verbatim on the raw track (the FlClash backup
                // import's formKeys gate, same rule) instead of
                // dropping it.
                rawDefinitions.append(definition)
            }
        }
        store.proxies = converted
        // Replacing a same-named raw node with an expressible form node
        // must not leave two proxies of that name in the baked profile.
        let convertedNames = Set(converted.map(\.name))
        store.rawProxies.removeAll { convertedNames.contains(rawProxyName($0)) }
        for definition in rawDefinitions {
            let name = definition.objectValue?["name"]?.stringValue ?? ""
            store.rawProxies.removeAll { $0.objectValue?["name"]?.stringValue == name }
            store.rawProxies.append(definition)
        }
        store.save()
        if let issue = await bakeIntoProfile() { return issue }
        if !rawDefinitions.isEmpty {
            message = (message ?? "已保存") + "；\(rawDefinitions.count) 个节点含表单无法表达的字段，已原样保留在「本地添加的节点」里。"
        }
        return nil
    }

    /// The keys the node form can express (v0.2.192, C-63) — the
    /// FlClash backup import's formKeys gate, same set: a decoded
    /// definition carrying only these keys maps to a form proxy,
    /// anything else stays verbatim on the raw track.
    private static let quickEditFormKeys: Set<String> = [
        "name", "type", "server", "port", "password", "username",
        "ports", "port-range", "uuid", "cipher", "tls", "servername",
        "sni", "network", "udp", "proto", "ca", "cert", "key",
        "tls-auth", "tls-crypt", "tls-crypt-v2", "key-direction",
        "data-ciphers", "data-ciphers-fallback", "auth", "comp-lzo",
        "ping", "ping-restart", "tran-window", "handshake-timeout",
        "mtu", "remote-dns-resolve", "dns", "dialer-proxy", "tfo",
        "mptcp", "interface-name", "routing-mark", "ip-version",
        "alterId", "flow", "encryption", "token", "obfs",
        "obfs-password", "up", "down", "hop-interval", "auth-str",
        "obfs-protocol", "protocol", "plugin", "plugin-opts",
        "udp-over-tcp", "client-fingerprint", "skip-cert-verify",
        "headers", "alpn", "fingerprint", "certificate",
        "private-key", "name-cert-verify", "reality-opts", "ws-opts",
        "grpc-opts", "h2-opts", "http-opts", "xhttp-opts",
        "obfs-param", "protocol-param", "psk", "version", "reuse",
        "obfs-opts", "transport", "multiplexing", "handshake-mode",
        "traffic-pattern", "private-key-passphrase", "host-key",
        "host-key-algorithms", "ip", "ipv6", "allowed-ips",
        "persistent-keepalive", "refresh-server-ip-interval",
        "quic-versions", "udp-over-stream", "congestion-controller",
        "client-metadata", "disable-reuse",
    ]

    /// A decoded share-link definition back to a form proxy
    /// (v0.2.192, C-63). Mirrors the FlClash backup import's
    /// definition → CustomProxy mapping (FlClashBackup.swift)
    /// field for field; returns nil when the definition carries
    /// a key outside quickEditFormKeys.
    private static func proxyFromDefinition(_ definition: JSONValue, id: String) -> CustomProxy? {
        guard let dict = FlClashJSON.any(definition) as? [String: Any],
              Set(dict.keys).isSubset(of: quickEditFormKeys) else { return nil }
        let proxyType = FlClashJSON.string(dict["type"]) ?? "ss"
        guard CustomProxy.types.contains(proxyType) else { return nil }
        // Top-level recognition alone is not lossless: plugin/transport
        // blocks can contain additional parameters the form cannot edit.
        let nestedKeys: [String: Set<String>] = [
            "plugin-opts": ["mode", "host", "path", "tls"],
            "reality-opts": ["public-key", "short-id", "support-x25519mlkem768"],
            "ws-opts": ["path", "headers", "max-early-data", "early-data-header-name"],
            "grpc-opts": ["grpc-service-name"], "h2-opts": ["host", "path"],
            "http-opts": ["method", "path"], "xhttp-opts": ["host", "path"],
            "obfs-opts": ["mode", "host"],
        ]
        for (key, supported) in nestedKeys where dict[key] != nil {
            guard let nested = dict[key] as? [String: Any], Set(nested.keys).isSubset(of: supported) else { return nil }
        }
        var wsHost = ""
        if let ws = dict["ws-opts"] as? [String: Any], let rawHeaders = ws["headers"] {
            guard let headers = rawHeaders as? [String: Any],
                  headers.values.allSatisfy({ $0 is String }),
                  let host = ProxyFormLogic.webSocketHost(from: headers.compactMapValues { $0 as? String }) else { return nil }
            wsHost = host
        }
        let isHy2 = proxyType == "hysteria2"
        let isHy1 = proxyType == "hysteria"
        let isSsr = proxyType == "ssr"
        let tlsTypes: Set<String> = ["vmess", "vless", "trojan", "hysteria2", "tuic", "hysteria", "anytls"]
        let wsOpts = FlClashJSON.dict(dict["ws-opts"]) ?? [:]
        let grpcOpts = FlClashJSON.dict(dict["grpc-opts"]) ?? [:]
        let h2Opts = FlClashJSON.dict(dict["h2-opts"]) ?? [:]
        let httpOpts = FlClashJSON.dict(dict["http-opts"]) ?? [:]
        let xhttpOpts = FlClashJSON.dict(dict["xhttp-opts"]) ?? [:]
        let pluginOpts = FlClashJSON.dict(dict["plugin-opts"]) ?? [:]
        let snellObfsOpts = FlClashJSON.dict(dict["obfs-opts"]) ?? [:]
        let realityOpts = FlClashJSON.dict(dict["reality-opts"]) ?? [:]
        let httpHeaders = FlClashJSON.stringMap(dict["headers"])
            .map { "\($0.key): \($0.value)" }.sorted().joined(separator: "\n")
        return CustomProxy(
            id: id,
            name: FlClashJSON.string(dict["name"]) ?? "",
            type: proxyType,
            server: FlClashJSON.string(dict["server"]) ?? "",
            port: FlClashJSON.int(dict["port"]) ?? 0,
            password: FlClashJSON.string(dict["password"]) ?? "",
            username: proxyType == "openvpn" ? "" : (FlClashJSON.string(dict["username"]) ?? ""),
            ports: FlClashJSON.string(dict["ports"]) ?? FlClashJSON.string(dict["port-range"]) ?? "",
            uuid: FlClashJSON.string(dict["uuid"]) ?? "",
            cipher: FlClashJSON.string(dict["cipher"]) ?? "",
            tls: FlClashJSON.bool(dict["tls"]) ?? false,
            sni: FlClashJSON.string(dict["servername"]) ?? FlClashJSON.string(dict["sni"]) ?? "",
            network: FlClashJSON.string(dict["network"]) ?? "",
            udp: FlClashJSON.bool(dict["udp"]) ?? false,
            ovpnProto: ["tcp", "tcp-client", "tcp4", "tcp4-client"].contains((FlClashJSON.string(dict["proto"]) ?? "").lowercased()) ? "tcp" : "udp",
            ovpnCa: FlClashJSON.string(dict["ca"]) ?? "",
            ovpnCert: FlClashJSON.string(dict["cert"]) ?? "",
            ovpnKey: FlClashJSON.string(dict["key"]) ?? "",
            ovpnTlsAuth: FlClashJSON.string(dict["tls-auth"]) ?? "",
            ovpnTlsCrypt: FlClashJSON.string(dict["tls-crypt"]) ?? "",
            ovpnTlsCryptV2: FlClashJSON.string(dict["tls-crypt-v2"]) ?? "",
            ovpnKeyDirection: FlClashJSON.string(dict["key-direction"]) ?? "",
            ovpnUsername: proxyType == "openvpn" ? (FlClashJSON.string(dict["username"]) ?? "") : "",
            ovpnDataCiphers: FlClashJSON.stringList(dict["data-ciphers"]).joined(separator: ", "),
            ovpnDataCiphersFallback: FlClashJSON.string(dict["data-ciphers-fallback"]) ?? "",
            ovpnAuth: FlClashJSON.string(dict["auth"]) ?? "",
            ovpnCompLzo: FlClashJSON.bool(dict["comp-lzo"]) ?? ["yes", "adaptive", "true", "1"].contains((FlClashJSON.string(dict["comp-lzo"]) ?? "").lowercased()),
            ovpnPing: FlClashJSON.int(dict["ping"]) ?? 0,
            ovpnPingRestart: FlClashJSON.int(dict["ping-restart"]) ?? 0,
            ovpnTranWindow: FlClashJSON.int(dict["tran-window"]) ?? 0,
            ovpnHandshakeTimeout: FlClashJSON.int(dict["handshake-timeout"]) ?? 0,
            ovpnMtu: FlClashJSON.int(dict["mtu"]) ?? 0,
            ovpnRemoteDnsResolve: FlClashJSON.bool(dict["remote-dns-resolve"]) ?? false,
            ovpnDns: FlClashJSON.stringList(dict["dns"]).joined(separator: ", "),
            dialerProxy: FlClashJSON.string(dict["dialer-proxy"]) ?? "",
            tfo: FlClashJSON.bool(dict["tfo"]) ?? false,
            mptcp: FlClashJSON.bool(dict["mptcp"]) ?? false,
            interfaceName: FlClashJSON.string(dict["interface-name"]) ?? "",
            routingMark: FlClashJSON.int(dict["routing-mark"]),
            ipVersion: FlClashJSON.string(dict["ip-version"]) ?? "",
            alterId: FlClashJSON.int(dict["alterId"]),
            flow: FlClashJSON.string(dict["flow"]) ?? "",
            encryption: FlClashJSON.string(dict["encryption"]) ?? "",
            token: FlClashJSON.string(dict["token"]) ?? "",
            hyObfs: isHy2 ? (FlClashJSON.string(dict["obfs"]) ?? "") : "",
            hyObfsPassword: FlClashJSON.string(dict["obfs-password"]) ?? "",
            hyUp: isHy2 ? (FlClashJSON.string(dict["up"]) ?? "") : "",
            hyDown: isHy2 ? (FlClashJSON.string(dict["down"]) ?? "") : "",
            hyHopInterval: isHy2 ? (FlClashJSON.string(dict["hop-interval"]) ?? "") : "",
            hysteriaUp: isHy1 ? (FlClashJSON.string(dict["up"]) ?? "") : "",
            hysteriaDown: isHy1 ? (FlClashJSON.string(dict["down"]) ?? "") : "",
            hysteriaAuth: isHy1 ? (FlClashJSON.string(dict["auth"]) ?? "") : "",
            hysteriaAuthStr: FlClashJSON.string(dict["auth-str"]) ?? "",
            hysteriaObfs: isHy1 ? (FlClashJSON.string(dict["obfs"]) ?? "") : "",
            hysteriaObfsProtocol: FlClashJSON.string(dict["obfs-protocol"]) ?? "",
            hysteriaProtocol: isHy1 ? (FlClashJSON.string(dict["protocol"]) ?? "") : "",
            hysteriaHopInterval: isHy1 ? FlClashJSON.int(dict["hop-interval"]) : nil,
            plugin: FlClashJSON.string(dict["plugin"]) ?? "",
            pluginMode: FlClashJSON.string(pluginOpts["mode"]) ?? "",
            pluginHost: FlClashJSON.string(pluginOpts["host"]) ?? "",
            pluginPath: FlClashJSON.string(pluginOpts["path"]) ?? "",
            pluginTls: FlClashJSON.bool(pluginOpts["tls"]) ?? false,
            udpOverTcp: FlClashJSON.bool(dict["udp-over-tcp"]) ?? false,
            ssClientFingerprint: proxyType == "ss" ? (FlClashJSON.string(dict["client-fingerprint"]) ?? "") : "",
            tlsEnabled: (proxyType == "socks5" || proxyType == "http") ? (FlClashJSON.bool(dict["tls"]) ?? false) : false,
            skipCertVerify: FlClashJSON.bool(dict["skip-cert-verify"]) ?? false,
            httpHeaders: proxyType == "http" ? httpHeaders : "",
            alpn: FlClashJSON.stringList(dict["alpn"]),
            fingerprint: FlClashJSON.string(dict["fingerprint"]) ?? "",
            clientFingerprint: (tlsTypes.contains(proxyType) || proxyType == "snell") ? (FlClashJSON.string(dict["client-fingerprint"]) ?? "") : "",
            certificate: FlClashJSON.string(dict["certificate"]) ?? "",
            privateKey: tlsTypes.contains(proxyType) || proxyType == "socks5" || proxyType == "http" ? (FlClashJSON.string(dict["private-key"]) ?? "") : "",
            nameCertVerify: FlClashJSON.string(dict["name-cert-verify"]) ?? "",
            realityPublicKey: FlClashJSON.string(realityOpts["public-key"]) ?? "",
            realityShortId: FlClashJSON.string(realityOpts["short-id"]) ?? "",
            realityMlkem: FlClashJSON.bool(realityOpts["support-x25519mlkem768"]) ?? false,
            wsPath: FlClashJSON.string(wsOpts["path"]) ?? "",
            wsHost: wsHost,
            wsMaxEarlyData: FlClashJSON.int(wsOpts["max-early-data"]),
            wsEarlyDataHeaderName: FlClashJSON.string(wsOpts["early-data-header-name"]) ?? "",
            httpMethod: FlClashJSON.string(httpOpts["method"]) ?? "",
            httpPath: FlClashJSON.stringList(httpOpts["path"]),
            h2Host: FlClashJSON.stringList(h2Opts["host"]),
            h2Path: FlClashJSON.string(h2Opts["path"]) ?? "",
            grpcServiceName: FlClashJSON.string(grpcOpts["grpc-service-name"]) ?? "",
            xhttpPath: FlClashJSON.string(xhttpOpts["path"]) ?? "",
            xhttpHost: FlClashJSON.string(xhttpOpts["host"]) ?? "",
            ssrProtocol: isSsr ? (FlClashJSON.string(dict["protocol"]) ?? "") : "",
            ssrObfs: isSsr ? (FlClashJSON.string(dict["obfs"]) ?? "") : "",
            ssrProtocolParam: FlClashJSON.string(dict["protocol-param"]) ?? "",
            ssrObfsParam: FlClashJSON.string(dict["obfs-param"]) ?? "",
            snellPsk: FlClashJSON.string(dict["psk"]) ?? "",
            snellVersion: FlClashJSON.int(dict["version"]),
            snellReuse: FlClashJSON.bool(dict["reuse"]) ?? false,
            snellObfsMode: FlClashJSON.string(snellObfsOpts["mode"]) ?? "",
            snellObfsHost: FlClashJSON.string(snellObfsOpts["host"]) ?? "",
            mieruTransport: FlClashJSON.string(dict["transport"]) ?? "",
            mieruMultiplexing: FlClashJSON.string(dict["multiplexing"]) ?? "",
            mieruHandshakeMode: FlClashJSON.string(dict["handshake-mode"]) ?? "",
            mieruTrafficPattern: FlClashJSON.string(dict["traffic-pattern"]) ?? "",
            sshPrivateKey: proxyType == "ssh" ? (FlClashJSON.string(dict["private-key"]) ?? "") : "",
            sshPrivateKeyPassphrase: FlClashJSON.string(dict["private-key-passphrase"]) ?? "",
            sshHostKey: FlClashJSON.stringList(dict["host-key"]),
            sshHostKeyAlgorithms: FlClashJSON.stringList(dict["host-key-algorithms"]),
            wgPrivateKey: proxyType == "wireguard" ? (FlClashJSON.string(dict["private-key"]) ?? "") : "",
            wgPublicKey: FlClashJSON.string(dict["public-key"]) ?? "",
            wgPreSharedKey: FlClashJSON.string(dict["pre-shared-key"]) ?? "",
            wgIp: proxyType == "wireguard" ? (FlClashJSON.string(dict["ip"]) ?? "") : "",
            wgIpv6: FlClashJSON.string(dict["ipv6"]) ?? "",
            wgAllowedIps: FlClashJSON.stringList(dict["allowed-ips"]),
            wgMtu: proxyType == "wireguard" ? FlClashJSON.int(dict["mtu"]) : nil,
            wgDns: proxyType == "wireguard" ? FlClashJSON.stringList(dict["dns"]) : [],
            wgPersistentKeepalive: FlClashJSON.int(dict["persistent-keepalive"]),
            wgRefreshServerIpInterval: FlClashJSON.int(dict["refresh-server-ip-interval"]),
            wgRemoteDnsResolve: proxyType == "wireguard" ? (FlClashJSON.bool(dict["remote-dns-resolve"]) ?? false) : false,
            congestionController: FlClashJSON.string(dict["congestion-controller"]) ?? "",
            sqQuicVersions: FlClashJSON.stringList(dict["quic-versions"]),
            sqUp: proxyType == "shadowquic" ? (FlClashJSON.string(dict["up"]) ?? "") : "",
            sqDown: proxyType == "shadowquic" ? (FlClashJSON.string(dict["down"]) ?? "") : "",
            sqUdpOverStream: FlClashJSON.bool(dict["udp-over-stream"]) ?? false,
            tuicIp: proxyType == "tuic" ? (FlClashJSON.string(dict["ip"]) ?? "") : "",
            anytlsClientMetadata: FlClashJSON.string(dict["client-metadata"]) ?? "",
            anytlsDisableReuse: FlClashJSON.bool(dict["disable-reuse"]) ?? false)
    }

    /// Write the current custom proxies into the active profile's YAML.
    /// saveActiveProfileYAML already performs live apply; do not apply twice,
    /// or overwrite a failed validation with a subsequent success message.
    @discardableResult
    private func bakeIntoProfile() async -> String? {
        guard var text = profileStore.activeProfileYAML() else {
            let issue = "节点已保存到本地库，但没有可写入的当前配置（先导入一个订阅）"
            message = issue
            return issue
        }
        text = CustomProxyStore.bakeCurrent(into: text)
        let outcome = await profileStore.saveActiveProfileYAML(text)
        message = outcome
        return ProxyFormLogic.profileSaveIssue(outcome)
    }

    /// The proxy as a JSON value, for validate.proxies. Per-type
    /// keys only, in lockstep with CustomProxy.yamlLines (v0.2.189,
    /// G28): an unknown key reaches the core parser as a note, so
    /// a leaked `uuid` / `tls` / `sni` on an openvpn node would
    /// muddy its validation.
    private func proxyJSONValue(_ proxy: CustomProxy) -> JSONValue {
        var dict: [String: JSONValue] = [
            "name": .string(proxy.name), "type": .string(proxy.type),
        ]
        // direct/reject carry no server/port in the core.
        if proxy.type != "direct" && proxy.type != "reject" {
            dict["server"] = .string(proxy.server)
            dict["port"] = .int(Int64(proxy.port))
        }
        switch proxy.type {
        case "openvpn":
            if proxy.ovpnProto.lowercased() == "tcp" { dict["proto"] = .string("tcp") }
            if !proxy.ovpnCa.isEmpty { dict["ca"] = .string(proxy.ovpnCa) }
            if !proxy.ovpnCert.isEmpty { dict["cert"] = .string(proxy.ovpnCert) }
            if !proxy.ovpnKey.isEmpty { dict["key"] = .string(proxy.ovpnKey) }
            if !proxy.ovpnTlsAuth.isEmpty { dict["tls-auth"] = .string(proxy.ovpnTlsAuth) }
            if !proxy.ovpnTlsCrypt.isEmpty { dict["tls-crypt"] = .string(proxy.ovpnTlsCrypt) }
            if !proxy.ovpnTlsCryptV2.isEmpty { dict["tls-crypt-v2"] = .string(proxy.ovpnTlsCryptV2) }
            if proxy.ovpnKeyDirection == "0" || proxy.ovpnKeyDirection == "1" {
                dict["key-direction"] = .string(proxy.ovpnKeyDirection)
            }
            if !proxy.ovpnUsername.isEmpty { dict["username"] = .string(proxy.ovpnUsername) }
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if !proxy.cipher.isEmpty { dict["cipher"] = .string(proxy.cipher) }
            let dataCiphers = CustomProxy.splitList(proxy.ovpnDataCiphers)
            if !dataCiphers.isEmpty { dict["data-ciphers"] = .array(dataCiphers.map(JSONValue.string)) }
            if !proxy.ovpnDataCiphersFallback.isEmpty { dict["data-ciphers-fallback"] = .string(proxy.ovpnDataCiphersFallback) }
            if !proxy.ovpnAuth.isEmpty { dict["auth"] = .string(proxy.ovpnAuth) }
            if proxy.ovpnCompLzo { dict["comp-lzo"] = .string("yes") }
            if proxy.ovpnPing > 0 { dict["ping"] = .int(Int64(proxy.ovpnPing)) }
            if proxy.ovpnPingRestart > 0 { dict["ping-restart"] = .int(Int64(proxy.ovpnPingRestart)) }
            if proxy.ovpnTranWindow > 0 { dict["tran-window"] = .int(Int64(proxy.ovpnTranWindow)) }
            if proxy.ovpnHandshakeTimeout > 0 { dict["handshake-timeout"] = .int(Int64(proxy.ovpnHandshakeTimeout)) }
            if proxy.ovpnMtu > 0 { dict["mtu"] = .int(Int64(proxy.ovpnMtu)) }
            if proxy.ovpnRemoteDnsResolve { dict["remote-dns-resolve"] = .bool(true) }
            let dns = CustomProxy.splitCommaList(proxy.ovpnDns)
            if !dns.isEmpty { dict["dns"] = .array(dns.map(JSONValue.string)) }
            dict["udp"] = .bool(true)
        case "ss":
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if !proxy.cipher.isEmpty { dict["cipher"] = .string(proxy.cipher) }
            if !proxy.plugin.isEmpty {
                dict["plugin"] = .string(proxy.plugin)
                var opts: [String: JSONValue] = [:]
                if !proxy.pluginMode.isEmpty { opts["mode"] = .string(proxy.pluginMode) }
                if !proxy.pluginHost.isEmpty { opts["host"] = .string(proxy.pluginHost) }
                if !proxy.pluginPath.isEmpty { opts["path"] = .string(proxy.pluginPath) }
                if proxy.pluginTls { opts["tls"] = .bool(true) }
                if !opts.isEmpty { dict["plugin-opts"] = .object(opts) }
            }
            if proxy.udpOverTcp { dict["udp-over-tcp"] = .bool(true) }
            if !proxy.ssClientFingerprint.isEmpty { dict["client-fingerprint"] = .string(proxy.ssClientFingerprint) }
        case "vmess":
            if !proxy.uuid.isEmpty { dict["uuid"] = .string(proxy.uuid) }
            if let alterId = proxy.alterId { dict["alterId"] = .int(Int64(alterId)) }
            if !proxy.cipher.isEmpty { dict["cipher"] = .string(proxy.cipher) }
            if proxy.tls { dict["tls"] = .bool(true) }
            if !proxy.sni.isEmpty { dict["servername"] = .string(proxy.sni) }
            if !proxy.network.isEmpty { dict["network"] = .string(proxy.network) }
            addTransportJSON(&dict, proxy)
            addTlsJSON(&dict, proxy)
        case "vless":
            if !proxy.uuid.isEmpty { dict["uuid"] = .string(proxy.uuid) }
            if !proxy.flow.isEmpty { dict["flow"] = .string(proxy.flow) }
            if !proxy.encryption.isEmpty { dict["encryption"] = .string(proxy.encryption) }
            if proxy.tls { dict["tls"] = .bool(true) }
            if !proxy.sni.isEmpty { dict["servername"] = .string(proxy.sni) }
            if !proxy.network.isEmpty { dict["network"] = .string(proxy.network) }
            addTransportJSON(&dict, proxy)
            addTlsJSON(&dict, proxy)
        case "trojan":
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if !proxy.sni.isEmpty { dict["sni"] = .string(proxy.sni) }
            if !proxy.network.isEmpty { dict["network"] = .string(proxy.network) }
            addTransportJSON(&dict, proxy)
            addTlsJSON(&dict, proxy)
        case "socks5":
            if !proxy.username.isEmpty { dict["username"] = .string(proxy.username) }
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if proxy.tlsEnabled { dict["tls"] = .bool(true) }
            // socks5 does NOT read `sni` (parse.rs forces
            // server_name empty) — no sni key here, unlike http.
            addTlsJSON(&dict, proxy, plain: true)
        case "http":
            if !proxy.username.isEmpty { dict["username"] = .string(proxy.username) }
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if proxy.tlsEnabled { dict["tls"] = .bool(true) }
            if !proxy.sni.isEmpty { dict["sni"] = .string(proxy.sni) }
            addTlsJSON(&dict, proxy, plain: true)
            let headers = CustomProxy.parseHeaderLines(proxy.httpHeaders)
            if !headers.isEmpty {
                dict["headers"] = .object(Dictionary(uniqueKeysWithValues: headers.map { ($0.0, JSONValue.string($0.1)) }))
            }
        case "hysteria2":
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if !proxy.sni.isEmpty { dict["sni"] = .string(proxy.sni) }
            if !proxy.ports.isEmpty { dict["ports"] = .string(proxy.ports) }
            if !proxy.hyObfs.isEmpty { dict["obfs"] = .string(proxy.hyObfs) }
            if !proxy.hyObfsPassword.isEmpty { dict["obfs-password"] = .string(proxy.hyObfsPassword) }
            if !proxy.hyUp.isEmpty { dict["up"] = .string(proxy.hyUp) }
            if !proxy.hyDown.isEmpty { dict["down"] = .string(proxy.hyDown) }
            if !proxy.hyHopInterval.isEmpty { dict["hop-interval"] = .string(proxy.hyHopInterval) }
            addTlsJSON(&dict, proxy)
        case "tuic":
            if !proxy.token.isEmpty { dict["token"] = .string(proxy.token) }
            if !proxy.uuid.isEmpty { dict["uuid"] = .string(proxy.uuid) }
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if !proxy.sni.isEmpty { dict["sni"] = .string(proxy.sni) }
            if !proxy.tuicIp.isEmpty { dict["ip"] = .string(proxy.tuicIp) }
            if !proxy.congestionController.isEmpty { dict["congestion-controller"] = .string(proxy.congestionController) }
            addTlsJSON(&dict, proxy)
        case "wireguard":
            if !proxy.wgPrivateKey.isEmpty { dict["private-key"] = .string(proxy.wgPrivateKey) }
            if !proxy.wgPublicKey.isEmpty { dict["public-key"] = .string(proxy.wgPublicKey) }
            if !proxy.wgPreSharedKey.isEmpty { dict["pre-shared-key"] = .string(proxy.wgPreSharedKey) }
            if !proxy.wgIp.isEmpty { dict["ip"] = .string(proxy.wgIp) }
            if !proxy.wgIpv6.isEmpty { dict["ipv6"] = .string(proxy.wgIpv6) }
            if !proxy.wgAllowedIps.isEmpty { dict["allowed-ips"] = .array(proxy.wgAllowedIps.map(JSONValue.string)) }
            if let wgMtu = proxy.wgMtu { dict["mtu"] = .int(Int64(wgMtu)) }
            if !proxy.wgDns.isEmpty { dict["dns"] = .array(proxy.wgDns.map(JSONValue.string)) }
            if let v = proxy.wgPersistentKeepalive { dict["persistent-keepalive"] = .int(Int64(v)) }
            if let v = proxy.wgRefreshServerIpInterval { dict["refresh-server-ip-interval"] = .int(Int64(v)) }
            if proxy.wgRemoteDnsResolve { dict["remote-dns-resolve"] = .bool(true) }
        case "hysteria":
            if !proxy.ports.isEmpty { dict["ports"] = .string(proxy.ports) }
            if !proxy.hysteriaProtocol.isEmpty { dict["protocol"] = .string(proxy.hysteriaProtocol) }
            if !proxy.hysteriaObfsProtocol.isEmpty { dict["obfs-protocol"] = .string(proxy.hysteriaObfsProtocol) }
            if !proxy.hysteriaUp.isEmpty { dict["up"] = .string(proxy.hysteriaUp) }
            if !proxy.hysteriaDown.isEmpty { dict["down"] = .string(proxy.hysteriaDown) }
            if !proxy.hysteriaAuth.isEmpty { dict["auth"] = .string(proxy.hysteriaAuth) }
            if !proxy.hysteriaAuthStr.isEmpty { dict["auth-str"] = .string(proxy.hysteriaAuthStr) }
            if !proxy.hysteriaObfs.isEmpty { dict["obfs"] = .string(proxy.hysteriaObfs) }
            if !proxy.sni.isEmpty { dict["sni"] = .string(proxy.sni) }
            addTlsJSON(&dict, proxy)
        case "ssr":
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if !proxy.cipher.isEmpty { dict["cipher"] = .string(proxy.cipher) }
            if !proxy.ssrObfs.isEmpty { dict["obfs"] = .string(proxy.ssrObfs) }
            if !proxy.ssrObfsParam.isEmpty { dict["obfs-param"] = .string(proxy.ssrObfsParam) }
            if !proxy.ssrProtocol.isEmpty { dict["protocol"] = .string(proxy.ssrProtocol) }
            if !proxy.ssrProtocolParam.isEmpty { dict["protocol-param"] = .string(proxy.ssrProtocolParam) }
        case "snell":
            if !proxy.snellPsk.isEmpty { dict["psk"] = .string(proxy.snellPsk) }
            if let v = proxy.snellVersion { dict["version"] = .int(Int64(v)) }
            if proxy.snellReuse { dict["reuse"] = .bool(true) }
            if !proxy.clientFingerprint.isEmpty { dict["client-fingerprint"] = .string(proxy.clientFingerprint) }
            if !proxy.snellObfsMode.isEmpty || !proxy.snellObfsHost.isEmpty {
                var opts: [String: JSONValue] = [:]
                if !proxy.snellObfsMode.isEmpty { opts["mode"] = .string(proxy.snellObfsMode) }
                if !proxy.snellObfsHost.isEmpty { opts["host"] = .string(proxy.snellObfsHost) }
                dict["obfs-opts"] = .object(opts)
            }
        case "mieru":
            if !proxy.mieruTransport.isEmpty { dict["transport"] = .string(proxy.mieruTransport) }
            if !proxy.username.isEmpty { dict["username"] = .string(proxy.username) }
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if !proxy.ports.isEmpty { dict["port-range"] = .string(proxy.ports) }
            if !proxy.mieruMultiplexing.isEmpty { dict["multiplexing"] = .string(proxy.mieruMultiplexing) }
            if !proxy.mieruHandshakeMode.isEmpty { dict["handshake-mode"] = .string(proxy.mieruHandshakeMode) }
            if !proxy.mieruTrafficPattern.isEmpty { dict["traffic-pattern"] = .string(proxy.mieruTrafficPattern) }
        case "ssh":
            if !proxy.username.isEmpty { dict["username"] = .string(proxy.username) }
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if !proxy.sshPrivateKey.isEmpty { dict["private-key"] = .string(proxy.sshPrivateKey) }
            if !proxy.sshPrivateKeyPassphrase.isEmpty { dict["private-key-passphrase"] = .string(proxy.sshPrivateKeyPassphrase) }
            if !proxy.sshHostKey.isEmpty { dict["host-key"] = .array(proxy.sshHostKey.map(JSONValue.string)) }
            if !proxy.sshHostKeyAlgorithms.isEmpty { dict["host-key-algorithms"] = .array(proxy.sshHostKeyAlgorithms.map(JSONValue.string)) }
        case "shadowquic":
            if !proxy.username.isEmpty { dict["username"] = .string(proxy.username) }
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if !proxy.sni.isEmpty { dict["sni"] = .string(proxy.sni) }
            if !proxy.alpn.isEmpty { dict["alpn"] = .array(proxy.alpn.map(JSONValue.string)) }
            if !proxy.sqQuicVersions.isEmpty { dict["quic-versions"] = .array(proxy.sqQuicVersions.map(JSONValue.string)) }
            if proxy.sqUdpOverStream { dict["udp-over-stream"] = .bool(true) }
            if !proxy.congestionController.isEmpty { dict["congestion-controller"] = .string(proxy.congestionController) }
            if !proxy.sqUp.isEmpty { dict["up"] = .string(proxy.sqUp) }
            if !proxy.sqDown.isEmpty { dict["down"] = .string(proxy.sqDown) }
        case "anytls":
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if !proxy.sni.isEmpty { dict["sni"] = .string(proxy.sni) }
            if !proxy.anytlsClientMetadata.isEmpty { dict["client-metadata"] = .string(proxy.anytlsClientMetadata) }
            if proxy.anytlsDisableReuse { dict["disable-reuse"] = .bool(true) }
            addTlsJSON(&dict, proxy)
        case "direct", "reject":
            break
        default:
            if !proxy.password.isEmpty { dict["password"] = .string(proxy.password) }
            if !proxy.uuid.isEmpty { dict["uuid"] = .string(proxy.uuid) }
            if !proxy.cipher.isEmpty { dict["cipher"] = .string(proxy.cipher) }
            if proxy.tls { dict["tls"] = .bool(true) }
            if !proxy.sni.isEmpty { dict["sni"] = .string(proxy.sni) }
            if !proxy.network.isEmpty { dict["network"] = .string(proxy.network) }
        }
        // CommonOpts (parse.rs common_opts) — every real proxy
        // type reads these; direct/reject do not.
        if proxy.type != "direct" && proxy.type != "reject" {
            if proxy.tfo { dict["tfo"] = .bool(true) }
            if proxy.mptcp { dict["mptcp"] = .bool(true) }
            if !proxy.interfaceName.isEmpty { dict["interface-name"] = .string(proxy.interfaceName) }
            if let routingMark = proxy.routingMark { dict["routing-mark"] = .int(Int64(routingMark)) }
            if !proxy.ipVersion.isEmpty { dict["ip-version"] = .string(proxy.ipVersion) }
            if !proxy.dialerProxy.isEmpty { dict["dialer-proxy"] = .string(proxy.dialerProxy) }
        }
        if proxy.udp { dict["udp"] = .bool(true) }
        return .object(dict)
    }

    /// TlsOpts keys for validate.proxies (parse/tls.rs).
    /// `plain` is the socks5/http shape (plain_tls): no alpn /
    /// client-fingerprint / reality-opts — the core IGNORES
    /// those keys there.
    private func addTlsJSON(_ dict: inout [String: JSONValue], _ proxy: CustomProxy, plain: Bool = false) {
        if !plain, !proxy.alpn.isEmpty { dict["alpn"] = .array(proxy.alpn.map(JSONValue.string)) }
        if proxy.skipCertVerify { dict["skip-cert-verify"] = .bool(true) }
        if !proxy.fingerprint.isEmpty { dict["fingerprint"] = .string(proxy.fingerprint) }
        if !proxy.certificate.isEmpty { dict["certificate"] = .string(proxy.certificate) }
        if !proxy.privateKey.isEmpty { dict["private-key"] = .string(proxy.privateKey) }
        if !proxy.nameCertVerify.isEmpty { dict["name-cert-verify"] = .string(proxy.nameCertVerify) }
        if !plain {
            if !proxy.clientFingerprint.isEmpty { dict["client-fingerprint"] = .string(proxy.clientFingerprint) }
            if !proxy.realityPublicKey.isEmpty {
                var reality: [String: JSONValue] = ["public-key": .string(proxy.realityPublicKey)]
                if !proxy.realityShortId.isEmpty { reality["short-id"] = .string(proxy.realityShortId) }
                if proxy.realityMlkem { reality["support-x25519mlkem768"] = .bool(true) }
                dict["reality-opts"] = .object(reality)
            }
        }
    }

    /// Transport sub-option blocks for validate.proxies
    /// (parse.rs transport): nested ws-opts / grpc-opts /
    /// h2-opts / http-opts / xhttp-opts, never top-level
    /// ws-path / ws-headers (the core ignores those).
    private func addTransportJSON(_ dict: inout [String: JSONValue], _ proxy: CustomProxy) {
        switch proxy.network.lowercased() {
        case "ws", "httpupgrade":
            var opts: [String: JSONValue] = [:]
            if !proxy.wsPath.isEmpty { opts["path"] = .string(proxy.wsPath) }
            if !proxy.wsHost.isEmpty { opts["headers"] = .object(["Host": .string(proxy.wsHost)]) }
            if let v = proxy.wsMaxEarlyData { opts["max-early-data"] = .int(Int64(v)) }
            if !proxy.wsEarlyDataHeaderName.isEmpty { opts["early-data-header-name"] = .string(proxy.wsEarlyDataHeaderName) }
            if !opts.isEmpty { dict["ws-opts"] = .object(opts) }
        case "grpc":
            if !proxy.grpcServiceName.isEmpty {
                dict["grpc-opts"] = .object(["grpc-service-name": .string(proxy.grpcServiceName)])
            }
        case "h2":
            var opts: [String: JSONValue] = [:]
            if !proxy.h2Host.isEmpty { opts["host"] = .array(proxy.h2Host.map(JSONValue.string)) }
            if !proxy.h2Path.isEmpty { opts["path"] = .string(proxy.h2Path) }
            if !opts.isEmpty { dict["h2-opts"] = .object(opts) }
        case "http":
            var opts: [String: JSONValue] = [:]
            if !proxy.httpMethod.isEmpty { opts["method"] = .string(proxy.httpMethod) }
            if !proxy.httpPath.isEmpty { opts["path"] = .array(proxy.httpPath.map(JSONValue.string)) }
            if !opts.isEmpty { dict["http-opts"] = .object(opts) }
        case "xhttp":
            var opts: [String: JSONValue] = [:]
            if !proxy.xhttpPath.isEmpty { opts["path"] = .string(proxy.xhttpPath) }
            if !proxy.xhttpHost.isEmpty { opts["host"] = .string(proxy.xhttpHost) }
            if !opts.isEmpty { dict["xhttp-opts"] = .object(opts) }
        default:
            break
        }
    }
}

// Batch editing is presented by LibraryTextEditorPage; decoding, validation,
// raw preservation and persistence remain in CustomProxiesView above.

// MARK: - OpenVPN import (.ovpn file + openvpn:// link, v0.2.155)

/// Parses .ovpn profiles into a CustomProxy (type openvpn).
///
/// The accepted `openvpn://` forms (researched 2026-11-28; there
/// is NO standard for embedding a config or credentials in the
/// URL itself):
/// 1. `openvpn://import-profile/<https-url>` — the official
///    OpenVPN Connect form (Access Server 2.11+ token URL): the
///    inner https URL serves a .ovpn file, which is downloaded
///    and parsed.
/// 2. A plain `https://…` / `http://…` URL — OpenVPN Connect
///    "Import from URL": the URL serves a .ovpn file.
/// 3. `openvpn://<base64>` — BEST-EFFORT only: base64 / base64url
///    of .ovpn text. No official standard documents this form;
///    it is accepted as a fallback and the error message says so.
/// 4. Raw .ovpn text pasted into the link field (multi-line,
///    has a `remote` line) — parsed directly.
///
/// Flow: parse → the caller opens CustomProxyFormView prefilled
/// (type openvpn) with the warnings, so the user reviews, fills
/// username/password if needed, and saves. Save runs the existing
/// `validate.proxies` path — a failed validation keeps the form
/// open with the core's error. Only an unbuildable profile is a
/// hard error (empty content, no `remote`, download failure,
/// invalid link); everything else is a warning shown in the form
/// (missing CA, file-referenced CA/cert/key, auth-user-pass
/// without credentials, ignored directives) — never silently
/// dropped.
enum OpenVPNImport {
    struct Result {
        var proxy: CustomProxy
        var warnings: [String]
    }

    enum ImportError: Error, LocalizedError {
        case emptyFile
        case noRemote
        case invalidLink
        case downloadFailed(String)
        case notOvpnText

        var errorDescription: String? {
            switch self {
            case .emptyFile:
                return "文件为空"
            case .noRemote:
                return "没有找到 remote（服务器地址），不是有效的 .ovpn 文件"
            case .invalidLink:
                return "链接无效：支持 openvpn://import-profile/<https 链接>、https://… .ovpn 直链、openvpn://<base64 配置>，或直接粘贴 .ovpn 文本"
            case .downloadFailed(let detail):
                return "下载失败：\(detail)"
            case .notOvpnText:
                return "下载的内容不是有效的 .ovpn 文件"
            }
        }
    }

    /// Import from a link (the four accepted forms above).
    static func importLink(_ rawLink: String) async throws -> Result {
        let link = rawLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty else { throw ImportError.invalidLink }
        // Raw .ovpn text pasted into the field. No newline
        // requirement (v0.2.155 audit N8): a one-line paste such
        // as `remote vpn.example.com 1194` is still a profile —
        // looksLikeOvpn is the discriminator, a URL never has a
        // line starting with `remote`.
        if looksLikeOvpn(link) {
            return try parseOvpn(link)
        }
        if link.hasPrefix("openvpn://") {
            let rest = String(link.dropFirst("openvpn://".count))
            if rest.hasPrefix("import-profile/") {
                var inner = String(rest.dropFirst("import-profile/".count))
                if let decoded = inner.removingPercentEncoding { inner = decoded }
                guard let url = URL(string: inner),
                      url.scheme == "https" || url.scheme == "http" else {
                    throw ImportError.invalidLink
                }
                let text = try await downloadOvpn(from: url)
                return try parseOvpn(text, suggestedName: url.deletingPathExtension().lastPathComponent)
            }
            // `openvpn://https://…` (no import-profile prefix):
            // treat as a plain profile URL.
            if rest.hasPrefix("https://") || rest.hasPrefix("http://"),
               let url = URL(string: rest) {
                let text = try await downloadOvpn(from: url)
                return try parseOvpn(text, suggestedName: url.deletingPathExtension().lastPathComponent)
            }
            // Best-effort base64 of .ovpn text (no official
            // standard — see the header comment).
            if let data = decodeBase64Flexible(rest),
               let text = String(data: data, encoding: .utf8),
               looksLikeOvpn(text) {
                return try parseOvpn(text)
            }
            throw ImportError.invalidLink
        }
        if link.hasPrefix("https://") || link.hasPrefix("http://") {
            guard let url = URL(string: link) else { throw ImportError.invalidLink }
            let text = try await downloadOvpn(from: url)
            return try parseOvpn(text, suggestedName: url.deletingPathExtension().lastPathComponent)
        }
        throw ImportError.invalidLink
    }

    /// Does this text look like a .ovpn profile? At least one
    /// directive line whose first token is `remote`.
    static func looksLikeOvpn(_ text: String) -> Bool {
        text.components(separatedBy: "\n").contains { line in
            tokenize(stripComment(line)).first?.lowercased() == "remote"
        }
    }

    /// Download a .ovpn file: 2xx only, HTML error pages
    /// rejected (same as the SettingsView provider URL import),
    /// UTF-8 text, and it must look like a profile.
    private static func downloadOvpn(from url: URL) async throws -> String {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(from: url)
        } catch {
            throw ImportError.downloadFailed(error.localizedDescription)
        }
        // v0.2.155 audit N7: report the status code, and report
        // an empty body as empty — neither is "异常状态".
        guard let http = response as? HTTPURLResponse else {
            throw ImportError.downloadFailed("服务器返回异常状态")
        }
        guard (200...299).contains(http.statusCode) else {
            throw ImportError.downloadFailed("服务器返回状态码 \(http.statusCode)")
        }
        guard !data.isEmpty else {
            throw ImportError.downloadFailed("服务器返回了空内容")
        }
        if let contentType = http.value(forHTTPHeaderField: "Content-Type"),
           contentType.lowercased().contains("text/html") {
            throw ImportError.downloadFailed("服务器返回的是网页，不是 .ovpn 文件")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw ImportError.notOvpnText
        }
        guard looksLikeOvpn(text) else { throw ImportError.notOvpnText }
        return text
    }

    /// Base64 or base64url, padding optional, inner whitespace
    /// tolerated.
    private static func decodeBase64Flexible(_ text: String) -> Data? {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        cleaned = cleaned.filter { !$0.isWhitespace }
        guard !cleaned.isEmpty else { return nil }
        let remainder = cleaned.count % 4
        if remainder == 1 { return nil }
        if remainder != 0 { cleaned += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: cleaned)
    }

    /// Parse .ovpn text into a prefilled openvpn proxy.
    /// `suggestedName` is the file stem for file imports (or
    /// empty — the remote host is used then). Throws only when
    /// no node can be built at all (empty content / no remote).
    static func parseOvpn(_ text: String, suggestedName: String = "") throws -> Result {
        // Strip a UTF-8 BOM; split on \n and trim \r (CRLF).
        let cleaned = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        guard !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ImportError.emptyFile
        }
        var remotes: [(host: String, port: Int?, proto: String?)] = []
        var portDirective: Int?
        var protoDirective: String?
        var dev: String?
        var caBlock = ""
        var certBlock = ""
        var keyBlock = ""
        var tlsAuthBlock = ""
        var tlsCryptBlock = ""
        var tlsCryptV2Block = ""
        var keyDirection = ""
        var fileRefs: [(label: String, file: String)] = []
        var authUserPass = false
        var authUserPassFile: String?
        var cipher = ""
        var dataCiphers = ""
        var dataCiphersFallback = ""
        var auth = ""
        var compLzo = false
        var ping = 0
        var pingRestart = 0
        var tranWindow = 0
        var handshakeTimeout = 0
        var mtu = 0
        var dns: [String] = []
        var ignored: [String] = []
        var intWarnings: [String] = []

        func noteIgnored(_ key: String) {
            if !ignored.contains(key) { ignored.append(key) }
        }

        // Walk the lines; inline blocks (<ca>…</ca> etc.) are
        // captured verbatim, everything else is a directive.
        // A <connection> block's inner lines are directives too
        // (its remotes count toward first-wins).
        let lines = cleaned.components(separatedBy: "\n")
        var index = 0
        while index < lines.count {
            let rawLine = lines[index].trimmingCharacters(in: .whitespacesAndNewlines)
            index += 1
            guard !rawLine.isEmpty else { continue }
            // A trailing comment after the tag still opens the
            // block (v0.2.155 audit N8): `<ca> # comment`.
            let tagLine = stripComment(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if tagLine.hasPrefix("<"), tagLine.hasSuffix(">"), !tagLine.hasPrefix("</") {
                let tag = String(tagLine.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces).lowercased()
                var blockLines: [String] = []
                var closed = false
                while index < lines.count {
                    let inner = lines[index].trimmingCharacters(in: .whitespacesAndNewlines)
                    index += 1
                    // A trailing comment after the closing tag
                    // still closes the block (v0.2.155 audit N6).
                    if stripComment(inner).trimmingCharacters(in: .whitespaces).lowercased() == "</\(tag)>" {
                        closed = true
                        break
                    }
                    blockLines.append(inner)
                }
                // An unclosed block swallows the rest of the file
                // into the block (directives after it included) —
                // never silently: warn, so the user sees why the
                // node may be missing a remote or credentials.
                if !closed {
                    intWarnings.append("「<\(tag)>」块没有闭合，其后的内容已全部并入该块")
                }
                let block = blockLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                switch tag {
                case "ca": caBlock = block
                case "cert": certBlock = block
                case "key": keyBlock = block
                case "tls-auth": tlsAuthBlock = block
                case "tls-crypt": tlsCryptBlock = block
                case "tls-crypt-v2": tlsCryptV2Block = block
                case "connection": break // handled below
                case "pkcs12":
                    noteIgnored("pkcs12")
                default:
                    noteIgnored("<\(tag)>")
                }
                // A <connection> block's lines are directives, so
                // re-run them through the directive parser.
                if tag == "connection" {
                    for inner in blockLines {
                        parseDirectiveLine(inner, into: &remotes, portDirective: &portDirective, protoDirective: &protoDirective, dev: &dev, fileRefs: &fileRefs, keyDirection: &keyDirection, authUserPass: &authUserPass, authUserPassFile: &authUserPassFile, cipher: &cipher, dataCiphers: &dataCiphers, dataCiphersFallback: &dataCiphersFallback, auth: &auth, compLzo: &compLzo, ping: &ping, pingRestart: &pingRestart, tranWindow: &tranWindow, handshakeTimeout: &handshakeTimeout, mtu: &mtu, dns: &dns, ignored: &ignored, intWarnings: &intWarnings)
                    }
                }
                continue
            }
            parseDirectiveLine(rawLine, into: &remotes, portDirective: &portDirective, protoDirective: &protoDirective, dev: &dev, fileRefs: &fileRefs, keyDirection: &keyDirection, authUserPass: &authUserPass, authUserPassFile: &authUserPassFile, cipher: &cipher, dataCiphers: &dataCiphers, dataCiphersFallback: &dataCiphersFallback, auth: &auth, compLzo: &compLzo, ping: &ping, pingRestart: &pingRestart, tranWindow: &tranWindow, handshakeTimeout: &handshakeTimeout, mtu: &mtu, dns: &dns, ignored: &ignored, intWarnings: &intWarnings)
        }

        guard let firstRemote = remotes.first else { throw ImportError.noRemote }
        // `remote [host] 1194 udp`: the host may be bracketed
        // IPv6 ([2001:db8::1]) — the core takes the bare address.
        let host = firstRemote.host.hasPrefix("[") && firstRemote.host.hasSuffix("]")
            ? String(firstRemote.host.dropFirst().dropLast()) : firstRemote.host
        let port = firstRemote.port ?? portDirective ?? 1194

        var warnings: [String] = []
        if remotes.count > 1 {
            warnings.append("文件中有 \(remotes.count) 个 remote，只用了第一个（\(host):\(port)），其余的已忽略")
        }
        // Proto: the core only accepts udp / tcp (openvpn.rs) —
        // udp6/tcp6 are mapped with a warning, tcp-server is a
        // server config (warned, treated as tcp).
        let rawProto = (firstRemote.proto ?? protoDirective ?? "udp").lowercased()
        var proto = "udp"
        switch rawProto {
        case "udp", "udp4": proto = "udp"
        case "udp6":
            proto = "udp"
            warnings.append("proto udp6 不受核心支持，已按 udp 导入")
        case "tcp", "tcp-client", "tcp4", "tcp4-client", "tcp6", "tcp6-client":
            proto = "tcp"
            if rawProto.contains("6") {
                warnings.append("proto \(rawProto) 不受核心支持，已按 tcp 导入")
            }
        case "tcp-server":
            proto = "tcp"
            warnings.append("这是服务器端配置（proto tcp-server），已按客户端导入，可能无法连接")
        default:
            warnings.append("proto \(rawProto) 不受支持，已按 udp 导入")
        }
        // A `proto` directive that loses to the remote line's
        // own proto is dropped, not silently (v0.2.155 audit
        // N5): in OpenVPN the remote's proto wins, but the user
        // should know the directive was ignored.
        if let remoteProto = firstRemote.proto, let directive = protoDirective,
           remoteProto.lowercased() != directive.lowercased() {
            warnings.append("remote 自带协议 \(remoteProto)，忽略了 proto 指令的 \(directive)")
        }
        if let dev, !dev.isEmpty {
            if dev.lowercased() != "tun" {
                warnings.append("dev \(dev) 不受核心支持（仅支持 tun），已按 tun 导入")
            }
        }
        // Cipher / auth allow-lists (v0.2.155 audit N1 — core
        // openvpn.rs OPENVPN_CIPHERS / OPENVPN_AUTHS at faaadad,
        // with the core's normalization: cipher trim + upper,
        // "" → AES-128-GCM, "AES-CBC" → AES-128-CBC; auth trim +
        // upper, "" → SHA256, "SHA-1" → SHA1). cipher/auth ARE
        // caught by validate.proxies at save, but the import
        // should name the bad value up front. data-ciphers
        // entries and data-ciphers-fallback are NEVER validated
        // by the core (stored verbatim), so an invalid one passes
        // save and only fails at tunnel connect — warn here.
        let supportedCiphers: Set<String> = ["AES-128-GCM", "AES-192-GCM", "AES-256-GCM", "AES-128-CBC", "AES-192-CBC", "AES-256-CBC", "CHACHA20-POLY1305"]
        let supportedAuths: Set<String> = ["MD5", "SHA1", "SHA256", "SHA384", "SHA512"]
        let cipherValue = cipher.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !cipherValue.isEmpty {
            let normalized = cipherValue == "AES-CBC" ? "AES-128-CBC" : cipherValue
            if !supportedCiphers.contains(normalized) {
                warnings.append("cipher「\(cipher)」不受核心支持，保存时会校验失败")
            }
        }
        let authValue = auth.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !authValue.isEmpty {
            let normalized = authValue == "SHA-1" ? "SHA1" : authValue
            if !supportedAuths.contains(normalized) {
                warnings.append("auth「\(auth)」不受核心支持，保存时会校验失败")
            }
        }
        for bad in dataCiphers.components(separatedBy: CharacterSet(charactersIn: ":,")) {
            let entry = bad.trimmingCharacters(in: .whitespacesAndNewlines)
            if !entry.isEmpty && !supportedCiphers.contains(entry.uppercased()) {
                warnings.append("data-ciphers 中的「\(entry)」不受核心支持，核心保存时不校验，连接时可能失败")
            }
        }
        let fallbackValue = dataCiphersFallback.trimmingCharacters(in: .whitespacesAndNewlines)
        if !fallbackValue.isEmpty && !supportedCiphers.contains(fallbackValue.uppercased()) {
            warnings.append("data-ciphers-fallback「\(dataCiphersFallback)」不受核心支持，核心保存时不校验，连接时可能失败")
        }
        // key-direction other than 0/1 is dropped by
        // proxyJSONValue/yamlLines before validation ever sees
        // it (audit N2) — warn at parse time instead of silently
        // saving a node that differs from the .ovpn.
        if !keyDirection.isEmpty && keyDirection != "0" && keyDirection != "1" {
            warnings.append("key-direction「\(keyDirection)」不受核心支持（仅支持 0 / 1），已忽略")
        }
        // tls mutual exclusion (audit N3): the core rejects it
        // at save, but the import should name the conflict.
        if !tlsAuthBlock.isEmpty && !tlsCryptBlock.isEmpty {
            warnings.append("tls-auth 与 tls-crypt 不能同时设置，保存时会校验失败")
        }
        if !tlsCryptV2Block.isEmpty && (!tlsAuthBlock.isEmpty || !tlsCryptBlock.isEmpty) {
            warnings.append("tls-crypt-v2 不能与 tls-auth / tls-crypt 同时设置，保存时会校验失败")
        }
        // File-referenced credentials: the files are not here,
        // so the field stays empty for the user to paste in the
        // form (never a silent drop).
        for ref in fileRefs {
            // v0.2.155 audit N5: when the directive AND its inline
            // block are both present, the block supplies the value
            // — the file-ref warning would be spurious.
            let hasInline: Bool
            switch ref.label {
            case "CA": hasInline = !caBlock.isEmpty
            case "客户端证书": hasInline = !certBlock.isEmpty
            case "客户端密钥": hasInline = !keyBlock.isEmpty
            case "tls-auth": hasInline = !tlsAuthBlock.isEmpty
            case "tls-crypt": hasInline = !tlsCryptBlock.isEmpty
            default: hasInline = !tlsCryptV2Block.isEmpty
            }
            if !hasInline {
                warnings.append("\(ref.label)是文件引用「\(ref.file)」，未导入——请在表单中粘贴证书内容")
            }
        }
        // Credentials: a file-referenced item counts as present
        // for the checks below — the file-ref warning above
        // already tells the user to paste it, so the missing-CA
        // warning must not double-fire (audit N4), and a lone
        // cert or lone key must warn: the core requires the pair
        // (audit N3 — neither branch fired for cert-without-key).
        let hasCa = !caBlock.isEmpty || fileRefs.contains { $0.label == "CA" }
        let hasCert = !certBlock.isEmpty || fileRefs.contains { $0.label == "客户端证书" }
        let hasKey = !keyBlock.isEmpty || fileRefs.contains { $0.label == "客户端密钥" }
        if !hasCa {
            warnings.append("没有 CA 证书：请在表单中粘贴 CA 证书，否则保存时会校验失败")
        }
        if hasCert != hasKey {
            warnings.append("证书与密钥不完整：只导入了\(hasCert ? "证书" : "密钥")，两者必须成对填写")
        }
        if authUserPass, !hasCert, !hasKey {
            if let file = authUserPassFile {
                warnings.append("需要用户名和密码（auth-user-pass 来自文件 \(file)）：请在表单中填写")
            } else {
                warnings.append("需要用户名和密码（auth-user-pass）：请在表单中填写")
            }
        } else if !hasCert, !hasKey {
            warnings.append("没有认证信息：请填写证书 + 密钥，或在表单中填写用户名（需 auth-user-pass）")
        }
        warnings.append(contentsOf: intWarnings)
        if !ignored.isEmpty {
            let shown = ignored.prefix(8).joined(separator: "、")
            let extra = ignored.count > 8 ? " 等 \(ignored.count) 条" : ""
            warnings.append("已忽略 \(ignored.count) 条本应用不支持的指令：\(shown)\(extra)")
        }

        var proxy = CustomProxy()
        let name = suggestedName.trimmingCharacters(in: .whitespacesAndNewlines)
        proxy.name = name.isEmpty ? host : name
        proxy.type = "openvpn"
        proxy.server = host
        proxy.port = port
        proxy.ovpnProto = proto
        proxy.ovpnCa = caBlock
        proxy.ovpnCert = certBlock
        proxy.ovpnKey = keyBlock
        proxy.ovpnTlsAuth = tlsAuthBlock
        proxy.ovpnTlsCrypt = tlsCryptBlock
        proxy.ovpnTlsCryptV2 = tlsCryptV2Block
        proxy.ovpnKeyDirection = keyDirection
        proxy.cipher = cipher
        proxy.ovpnDataCiphers = dataCiphers
        proxy.ovpnDataCiphersFallback = dataCiphersFallback
        proxy.ovpnAuth = auth
        proxy.ovpnCompLzo = compLzo
        proxy.ovpnPing = ping
        proxy.ovpnPingRestart = pingRestart
        proxy.ovpnTranWindow = tranWindow
        proxy.ovpnHandshakeTimeout = handshakeTimeout
        proxy.ovpnMtu = mtu
        proxy.ovpnDns = dns.joined(separator: ", ")
        proxy.udp = true
        return Result(proxy: proxy, warnings: warnings)
    }

    /// One directive line (comments already stripped by the
    /// caller for top-level lines; connection-block lines are
    /// stripped here). Unknown directives are recorded in
    /// `ignored`, never silently dropped.
    private static func parseDirectiveLine(
        _ rawLine: String,
        into remotes: inout [(host: String, port: Int?, proto: String?)],
        portDirective: inout Int?,
        protoDirective: inout String?,
        dev: inout String?,
        fileRefs: inout [(label: String, file: String)],
        keyDirection: inout String,
        authUserPass: inout Bool,
        authUserPassFile: inout String?,
        cipher: inout String,
        dataCiphers: inout String,
        dataCiphersFallback: inout String,
        auth: inout String,
        compLzo: inout Bool,
        ping: inout Int,
        pingRestart: inout Int,
        tranWindow: inout Int,
        handshakeTimeout: inout Int,
        mtu: inout Int,
        dns: inout [String],
        ignored: inout [String],
        intWarnings: inout [String]
    ) {
        let tokens = tokenize(stripComment(rawLine))
        guard let key = tokens.first?.lowercased() else { return }
        // (No nested closures here: a nested function may not
        // capture an inout parameter, so both helpers take the
        // array as an explicit inout argument.)
        func noteIgnored(_ key: String, list: inout [String]) {
            if !list.contains(key) { list.append(key) }
        }
        func intValue(_ raw: String?, name: String, warnings: inout [String]) -> Int {
            guard let raw, let value = Int(raw), value >= 0 else {
                warnings.append("指令 \(name) 的值无效，已忽略")
                return 0
            }
            return value
        }
        switch key {
        case "remote":
            guard tokens.count >= 2 else { return }
            let host = tokens[1]
            // An unparseable / out-of-range port is ignored
            // (with a warning) instead of landing as 0 — the
            // final port then falls back to the `port` directive
            // or 1194 (audit N2).
            var port: Int?
            if tokens.count >= 3 {
                if let value = Int(tokens[2]), value > 0, value <= 65535 {
                    port = value
                } else {
                    intWarnings.append("remote 的端口「\(tokens[2])」无效，已忽略")
                }
            }
            let proto = tokens.count >= 4 ? tokens[3] : nil
            remotes.append((host: host, port: port, proto: proto))
        case "proto":
            if tokens.count >= 2 { protoDirective = tokens[1] }
        case "port":
            // Invalid values must NOT land as 0 (audit N2):
            // a 0 port would reach the form with Save disabled
            // and no explanation. Only a valid 1–65535 value is
            // kept; anything else is warned and ignored, so the
            // final port falls back to the remote port or 1194.
            if tokens.count >= 2 {
                let value = intValue(tokens[1], name: "port", warnings: &intWarnings)
                if value > 0, value <= 65535 {
                    portDirective = value
                } else if value > 65535 {
                    intWarnings.append("指令 port 的值超出范围（1–65535），已忽略")
                }
            }
        case "dev":
            if tokens.count >= 2 { dev = tokens[1] }
        case "dev-type":
            if tokens.count >= 2 { dev = tokens[1] }
        case "ca", "cert", "key", "tls-auth", "tls-crypt", "tls-crypt-v2":
            // Inline content comes from <…> blocks; a directive
            // with an argument is a file reference the import
            // cannot resolve (the file is not here).
            guard tokens.count >= 2 else { return }
            let label: String
            switch key {
            case "ca": label = "CA"
            case "cert": label = "客户端证书"
            case "key": label = "客户端密钥"
            case "tls-auth": label = "tls-auth"
            case "tls-crypt": label = "tls-crypt"
            default: label = "tls-crypt-v2"
            }
            fileRefs.append((label: label, file: tokens[1]))
            if key == "tls-auth", tokens.count >= 3 {
                keyDirection = tokens[2]
            }
        case "key-direction":
            if tokens.count >= 2 { keyDirection = tokens[1] }
        case "auth-user-pass":
            authUserPass = true
            if tokens.count >= 2 { authUserPassFile = tokens[1] }
        case "cipher":
            if tokens.count >= 2 { cipher = tokens[1] }
        case "data-ciphers":
            if tokens.count >= 2 {
                // .ovpn separates with ':' (or spaces) — the
                // form's splitList splits on ',' and ':'.
                dataCiphers = tokens[1...].joined(separator: ":")
            }
        case "data-ciphers-fallback":
            if tokens.count >= 2 { dataCiphersFallback = tokens[1] }
        case "auth":
            if tokens.count >= 2 { auth = tokens[1] }
        case "comp-lzo":
            compLzo = tokens.count < 2
                || tokens[1].lowercased() == "yes"
                || tokens[1].lowercased() == "adaptive"
        case "ping":
            if tokens.count >= 2 { ping = intValue(tokens[1], name: "ping", warnings: &intWarnings) }
        case "ping-restart":
            if tokens.count >= 2 { pingRestart = intValue(tokens[1], name: "ping-restart", warnings: &intWarnings) }
        case "tran-window":
            if tokens.count >= 2 { tranWindow = intValue(tokens[1], name: "tran-window", warnings: &intWarnings) }
        case "handshake-timeout":
            if tokens.count >= 2 { handshakeTimeout = intValue(tokens[1], name: "handshake-timeout", warnings: &intWarnings) }
        case "mtu":
            if tokens.count >= 2 { mtu = intValue(tokens[1], name: "mtu", warnings: &intWarnings) }
        case "dhcp-option":
            // Only DNS is mappable (ovpnDns); DOMAIN and the
            // rest go to the ignored summary.
            if tokens.count >= 3, tokens[1].lowercased() == "dns" {
                dns.append(tokens[2])
            } else {
                noteIgnored(key, list: &ignored)
            }
        case "client", "nobind", "persist-key", "persist-tun", "verb", "mute",
             "pull", "resolv-retry", "auth-nocache", "reneg-sec",
             "explicit-exit-notify", "remote-cert-tls", "verify-x509-name",
             "float", "fast-io", "mssfix", "fragment", "tun-mtu", "link-mtu",
             "replay-window", "auth-retry", "connect-retry", "connect-timeout",
             "server-poll-timeout", "inactive", "topology", "ifconfig",
             "setenv", "script-security", "up", "down", "keysize",
             "tls-version-min", "tls-cipher", "route", "route-ipv6",
             "redirect-gateway", "route-delay", "route-metric",
             "dhcp-renew", "dhcp-release", "register-dns", "block-outside-dns",
             "allow-recursive-routing", "remap-usr1", "tls-exit",
             "connect-retry-max", "keepalive", "replay-persist":
            noteIgnored(key, list: &ignored)
        default:
            noteIgnored(key, list: &ignored)
        }
    }

    /// Cut a `#` / `;` comment: at line start or preceded by
    /// whitespace, and not inside double quotes. PEM blocks are
    /// never passed through here (they are captured verbatim),
    /// so their base64 is safe either way.
    private static func stripComment(_ line: String) -> String {
        var inQuotes = false
        var previous: Character?
        var index = line.startIndex
        while index < line.endIndex {
            let ch = line[index]
            if ch == "\"" { inQuotes.toggle() }
            if !inQuotes, (ch == "#" || ch == ";"),
               previous == nil || previous!.isWhitespace {
                return String(line[..<index])
            }
            previous = ch
            index = line.index(after: index)
        }
        return line
    }

    /// Split a directive line on whitespace, respecting double
    /// quotes (quotes are removed).
    private static func tokenize(_ line: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
                continue
            }
            if ch.isWhitespace, !inQuotes {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}

/// Import an OpenVPN node from a link (v0.2.155): openvpn://
/// import-profile / plain https .ovpn URL / openvpn://base64 /
/// raw .ovpn text. Parses into a CustomProxy and hands it to the
/// caller, which opens the proxy form prefilled (with the parse
/// warnings) so the user can review and save.
private struct OpenVPNImportSheetView: View {
    var onImport: (OpenVPNImport.Result) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var linkText = ""
    @State private var errorMessage: String?
    @State private var isImporting = false

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("OpenVPN 链接").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
                    TextField("openvpn://… 或 https://… .ovpn", text: $linkText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Text("支持四种：openvpn://import-profile/<https 链接>（官方 OpenVPN Connect 格式）、https://… .ovpn 直链、openvpn://<base64 配置>、直接粘贴 .ovpn 文本。也可以用代理页的「导入 .ovpn 文件」。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    Button(isImporting ? "导入中…" : "导入") {
                        Task { await importLink() }
                    }
                    // v0.2.219 (B): Form-row button — Ink, like the
                    // other row buttons in this file.
                    .buttonStyle(UpstreamInkButtonStyle())
                    .disabled(isImporting || linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("导入 OpenVPN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    // v0.2.219 (B): toolbar text button — Tint
                    // (v0.2.218 P2-6 precedent).
                    Button("取消") { dismiss() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
        }
    }

    private func importLink() async {
        errorMessage = nil
        isImporting = true
        defer { isImporting = false }
        do {
            let result = try await OpenVPNImport.importLink(linkText)
            onImport(result)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// PROXY_FORM_LOGIC_BEGIN — pure production logic, extracted by regression tests.
private enum ProxyFormLogic {
    /// Only known complete-success outcomes may dismiss an editor. A message
    /// saying "saved, but not applied" must remain visible with its draft.
    static func profileSaveIssue(_ outcome: String) -> String? {
        switch outcome {
        case "已保存并立即应用到核心", "已保存，下次启动 VPN 时生效": return nil
        default: return outcome
        }
    }

    /// Only one case-insensitive Host is expressible in the WS form.
    /// Unknown headers or competing case variants must stay on the raw track.
    static func webSocketHost(from headers: [String: String]) -> String? {
        guard headers.count <= 1,
              headers.keys.allSatisfy({ $0.lowercased() == "host" }) else { return nil }
        return headers.first?.value ?? ""
    }

    static let ssCiphers = ["aes-128-gcm", "aes-192-gcm", "aes-256-gcm", "chacha20-ietf-poly1305", "xchacha20-ietf-poly1305", "2022-blake3-aes-128-gcm", "2022-blake3-aes-256-gcm", "2022-blake3-chacha20-poly1305", "none"]
    static let tlsOptionIDs: Set<String> = ["alpn", "skipCertVerify", "fingerprint", "clientFingerprint", "ssClientFingerprint", "certificate", "privateKey", "nameCertVerify", "realityPublicKey", "realityShortId", "realityMlkem"]
    static let connectionOptionIDs: Set<String> = ["tfo", "mptcp", "interfaceName", "routingMark", "ipVersion", "dialerProxy"]
    static func activeOptions(for proxy: CustomProxy) -> Set<String> {
        var ids = Set<String>()
        if proxy.tfo != false { ids.insert("tfo") }
        if proxy.mptcp != false { ids.insert("mptcp") }
        if proxy.interfaceName != "" { ids.insert("interfaceName") }
        if proxy.routingMark != nil { ids.insert("routingMark") }
        if proxy.ipVersion != "" { ids.insert("ipVersion") }
        if proxy.dialerProxy != "" { ids.insert("dialerProxy") }
        if proxy.plugin != "" || proxy.pluginMode != "" || proxy.pluginHost != "" || proxy.pluginPath != "" || proxy.pluginTls != false { ids.insert("plugin") }
        if !proxy.alpn.isEmpty { ids.insert("alpn") }
        if proxy.skipCertVerify != false { ids.insert("skipCertVerify") }
        if proxy.fingerprint != "" { ids.insert("fingerprint") }
        if proxy.clientFingerprint != "" { ids.insert("clientFingerprint") }
        if proxy.certificate != "" { ids.insert("certificate") }
        if proxy.privateKey != "" { ids.insert("privateKey") }
        if proxy.nameCertVerify != "" { ids.insert("nameCertVerify") }
        if proxy.realityPublicKey != "" { ids.insert("realityPublicKey") }
        if proxy.realityShortId != "" { ids.insert("realityShortId") }
        if proxy.realityMlkem != false { ids.insert("realityMlkem") }
        if proxy.udpOverTcp != false { ids.insert("udpOverTcp") }
        if proxy.ssClientFingerprint != "" { ids.insert("ssClientFingerprint") }
        if proxy.snellReuse != false { ids.insert("snellReuse") }
        if proxy.wgMtu != nil { ids.insert("wgMtu") }
        if !proxy.wgDns.isEmpty { ids.insert("wgDns") }
        if proxy.wgPersistentKeepalive != nil { ids.insert("wgPersistentKeepalive") }
        if proxy.wgRefreshServerIpInterval != nil { ids.insert("wgRefreshServerIpInterval") }
        if proxy.wgRemoteDnsResolve != false { ids.insert("wgRemoteDnsResolve") }
        if proxy.mieruMultiplexing != "" { ids.insert("mieruMultiplexing") }
        if proxy.mieruHandshakeMode != "" { ids.insert("mieruHandshakeMode") }
        if proxy.mieruTrafficPattern != "" { ids.insert("mieruTrafficPattern") }
        if !proxy.sshHostKey.isEmpty { ids.insert("sshHostKey") }
        if !proxy.sshHostKeyAlgorithms.isEmpty { ids.insert("sshHostKeyAlgorithms") }
        if !proxy.sqQuicVersions.isEmpty { ids.insert("sqQuicVersions") }
        if proxy.sqUp != "" { ids.insert("sqUp") }
        if proxy.sqDown != "" { ids.insert("sqDown") }
        if proxy.sqUdpOverStream != false { ids.insert("sqUdpOverStream") }
        if proxy.tuicIp != "" { ids.insert("tuicIp") }
        if proxy.congestionController != "" { ids.insert("congestionController") }
        if proxy.httpHeaders != "" { ids.insert("httpHeaders") }
        return ids
    }

    static func removingOption(_ id: String, from proxy: CustomProxy) -> CustomProxy {
        var result = proxy
        switch id {
        case "tfo":
            result.tfo = false
        case "mptcp":
            result.mptcp = false
        case "interfaceName":
            result.interfaceName = ""
        case "routingMark":
            result.routingMark = nil
        case "ipVersion":
            result.ipVersion = ""
        case "dialerProxy":
            result.dialerProxy = ""
        case "plugin":
            result.plugin = ""
            result.pluginMode = ""
            result.pluginHost = ""
            result.pluginPath = ""
            result.pluginTls = false
        case "alpn":
            result.alpn = []
        case "skipCertVerify":
            result.skipCertVerify = false
        case "fingerprint":
            result.fingerprint = ""
        case "clientFingerprint":
            result.clientFingerprint = ""
        case "certificate":
            result.certificate = ""
        case "privateKey":
            result.privateKey = ""
        case "nameCertVerify":
            result.nameCertVerify = ""
        case "realityPublicKey":
            result.realityPublicKey = ""
        case "realityShortId":
            result.realityShortId = ""
        case "realityMlkem":
            result.realityMlkem = false
        case "udpOverTcp":
            result.udpOverTcp = false
        case "ssClientFingerprint":
            result.ssClientFingerprint = ""
        case "snellReuse":
            result.snellReuse = false
        case "wgMtu":
            result.wgMtu = nil
        case "wgDns":
            result.wgDns = []
        case "wgPersistentKeepalive":
            result.wgPersistentKeepalive = nil
        case "wgRefreshServerIpInterval":
            result.wgRefreshServerIpInterval = nil
        case "wgRemoteDnsResolve":
            result.wgRemoteDnsResolve = false
        case "mieruMultiplexing":
            result.mieruMultiplexing = ""
        case "mieruHandshakeMode":
            result.mieruHandshakeMode = ""
        case "mieruTrafficPattern":
            result.mieruTrafficPattern = ""
        case "sshHostKey":
            result.sshHostKey = []
        case "sshHostKeyAlgorithms":
            result.sshHostKeyAlgorithms = []
        case "sqQuicVersions":
            result.sqQuicVersions = []
        case "sqUp":
            result.sqUp = ""
        case "sqDown":
            result.sqDown = ""
        case "sqUdpOverStream":
            result.sqUdpOverStream = false
        case "tuicIp":
            result.tuicIp = ""
        case "congestionController":
            result.congestionController = ""
        case "httpHeaders":
            result.httpHeaders = ""
        default: break
        }
        return result
    }
}
// PROXY_FORM_LOGIC_END

/// Small share-link dialog inside the add/edit form; this is deliberately not
/// the page-level batch editor. Decode fills the form; only ✓ persists it.
private struct ProxyShareLinkDialog: View {
    var onCancel: () -> Void
    var onImport: (String) async -> String?
    @State private var link = ""
    @State private var error: String?
    @State private var importing = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
                .onTapGesture { if !importing { onCancel() } }
            VStack(spacing: 20) {
                Text("快速编辑").font(.system(size: 17))
                ZStack(alignment: .topLeading) {
                    if link.isEmpty {
                        Text("vless://...").foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.top, 12).allowsHitTesting(false)
                    }
                    TextEditor(text: $link).scrollContentBackground(.hidden)
                        .padding(6).focused($focused)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityLabel("代理分享链接")
                }
                .frame(height: 92)
                .background(ProxyVideoStyle.background, in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(ConcordTheme.accent, lineWidth: 2))
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button {
                    guard !importing else { return }
                    Task {
                        importing = true
                        defer { importing = false }
                        error = await onImport(link)
                    }
                } label: {
                    Group {
                        if importing { ProgressView().tint(.white) }
                        else { Text("确定").fontWeight(.semibold) }
                    }.frame(maxWidth: .infinity).frame(height: 48)
                        .foregroundStyle(.white).background(ConcordTheme.accent, in: Capsule())
                }.buttonStyle(UpstreamSwellButtonStyle()).disabled(importing)
            }
            .padding(18).frame(maxWidth: 320)
            .background(ProxyVideoStyle.card, in: RoundedRectangle(cornerRadius: 32))
            .padding(.horizontal, 28)
        }
        .task { focused = true }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { if !importing { onCancel() } }
    }
}

// MARK: - Proxy form

struct CustomProxyFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var proxy: CustomProxy
    /// The proxy as opened (dirty = changed since open).
    private let original: CustomProxy
    @State private var showDiscardConfirm = false
    /// Last save failure, shown in the form (v0.2.151 B2: the
    /// sheet no longer dismisses on a failed validation).
    @State private var saveError: String?
    /// Parse warnings from an OpenVPN import (v0.2.155): shown
    /// at the top of the form so the user reviews them before
    /// saving. Empty for hand-written / edited nodes.
    private let importWarnings: [String]
    let isNew: Bool
    /// Validates + saves; nil = saved (dismiss), otherwise the
    /// failure message to show in the form (stay open).
    let onSave: (CustomProxy) async -> String?
    let onDecodeLink: (String, String) async throws -> CustomProxy
    @State private var showLinkDialog = false
    @State private var showOptionsPage = false
    @State private var passwordVisible = false
    @State private var isSaving = false

    init(proxy: CustomProxy, isNew: Bool = false, importWarnings: [String] = [], onDecodeLink: @escaping (String, String) async throws -> CustomProxy, onSave: @escaping (CustomProxy) async -> String?) {
        _proxy = State(initialValue: proxy)
        self.original = proxy
        self.isNew = isNew
        self.importWarnings = importWarnings
        self.onSave = onSave
        self.onDecodeLink = onDecodeLink
        _shownOptions = State(initialValue: ProxyFormLogic.activeOptions(for: proxy))
    }

    private var isDirty: Bool { proxy != original }

    /// "添加选项" (G29): option ids the user added for this
    /// node. Reset when the type changes (withType clears the
    /// values, so a stale shown option would edit nothing).
    @State private var shownOptions: Set<String> = []

    /// Port field label: hysteria / hysteria2 / mieru accept a
    /// port list / range instead of a single port.
    private var portLabel: String {
        switch proxy.type {
        case "hysteria", "hysteria2": "端口（可空，用端口列表代替）"
        case "mieru": "端口（可空，用端口范围代替）"
        default: "端口"
        }
    }

    /// Comma-separated text editing for a `[String]` field.
    private func listBinding(_ keyPath: WritableKeyPath<CustomProxy, [String]>) -> Binding<String> {
        Binding(
            get: { proxy[keyPath: keyPath].joined(separator: ", ") },
            set: { proxy[keyPath: keyPath] = $0.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } })
    }

    /// Text editing for an `Int?` field (empty = unset).
    private func optionalIntBinding(_ keyPath: WritableKeyPath<CustomProxy, Int?>) -> Binding<String> {
        Binding(
            get: { proxy[keyPath: keyPath].map(String.init) ?? "" },
            set: { proxy[keyPath: keyPath] = Int($0.trimmingCharacters(in: .whitespaces)) })
    }

    var body: some View {
        NavigationStack {
            Group {
                if proxy.type == "ss" { shadowsocksForm }
                else { protocolForm }
            }
            .background(ProxyVideoStyle.background)
            .navigationTitle(isNew ? "添加代理" : "编辑代理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(ProxyVideoStyle.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if isDirty { showDiscardConfirm = true } else { dismiss() }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.primary).frame(width: 44, height: 44)
                            .background(ProxyVideoStyle.card, in: Circle())
                    }.accessibilityLabel("关闭")
                        .buttonStyle(UpstreamSwellButtonStyle())
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 0) {
                        Button { showLinkDialog = true } label: {
                            Image(systemName: "square.and.pencil").frame(width: 44, height: 44)
                        }.accessibilityLabel("快速编辑")
                        Button { Task { await saveForm() } } label: {
                            if isSaving { ProgressView().frame(width: 44, height: 44) }
                            else { Image(systemName: "checkmark").frame(width: 44, height: 44) }
                        }.accessibilityLabel("保存代理")
                    }
                    .font(.system(size: 18, weight: .medium)).foregroundStyle(.primary)
                    .background(ProxyVideoStyle.card, in: Capsule())
                    .buttonStyle(UpstreamSwellButtonStyle()).disabled(isSaving)
                }
            }
            .navigationDestination(isPresented: $showOptionsPage) { optionsPickerPage }
        }
        .overlay {
            if showLinkDialog {
                ProxyShareLinkDialog { showLinkDialog = false } onImport: { link in
                    do {
                        proxy = try await onDecodeLink(link, proxy.id)
                        shownOptions = ProxyFormLogic.activeOptions(for: proxy)
                        saveError = nil
                        showLinkDialog = false
                        return nil
                    } catch { return error.localizedDescription }
                }
            }
        }
        .discardChangesGuard(isDirty: isDirty, showConfirm: $showDiscardConfirm) { dismiss() }
        .interactiveDismissDisabled(isSaving || isDirty || showLinkDialog)
    }

    @MainActor private func saveForm() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        // onSave always asks validate.proxies, including when the name is
        // empty. It returns combined local/core errors without a success toast.
        if let error = await onSave(proxy) { saveError = error }
        else { dismiss() }
    }

    private var nameIsInvalid: Bool {
        saveError != nil && proxy.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var errorBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle")
            Text(saveError ?? "").font(.system(size: 14)).frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Color(red: 0.62, green: 0.02, blue: 0.08))
        .padding(18).background(ProxyVideoStyle.errorBackground, in: RoundedRectangle(cornerRadius: 24))
        .accessibilityLabel("保存失败：\(saveError ?? "")")
    }

    private var portBinding: Binding<String> {
        Binding(get: { proxy.port == 0 ? "" : String(proxy.port) },
                set: { proxy.port = Int($0) ?? 0 })
    }

    private var shadowsocksForm: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    if saveError != nil { errorBanner }
                    if !importWarnings.isEmpty {
                        Text(importWarnings.joined(separator: "\n")).font(.footnote).foregroundStyle(.secondary)
                    }
                    videoSection("基础信息") {
                        videoCard {
                            entryRow("名称", placeholder: "名称", text: $proxy.name)
                                .background(nameIsInvalid ? ProxyVideoStyle.errorBackground : .clear)
                            rowDivider
                            NavigationLink { typePickerPage } label: {
                                disclosureRow("代理类型", value: proxy.type)
                            }
                            rowDivider
                            entryRow("服务器", placeholder: "必填", text: $proxy.server)
                            rowDivider
                            HStack {
                                Text("端口")
                                TextField("必填", text: portBinding).keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                            }.padding(.horizontal, 16).frame(minHeight: 56)
                            rowDivider
                            NavigationLink { cipherPickerPage } label: {
                                disclosureRow("加密方式", value: proxy.cipher.isEmpty ? "必填" : proxy.cipher)
                            }
                            rowDivider
                            Toggle("UDP", isOn: $proxy.udp).toggleStyle(UpstreamToggleStyle())
                                .padding(.horizontal, 16).frame(minHeight: 56)
                        }
                    }
                    videoSection("认证") { videoCard { passwordRow } }
                    videoSection("选项") {
                        videoCard {
                            ForEach(Array(shownOptions).sorted(), id: \.self) { id in
                                optionEditor(id).padding(16)
                                rowDivider
                            }
                            if !offeredOptionsList.isEmpty { addSettingsButton }
                        }
                    }
                }
                .font(.system(size: 17)).padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 28)
                .id("formTop")
            }
            .onChange(of: saveError) { _, value in
                if value != nil { withAnimation { reader.scrollTo("formTop", anchor: .top) } }
            }
        }
    }

    private func videoSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ConcordTheme.onSurfaceVariant).padding(.horizontal, 16)
            content()
        }
    }

    private func videoCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background(ProxyVideoStyle.card)
            .clipShape(RoundedRectangle(cornerRadius: 28))
    }

    private var rowDivider: some View { Divider().padding(.horizontal, 16) }

    private func entryRow(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        HStack {
            Text(title).fixedSize()
            TextField(placeholder, text: text).multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        }.padding(.horizontal, 16).frame(minHeight: 56)
    }

    private func disclosureRow(_ title: String, value: String) -> some View {
        HStack(spacing: 7) {
            Text(title).foregroundStyle(.primary)
            Spacer(minLength: 8)
            Text(value).foregroundStyle(.secondary).lineLimit(1)
            Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(.secondary)
        }.padding(.horizontal, 16).frame(minHeight: 56).contentShape(Rectangle())
    }

    private var passwordRow: some View {
        HStack(spacing: 10) {
            Text("密码")
            Group {
                if passwordVisible { TextField("必填", text: $proxy.password) }
                else { SecureField("必填", text: $proxy.password) }
            }.multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button { passwordVisible.toggle() } label: {
                Image(systemName: passwordVisible ? "eye.slash" : "eye")
                    .foregroundStyle(ConcordTheme.onSurfaceVariant).frame(width: 28, height: 44)
            }.buttonStyle(.plain).accessibilityLabel(passwordVisible ? "隐藏密码" : "显示密码")
        }.padding(.horizontal, 16).frame(minHeight: 56)
    }

    private func selectProxyType(_ type: String) {
        guard type != proxy.type else { return }
        UpstreamHaptics.tap()
        // Run synchronously before SwiftUI swaps the SS/non-SS subtree.
        proxy = proxy.withType(type)
        shownOptions = ProxyFormLogic.activeOptions(for: proxy)
    }

    private var proxyTypeBinding: Binding<String> {
        Binding(get: { proxy.type }, set: { selectProxyType($0) })
    }

    private var typePickerPage: some View {
        List(CustomProxy.types, id: \.self) { type in
            Button {
                selectProxyType(type)
            } label: {
                HStack { Text(type); Spacer(); if proxy.type == type { Image(systemName: "checkmark") } }
            }.foregroundStyle(.primary)
        }.navigationTitle("代理类型").navigationBarTitleDisplayMode(.inline)
    }

    private var cipherPickerPage: some View {
        List {
            Section {
                TextField("自定义加密方式", text: $proxy.cipher)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            ForEach(ProxyFormLogic.ssCiphers, id: \.self) { cipher in
                Button { proxy.cipher = cipher } label: {
                    HStack { Text(cipher); Spacer(); if proxy.cipher == cipher { Image(systemName: "checkmark") } }
                }.foregroundStyle(.primary)
            }
        }.navigationTitle("加密方式").navigationBarTitleDisplayMode(.inline)
    }

    // The full non-ss form is retained, including all OpenVPN PEM,
    // protocol-specific auth/transport fields and advanced options.
    private var protocolForm: some View {
        Form {
            if saveError != nil {
                Section { errorBanner }.listRowBackground(Color.clear)
            }
            // v0.2.155: what the .ovpn / link import could
            // not map cleanly (missing CA, file-referenced
            // certificates, auth-user-pass without
            // credentials, ignored directives) — the user
            // completes it here; save-time validate.proxies
            // enforces the core's requirements.
            if !importWarnings.isEmpty {
                Section(header: Text("导入提示").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
                    ForEach(Array(importWarnings.enumerated()), id: \.offset) { _, warning in
                        Text(warning)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text("请检查上面这些提示再保存。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section(header: Text("基础信息").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
                entryRow("名称", placeholder: "名称", text: $proxy.name)
                        .listRowBackground(nameIsInvalid ? ProxyVideoStyle.errorBackground : ProxyVideoStyle.card)
                Picker("代理类型", selection: proxyTypeBinding) {
                    ForEach(CustomProxy.types, id: \.self) { type in
                        Text(type).tag(type)
                    }
                }
                if proxy.type != "direct" && proxy.type != "reject" {
                    TextField("服务器", text: $proxy.server)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField(portLabel, value: $proxy.port, format: .number)
                        .keyboardType(.numberPad)
                    // G26: node-level dialer-proxy (CommonOpts)
                    // — a proxy/group name (or DIRECT) this
                    // node dials through.
                    TextField("前置代理（节点/分组名，或 DIRECT）", text: $proxy.dialerProxy)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                } else {
                    Text("直连 / 拒绝节点无需服务器与端口。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            authSection
            if proxy.type == "openvpn" {
                Section(header: Text("证书").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
                    Text("CA 证书（必填，PEM 文本）")
                    TextEditor(text: $proxy.ovpnCa)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 110)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Text("客户端证书（与密钥一起填才生效）")
                    TextEditor(text: $proxy.ovpnCert)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 110)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Text("客户端密钥")
                    TextEditor(text: $proxy.ovpnKey)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 110)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Text("tls-auth（三选一，可不填）")
                    TextEditor(text: $proxy.ovpnTlsAuth)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 64)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Text("tls-crypt（三选一，可不填）")
                    TextEditor(text: $proxy.ovpnTlsCrypt)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 64)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Text("tls-crypt-v2（三选一，可不填）")
                    TextEditor(text: $proxy.ovpnTlsCryptV2)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 64)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Picker("密钥方向", selection: $proxy.ovpnKeyDirection) {
                        Text("不设置").tag("")
                        Text("0").tag("0")
                        Text("1").tag("1")
                    }
                    .onChange(of: proxy.ovpnKeyDirection) { _, _ in UpstreamHaptics.tap() }
                    Text("tls-auth 和 tls-crypt 不能同时填；tls-crypt-v2 不能和前两者同时填。保存前会用核心校验，不合要求会报错。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section(header: Text("加密").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
                    Picker("协议", selection: $proxy.ovpnProto) {
                        Text("UDP").tag("udp")
                        Text("TCP").tag("tcp")
                    }
                    .onChange(of: proxy.ovpnProto) { _, _ in UpstreamHaptics.tap() }
                    Picker("加密方式", selection: $proxy.cipher) {
                        Text("默认（AES-128-GCM）").tag("")
                        ForEach(CustomProxy.openvpnCiphers, id: \.self) { cipher in
                            Text(cipher).tag(cipher)
                        }
                    }
                    .onChange(of: proxy.cipher) { _, _ in UpstreamHaptics.tap() }
                    TextField("data-ciphers，多个用逗号隔开", text: $proxy.ovpnDataCiphers)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Picker("备用加密", selection: $proxy.ovpnDataCiphersFallback) {
                        Text("不设置").tag("")
                        ForEach(CustomProxy.openvpnCiphers, id: \.self) { cipher in
                            Text(cipher).tag(cipher)
                        }
                    }
                    .onChange(of: proxy.ovpnDataCiphersFallback) { _, _ in UpstreamHaptics.tap() }
                    Picker("认证摘要", selection: $proxy.ovpnAuth) {
                        Text("默认（SHA256）").tag("")
                        ForEach(CustomProxy.openvpnAuths, id: \.self) { auth in
                            Text(auth).tag(auth)
                        }
                    }
                    .onChange(of: proxy.ovpnAuth) { _, _ in UpstreamHaptics.tap() }
                    Toggle("comp-lzo", isOn: $proxy.ovpnCompLzo)
                        .toggleStyle(UpstreamToggleStyle())
                }
                Section(header: Text("高级").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
                    TextField("ping（秒，0 = 不设置）", value: $proxy.ovpnPing, format: .number)
                        .keyboardType(.numberPad)
                    TextField("ping-restart（秒，0 = 不设置）", value: $proxy.ovpnPingRestart, format: .number)
                        .keyboardType(.numberPad)
                    TextField("tran-window（秒，0 = 不设置）", value: $proxy.ovpnTranWindow, format: .number)
                        .keyboardType(.numberPad)
                    TextField("handshake-timeout（秒，0 = 不设置）", value: $proxy.ovpnHandshakeTimeout, format: .number)
                        .keyboardType(.numberPad)
                    TextField("MTU（0 = 默认）", value: $proxy.ovpnMtu, format: .number)
                        .keyboardType(.numberPad)
                    Toggle("remote-dns-resolve", isOn: $proxy.ovpnRemoteDnsResolve)
                        .toggleStyle(UpstreamToggleStyle())
                    TextField("DNS，多个用逗号隔开", text: $proxy.ovpnDns)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
            }
            if proxy.type != "openvpn" && proxy.type != "direct" && proxy.type != "reject" {
                transportSection
            }
            optionsSection
        }
        .scrollContentBackground(.hidden)
        .background(ProxyVideoStyle.background)
        .environment(\.defaultMinListRowHeight, 52)
        .listSectionSpacing(28)
    }

    // MARK: - G27/G28/G29 section builders

    @ViewBuilder
    private var authSection: some View {
        Section(header: Text("认证").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
            switch proxy.type {
            case "openvpn":
                TextField("用户名", text: $proxy.ovpnUsername)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("密码", text: $proxy.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Text("证书认证和用户名认证二选一：填了证书 + 密钥就不用用户名；只用用户名也可以（密码可空）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            case "vmess":
                TextField("UUID", text: $proxy.uuid)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("加密方式，如 auto", text: $proxy.cipher)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("alterId（数字，默认 0）", text: optionalIntBinding(\.alterId))
                    .keyboardType(.numberPad)
            case "vless":
                TextField("UUID", text: $proxy.uuid)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("flow，如 xtls-rprx-vision", text: $proxy.flow)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("encryption，默认 none", text: $proxy.encryption)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            case "ss":
                TextField("密码", text: $proxy.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("加密方式，如 aes-128-gcm", text: $proxy.cipher)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Picker("插件", selection: $proxy.plugin) {
                    Text("无").tag("")
                    Text("obfs").tag("obfs")
                    Text("v2ray-plugin").tag("v2ray-plugin")
                    Text("gost-plugin").tag("gost-plugin")
                    Text("shadow-tls").tag("shadow-tls")
                    Text("jls").tag("jls")
                }
                .onChange(of: proxy.plugin) { _, _ in UpstreamHaptics.tap() }
                if !proxy.plugin.isEmpty {
                    TextField("插件模式，如 tls / http / websocket", text: $proxy.pluginMode)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField("插件 Host", text: $proxy.pluginHost)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField("插件路径", text: $proxy.pluginPath)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Toggle("插件 TLS", isOn: $proxy.pluginTls)
                        .toggleStyle(UpstreamToggleStyle())
                }
            case "tuic":
                // Token OR (uuid + password) — the core
                // quarantines a node that has neither.
                TextField("Token", text: $proxy.token)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("UUID（与密码配对时填）", text: $proxy.uuid)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("密码", text: $proxy.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            case "socks5", "http":
                TextField("用户名", text: $proxy.username)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("密码", text: $proxy.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            case "hysteria2":
                TextField("密码", text: $proxy.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("混淆，如 salamander", text: $proxy.hyObfs)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("混淆密码", text: $proxy.hyObfsPassword)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("上行带宽，如 10 Mbps", text: $proxy.hyUp)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("下行带宽，如 100 Mbps", text: $proxy.hyDown)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("跳端口间隔，如 30s", text: $proxy.hyHopInterval)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            case "hysteria":
                TextField("上行带宽，如 10 Mbps", text: $proxy.hysteriaUp)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("下行带宽，如 100 Mbps", text: $proxy.hysteriaDown)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("auth", text: $proxy.hysteriaAuth)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("auth-str", text: $proxy.hysteriaAuthStr)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("混淆，如 salamander", text: $proxy.hysteriaObfs)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("混淆协议", text: $proxy.hysteriaObfsProtocol)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Picker("协议", selection: $proxy.hysteriaProtocol) {
                    Text("默认（udp）").tag("")
                    Text("udp").tag("udp")
                    Text("wechat-video").tag("wechat-video")
                    Text("faketcp").tag("faketcp")
                }
                .onChange(of: proxy.hysteriaProtocol) { _, _ in UpstreamHaptics.tap() }
                TextField("跳端口间隔（秒）", text: optionalIntBinding(\.hysteriaHopInterval))
                    .keyboardType(.numberPad)
            case "ssr":
                TextField("密码", text: $proxy.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("加密方式", text: $proxy.cipher)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("协议，如 origin / auth_sha1_v4", text: $proxy.ssrProtocol)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("协议参数", text: $proxy.ssrProtocolParam)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("混淆，如 plain / tls1.2_ticket_auth", text: $proxy.ssrObfs)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("混淆参数", text: $proxy.ssrObfsParam)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            case "snell":
                TextField("PSK", text: $proxy.snellPsk)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Picker("版本", selection: $proxy.snellVersion) {
                    Text("默认").tag(nil as Int?)
                    Text("1").tag(1 as Int?)
                    Text("2").tag(2 as Int?)
                    Text("3").tag(3 as Int?)
                    Text("4").tag(4 as Int?)
                    Text("6").tag(6 as Int?)
                }
                .onChange(of: proxy.snellVersion) { _, _ in UpstreamHaptics.tap() }
                TextField("混淆模式，如 http / tls", text: $proxy.snellObfsMode)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("混淆 Host", text: $proxy.snellObfsHost)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            case "mieru":
                TextField("用户名", text: $proxy.username)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("密码", text: $proxy.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Picker("传输协议", selection: $proxy.mieruTransport) {
                    Text("TCP").tag("TCP")
                    Text("UDP").tag("UDP")
                }
                .onChange(of: proxy.mieruTransport) { _, _ in UpstreamHaptics.tap() }
            case "ssh":
                TextField("用户名", text: $proxy.username)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("密码", text: $proxy.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Text("私钥（PEM 文本，可空）")
                TextEditor(text: $proxy.sshPrivateKey)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(minHeight: 64)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("私钥口令", text: $proxy.sshPrivateKeyPassphrase)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            case "wireguard":
                Text("私钥（必填）")
                TextEditor(text: $proxy.wgPrivateKey)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(minHeight: 64)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("公钥", text: $proxy.wgPublicKey)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("预共享密钥", text: $proxy.wgPreSharedKey)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("IP，如 10.0.0.2/32", text: $proxy.wgIp)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("IPv6", text: $proxy.wgIpv6)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("允许的 IP，多个用逗号隔开", text: listBinding(\.wgAllowedIps))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            case "shadowquic":
                TextField("用户名", text: $proxy.username)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("密码", text: $proxy.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            case "anytls":
                TextField("密码", text: $proxy.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("客户端元数据", text: $proxy.anytlsClientMetadata)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Toggle("禁用复用", isOn: $proxy.anytlsDisableReuse)
                    .toggleStyle(UpstreamToggleStyle())
            case "direct", "reject":
                Text("无需配置。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            default:
                TextField("密码", text: $proxy.password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        }
    }

    @ViewBuilder
    private var transportSection: some View {
        Section(header: Text("传输").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
            if proxy.type == "vmess" || proxy.type == "vless" {
                Toggle("TLS", isOn: $proxy.tls)
                    .toggleStyle(UpstreamToggleStyle())
                TextField("SNI / servername", text: $proxy.sni)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Picker("网络", selection: $proxy.network) {
                    Text("TCP").tag("")
                    ForEach(["ws", "h2", "http", "grpc", "xhttp", "httpupgrade"], id: \.self) { network in
                        Text(network).tag(network)
                    }
                }
                .onChange(of: proxy.network) { _, _ in UpstreamHaptics.tap() }
                transportSubFields
            } else if proxy.type == "trojan" {
                // trojan always uses TLS (core forces it) — no
                // toggle; network is tcp/ws/grpc (core forces
                // h2/http back to plain TCP).
                TextField("SNI", text: $proxy.sni)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Picker("网络", selection: $proxy.network) {
                    Text("TCP").tag("")
                    ForEach(["ws", "grpc"], id: \.self) { network in
                        Text(network).tag(network)
                    }
                }
                .onChange(of: proxy.network) { _, _ in UpstreamHaptics.tap() }
                transportSubFields
            } else if proxy.type == "hysteria2" || proxy.type == "tuic"
                        || proxy.type == "hysteria" || proxy.type == "anytls"
                        || proxy.type == "shadowquic" {
                // SNI (v0.2.188, G23): these always use TLS (no
                // toggle) and read `sni` (core).
                TextField("SNI", text: $proxy.sni)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            } else if proxy.type == "socks5" || proxy.type == "http" {
                Toggle("TLS", isOn: $proxy.tlsEnabled)
                    .toggleStyle(UpstreamToggleStyle())
                if proxy.type == "http" {
                    // http reads `sni` via plain_tls; socks5
                    // forces server_name empty (core parse.rs),
                    // so it has no SNI field.
                    TextField("SNI", text: $proxy.sni)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
            }
            if proxy.type == "hysteria2" || proxy.type == "hysteria" {
                // ports (v0.2.188, G24): a port list / range like
                // "20000-30000" or "8080,8081" — when set, the
                // port above may be 0.
                TextField("端口列表，如 20000-30000 或 8080,8081", text: $proxy.ports)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            } else if proxy.type == "mieru" {
                TextField("端口范围，如 20000-30000", text: $proxy.ports)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
            Toggle("UDP", isOn: $proxy.udp)
                .toggleStyle(UpstreamToggleStyle())
        }
    }

    /// Transport sub-option fields for the selected `network`
    /// (vmess / vless / trojan only). The core reads the nested
    /// blocks (ws-opts / grpc-opts / h2-opts / http-opts /
    /// xhttp-opts) — top-level ws-path / ws-headers are ignored.
    @ViewBuilder
    private var transportSubFields: some View {
        switch proxy.network.lowercased() {
        case "ws", "httpupgrade":
            TextField("WS 路径，如 /path", text: $proxy.wsPath)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            TextField("WS Host", text: $proxy.wsHost)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            TextField("max-early-data（数字）", text: optionalIntBinding(\.wsMaxEarlyData))
                .keyboardType(.numberPad)
            TextField("early-data-header-name", text: $proxy.wsEarlyDataHeaderName)
                .autocapitalization(.none)
                .disableAutocorrection(true)
        case "grpc":
            TextField("grpc-service-name", text: $proxy.grpcServiceName)
                .autocapitalization(.none)
                .disableAutocorrection(true)
        case "h2":
            TextField("Host，多个用逗号隔开", text: listBinding(\.h2Host))
                .autocapitalization(.none)
                .disableAutocorrection(true)
            TextField("路径", text: $proxy.h2Path)
                .autocapitalization(.none)
                .disableAutocorrection(true)
        case "http":
            TextField("方法，如 GET", text: $proxy.httpMethod)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            TextField("路径，多个用逗号隔开", text: listBinding(\.httpPath))
                .autocapitalization(.none)
                .disableAutocorrection(true)
        case "xhttp":
            TextField("路径", text: $proxy.xhttpPath)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            TextField("Host", text: $proxy.xhttpHost)
                .autocapitalization(.none)
                .disableAutocorrection(true)
        default:
            EmptyView()
        }
    }

    // MARK: - G29 "添加选项" dynamic form

    private struct ProxyOption: Identifiable {
        let id: String
        let title: String
    }

    /// Options offered for the current type that are not already
    /// shown. Upstream's `emptyOptions` / `_offers` / `_shown`
    /// pattern (custom_proxies.dart): the pool is per-type, and
    /// an option leaves the pool once added.
    private var offeredOptionsList: [ProxyOption] {
        let t = proxy.type
        var options: [ProxyOption] = [
            ProxyOption(id: "tfo", title: "TCP Fast Open"),
            ProxyOption(id: "mptcp", title: "MPTCP"),
            ProxyOption(id: "interfaceName", title: "网卡名称"),
            ProxyOption(id: "routingMark", title: "路由标记"),
            ProxyOption(id: "ipVersion", title: "IP 版本"),
            ProxyOption(id: "dialerProxy", title: "前置代理"),
        ]
        if ["vmess", "vless", "trojan", "hysteria2", "tuic", "hysteria", "anytls"].contains(t) {
            options += [
                ProxyOption(id: "alpn", title: "ALPN"),
                ProxyOption(id: "skipCertVerify", title: "跳过证书校验"),
                ProxyOption(id: "fingerprint", title: "TLS 指纹 (fingerprint)"),
                ProxyOption(id: "clientFingerprint", title: "客户端指纹"),
                ProxyOption(id: "certificate", title: "证书 (certificate)"),
                ProxyOption(id: "privateKey", title: "私钥 (private-key)"),
                ProxyOption(id: "nameCertVerify", title: "证书名校验 (name-cert-verify)"),
            ]
            if ["vmess", "vless", "trojan"].contains(t) {
                // reality-opts is only parsed for vmess/vless/
                // trojan (tls_opts); other types IGNORE it.
                options += [
                    ProxyOption(id: "realityPublicKey", title: "REALITY 公钥"),
                    ProxyOption(id: "realityShortId", title: "REALITY short-id"),
                    ProxyOption(id: "realityMlkem", title: "REALITY ML-KEM768"),
                ]
            }
        }
        if t == "socks5" || t == "http" {
            // plain_tls: no alpn / client-fingerprint / reality.
            options += [
                ProxyOption(id: "skipCertVerify", title: "跳过证书校验"),
                ProxyOption(id: "fingerprint", title: "TLS 指纹 (fingerprint)"),
                ProxyOption(id: "certificate", title: "证书 (certificate)"),
                ProxyOption(id: "privateKey", title: "私钥 (private-key)"),
                ProxyOption(id: "nameCertVerify", title: "证书名校验 (name-cert-verify)"),
            ]
        }
        if t == "ss" {
            options += [
                ProxyOption(id: "plugin", title: "插件"),
                ProxyOption(id: "udpOverTcp", title: "UDP over TCP"),
                ProxyOption(id: "ssClientFingerprint", title: "客户端指纹"),
            ]
        }
        if t == "snell" {
            options += [
                ProxyOption(id: "snellReuse", title: "复用连接 (reuse)"),
                ProxyOption(id: "clientFingerprint", title: "客户端指纹"),
            ]
        }
        if t == "wireguard" {
            options += [
                ProxyOption(id: "wgMtu", title: "MTU"),
                ProxyOption(id: "wgDns", title: "DNS"),
                ProxyOption(id: "wgPersistentKeepalive", title: "持续保活 (persistent-keepalive)"),
                ProxyOption(id: "wgRefreshServerIpInterval", title: "刷新服务器 IP 间隔"),
                ProxyOption(id: "wgRemoteDnsResolve", title: "远程解析 DNS"),
            ]
        }
        if t == "mieru" {
            options += [
                ProxyOption(id: "mieruMultiplexing", title: "多路复用 (multiplexing)"),
                ProxyOption(id: "mieruHandshakeMode", title: "握手模式 (handshake-mode)"),
                ProxyOption(id: "mieruTrafficPattern", title: "流量模式 (traffic-pattern)"),
            ]
        }
        if t == "ssh" {
            options += [
                ProxyOption(id: "sshHostKey", title: "主机密钥 (host-key)"),
                ProxyOption(id: "sshHostKeyAlgorithms", title: "主机密钥算法 (host-key-algorithms)"),
            ]
        }
        if t == "shadowquic" {
            options += [
                ProxyOption(id: "sqQuicVersions", title: "QUIC 版本 (quic-versions)"),
                ProxyOption(id: "sqUp", title: "上行带宽"),
                ProxyOption(id: "sqDown", title: "下行带宽"),
                ProxyOption(id: "sqUdpOverStream", title: "UDP over Stream"),
                ProxyOption(id: "congestionController", title: "拥塞控制算法"),
            ]
        }
        if t == "tuic" {
            options += [
                ProxyOption(id: "tuicIp", title: "绑定 IP"),
                ProxyOption(id: "congestionController", title: "拥塞控制算法"),
            ]
        }
        if t == "http" {
            options += [ProxyOption(id: "httpHeaders", title: "请求头 (headers)")]
        }
        return options.filter { !shownOptions.contains($0.id) }
    }

    @ViewBuilder
    private var optionsSection: some View {
        if proxy.type != "direct" && proxy.type != "reject" && proxy.type != "openvpn" {
            Section(header: Text("选项").font(.subheadline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
                ForEach(Array(shownOptions).sorted(), id: \.self) { id in optionEditor(id) }
                if !offeredOptionsList.isEmpty { addSettingsButton }
            }
        }
    }

    private var addSettingsButton: some View {
        Button { showOptionsPage = true } label: {
            HStack(spacing: 16) {
                Image(systemName: "plus.circle").foregroundStyle(ConcordTheme.onSurfaceVariant)
                Text("添加设置项").foregroundStyle(ConcordTheme.accent)
                Spacer()
            }.padding(.horizontal, 22).frame(minHeight: 56).contentShape(Rectangle())
        }.buttonStyle(UpstreamInkButtonStyle())
    }

    private var optionsPickerPage: some View {
        VStack(spacing: 0) {
            HStack {
                Button { showOptionsPage = false } label: {
                    Image(systemName: "arrow.left").foregroundStyle(.primary)
                        .frame(width: 44, height: 44).background(ProxyVideoStyle.card, in: Circle())
                }.accessibilityLabel("返回添加代理")
                Spacer()
                Text("添加设置项").font(.system(size: 17, weight: .semibold))
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }.padding(.horizontal, 16).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    optionsGroup("TLS", ids: ProxyFormLogic.tlsOptionIDs)
                    optionsGroup("其他", ids: nil)
                    optionsGroup("连接", ids: ProxyFormLogic.connectionOptionIDs)
                }.padding(.horizontal, 16).padding(.bottom, 24)
            }
        }
        .background(ProxyVideoStyle.background)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }

    @ViewBuilder private func optionsGroup(_ title: String, ids: Set<String>?) -> some View {
        let options = offeredOptionsList.filter { option in
            if let ids { return ids.contains(option.id) }
            return !ProxyFormLogic.tlsOptionIDs.contains(option.id)
                && !ProxyFormLogic.connectionOptionIDs.contains(option.id)
        }
        if !options.isEmpty {
            videoSection(title) {
                videoCard {
                    ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                        if index > 0 { rowDivider }
                        Button {
                            UpstreamHaptics.tap()
                            shownOptions.insert(option.id)
                            showOptionsPage = false
                        } label: {
                            Text(option.title).font(.system(size: 17)).foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                                .padding(.horizontal, 16).contentShape(Rectangle())
                        }.buttonStyle(UpstreamInkButtonStyle())
                    }
                }
            }
        }
    }

    /// One shown option: its editor + a remove button.
    private func optionRow(_ id: String, title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content()
            // v0.2.219 (B): upstream EntryButton.remove is an
            // IconButton (custom_proxies.dart:1366) — tint; this
            // text rendering maps to a TextButton, same style.
            Button("移除「\(title)」") {
                proxy = ProxyFormLogic.removingOption(id, from: proxy)
                shownOptions.remove(id)
            }
                .font(.footnote)
                .foregroundStyle(.red)
                .buttonStyle(UpstreamTintButtonStyle())
        }
    }

    @ViewBuilder
    private func optionEditor(_ id: String) -> some View {
        switch id {
        case "dialerProxy":
            optionRow(id, title: "前置代理") {
                TextField("前置代理（节点/分组名，或 DIRECT）", text: $proxy.dialerProxy)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
        case "plugin":
            optionRow(id, title: "插件") {
                Picker("插件", selection: $proxy.plugin) {
                    Text("无").tag("")
                    ForEach(["obfs", "v2ray-plugin", "gost-plugin", "shadow-tls", "jls"], id: \.self) { Text($0).tag($0) }
                }
                if !proxy.plugin.isEmpty {
                    TextField("插件模式，如 tls / http / websocket", text: $proxy.pluginMode)
                    TextField("插件 Host", text: $proxy.pluginHost)
                    TextField("插件路径", text: $proxy.pluginPath)
                    Toggle("插件 TLS", isOn: $proxy.pluginTls).toggleStyle(UpstreamToggleStyle())
                }
            }
        case "tfo":
            optionRow(id, title: "TCP Fast Open") {
                Toggle("TCP Fast Open", isOn: $proxy.tfo)
                    .toggleStyle(UpstreamToggleStyle())
            }
        case "mptcp":
            optionRow(id, title: "MPTCP") {
                Toggle("MPTCP", isOn: $proxy.mptcp)
                    .toggleStyle(UpstreamToggleStyle())
            }
        case "interfaceName":
            optionRow(id, title: "出口网卡") {
                TextField("出口网卡，如 en0", text: $proxy.interfaceName)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "routingMark":
            optionRow(id, title: "路由标记") {
                TextField("路由标记（数字）", text: optionalIntBinding(\.routingMark))
                    .keyboardType(.numberPad)
            }
        case "ipVersion":
            optionRow(id, title: "IP 版本") {
                Picker("IP 版本", selection: $proxy.ipVersion) {
                    Text("默认").tag("")
                    Text("IPv4").tag("ipv4")
                    Text("IPv6").tag("ipv6")
                    Text("IPv4 优先").tag("ipv4-prefer")
                    Text("IPv6 优先").tag("ipv6-prefer")
                }
                .onChange(of: proxy.ipVersion) { _, _ in UpstreamHaptics.tap() }
            }
        case "alpn":
            optionRow(id, title: "ALPN") {
                TextField("ALPN，多个用逗号隔开", text: listBinding(\.alpn))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "skipCertVerify":
            optionRow(id, title: "跳过证书校验") {
                Toggle("跳过证书校验", isOn: $proxy.skipCertVerify)
                    .toggleStyle(UpstreamToggleStyle())
            }
        case "fingerprint":
            optionRow(id, title: "TLS 指纹") {
                TextField("TLS 指纹，如 chrome", text: $proxy.fingerprint)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "clientFingerprint":
            optionRow(id, title: "客户端指纹") {
                TextField("客户端指纹", text: $proxy.clientFingerprint)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "certificate":
            optionRow(id, title: "证书") {
                Text("证书（PEM 文本）")
                TextEditor(text: $proxy.certificate)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(minHeight: 64)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "privateKey":
            optionRow(id, title: "私钥") {
                Text("私钥（PEM 文本）")
                TextEditor(text: $proxy.privateKey)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(minHeight: 64)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "nameCertVerify":
            optionRow(id, title: "证书名校验") {
                TextField("证书名校验（true/false 或指定名称）", text: $proxy.nameCertVerify)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "realityPublicKey":
            optionRow(id, title: "REALITY 公钥") {
                TextField("REALITY 公钥", text: $proxy.realityPublicKey)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "realityShortId":
            optionRow(id, title: "REALITY short-id") {
                TextField("REALITY short-id", text: $proxy.realityShortId)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "realityMlkem":
            optionRow(id, title: "REALITY ML-KEM768") {
                Toggle("REALITY ML-KEM768", isOn: $proxy.realityMlkem)
                    .toggleStyle(UpstreamToggleStyle())
            }
        case "udpOverTcp":
            optionRow(id, title: "UDP over TCP") {
                Toggle("UDP over TCP", isOn: $proxy.udpOverTcp)
                    .toggleStyle(UpstreamToggleStyle())
            }
        case "ssClientFingerprint":
            optionRow(id, title: "客户端指纹") {
                TextField("客户端指纹", text: $proxy.ssClientFingerprint)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "snellReuse":
            optionRow(id, title: "复用连接") {
                Toggle("复用连接 (reuse)", isOn: $proxy.snellReuse)
                    .toggleStyle(UpstreamToggleStyle())
            }
        case "wgMtu":
            optionRow(id, title: "MTU") {
                TextField("MTU（数字）", text: optionalIntBinding(\.wgMtu))
                    .keyboardType(.numberPad)
            }
        case "wgDns":
            optionRow(id, title: "DNS") {
                TextField("DNS，多个用逗号隔开", text: listBinding(\.wgDns))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "wgPersistentKeepalive":
            optionRow(id, title: "持续保活") {
                TextField("持续保活（秒）", text: optionalIntBinding(\.wgPersistentKeepalive))
                    .keyboardType(.numberPad)
            }
        case "wgRefreshServerIpInterval":
            optionRow(id, title: "刷新服务器 IP 间隔") {
                TextField("刷新服务器 IP 间隔（秒）", text: optionalIntBinding(\.wgRefreshServerIpInterval))
                    .keyboardType(.numberPad)
            }
        case "wgRemoteDnsResolve":
            optionRow(id, title: "远程解析 DNS") {
                Toggle("远程解析 DNS", isOn: $proxy.wgRemoteDnsResolve)
                    .toggleStyle(UpstreamToggleStyle())
            }
        case "mieruMultiplexing":
            optionRow(id, title: "多路复用") {
                TextField("多路复用，如 multiplex", text: $proxy.mieruMultiplexing)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "mieruHandshakeMode":
            optionRow(id, title: "握手模式") {
                TextField("握手模式", text: $proxy.mieruHandshakeMode)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "mieruTrafficPattern":
            optionRow(id, title: "流量模式") {
                TextField("流量模式", text: $proxy.mieruTrafficPattern)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "sshHostKey":
            optionRow(id, title: "主机密钥") {
                TextField("主机密钥，多个用逗号隔开", text: listBinding(\.sshHostKey))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "sshHostKeyAlgorithms":
            optionRow(id, title: "主机密钥算法") {
                TextField("主机密钥算法，多个用逗号隔开", text: listBinding(\.sshHostKeyAlgorithms))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "sqQuicVersions":
            optionRow(id, title: "QUIC 版本") {
                TextField("QUIC 版本，多个用逗号隔开", text: listBinding(\.sqQuicVersions))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "sqUp":
            optionRow(id, title: "上行带宽") {
                TextField("上行带宽，如 10 Mbps", text: $proxy.sqUp)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "sqDown":
            optionRow(id, title: "下行带宽") {
                TextField("下行带宽，如 100 Mbps", text: $proxy.sqDown)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "sqUdpOverStream":
            optionRow(id, title: "UDP over Stream") {
                Toggle("UDP over Stream", isOn: $proxy.sqUdpOverStream)
                    .toggleStyle(UpstreamToggleStyle())
            }
        case "tuicIp":
            optionRow(id, title: "绑定 IP") {
                TextField("绑定 IP", text: $proxy.tuicIp)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "congestionController":
            optionRow(id, title: "拥塞控制算法") {
                TextField("拥塞控制算法，如 bbr", text: $proxy.congestionController)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        case "httpHeaders":
            optionRow(id, title: "请求头") {
                Text("请求头，每行一个 Key: value")
                TextEditor(text: $proxy.httpHeaders)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(minHeight: 64)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        default:
            EmptyView()
        }
    }
}

// MARK: - Raw ("添加到本地") node editor

/// Single-item trigger for the raw-node edit sheet (the row index
/// as the item identity).
private struct RawProxyEditItem: Identifiable {
    let index: Int
    var id: Int { index }
}

/// Edits one raw node definition: quick fields (name / server /
/// port) plus the full definition as editable YAML (G30) — any
/// key (ws-opts, grpc-opts, reality-opts, flow, alpn, …) can be
/// changed there. The YAML is parsed on save; a parse error is
/// shown inline and blocks the save. Delete removes the node
/// from the store (and, via the caller's re-bake, from the
/// profile) for real.
struct RawProxyEditView: View {
    let definition: JSONValue
    var onSave: (JSONValue) -> Void
    var onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var server: String
    @State private var portText: String
    /// G30: the full definition as editable YAML (a plain
    /// mapping, no `- ` list marker). Parsed on save with
    /// YamlParser; a parse error is shown inline and blocks
    /// the save. The quick fields above win over same-named
    /// keys in the YAML.
    @State private var yamlDraft: String
    @State private var yamlError: String?
    /// The values as opened (dirty = changed since open).
    private let originalName: String
    private let originalServer: String
    private let originalPortText: String
    private let originalYamlDraft: String
    @State private var showDiscardConfirm = false

    init(definition: JSONValue, onSave: @escaping (JSONValue) -> Void, onDelete: @escaping () -> Void) {
        self.definition = definition
        self.onSave = onSave
        self.onDelete = onDelete
        let object = definition.objectValue ?? [:]
        _name = State(initialValue: object["name"]?.stringValue ?? "")
        _server = State(initialValue: object["server"]?.stringValue ?? "")
        var port = ""
        if let value = object["port"], case .int(let number) = value {
            port = String(number)
        }
        _portText = State(initialValue: port)
        let draft = YAMLValue.proxyMappingLines(for: definition).joined(separator: "\n")
        _yamlDraft = State(initialValue: draft)
        self.originalName = object["name"]?.stringValue ?? ""
        self.originalServer = object["server"]?.stringValue ?? ""
        self.originalPortText = port
        self.originalYamlDraft = draft
    }

    private var isDirty: Bool {
        name != originalName || server != originalServer || portText != originalPortText
            || yamlDraft != originalYamlDraft
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("基本").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
                    TextField("名称", text: $name)
                    TextField("服务器", text: $server)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField("端口", text: $portText)
                        .keyboardType(.numberPad)
                    Text("上方三项是快捷字段，保存时优先于下面 YAML 里的同名键。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section(header: Text("YAML（直接编辑）").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
                    TextEditor(text: $yamlDraft)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 220)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    if let yamlError {
                        Text(yamlError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    Text("改这里可以改任意参数（传输选项、TLS、flow 等）。保存时先解析 YAML，格式不对会报错并不保存。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Button("删除此节点", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                    // v0.2.219 (B): Form-row button — Ink, like the
                    // other row buttons in this file (the
                    // destructive role only colours the text).
                    .buttonStyle(UpstreamInkButtonStyle())
                }
            }
            .navigationTitle("编辑本地节点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // v0.2.219 (B): toolbar text button — Tint
                    // (v0.2.218 P2-6 precedent).
                    Button("取消") {
                        if isDirty { showDiscardConfirm = true } else { dismiss() }
                    }
                    .buttonStyle(UpstreamTintButtonStyle())
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if save() { dismiss() }
                    }
                    .buttonStyle(UpstreamTintButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .discardChangesGuard(isDirty: isDirty, showConfirm: $showDiscardConfirm) { dismiss() }
    }

    /// Parses the YAML draft; on success the quick fields win
    /// over same-named keys, then the merged object is saved.
    /// Returns false (and shows the error inline) when the YAML
    /// does not parse — the form stays open.
    private func save() -> Bool {
        let parsed: JSONValue
        do {
            parsed = try YamlParser.parse(yamlDraft)
        } catch {
            yamlError = "YAML 解析失败：\(error.localizedDescription)"
            return false
        }
        var dict: [String: JSONValue]
        switch parsed {
        case .object(let object):
            dict = object
        case .array(let items):
            // Tolerate a pasted `- name: …` list item.
            guard items.count == 1, case .object(let object) = items[0] else {
                yamlError = "YAML 顶层必须是一个映射（或单个 - name: … 项）。"
                return false
            }
            dict = object
        default:
            yamlError = "YAML 顶层必须是一个映射。"
            return false
        }
        yamlError = nil
        dict["name"] = .string(name.trimmingCharacters(in: .whitespaces))
        let trimmedServer = server.trimmingCharacters(in: .whitespaces)
        if !trimmedServer.isEmpty { dict["server"] = .string(trimmedServer) }
        if let port = Int(portText.trimmingCharacters(in: .whitespaces)), port > 0 {
            dict["port"] = .int(Int64(port))
        }
        onSave(.object(dict))
        return true
    }
}
