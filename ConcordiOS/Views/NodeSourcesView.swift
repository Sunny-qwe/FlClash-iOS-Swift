import SwiftUI
import UIKit

// MARK: - Node sources
//
// Single-mode editor for a url/file profile (v0.2.247): the old
// dual-mode editor is gone with the custom-subscription system.
//  - root: profile list + custom-profile list + the read-only
//    provenance sections (file-based, works with the tunnel
//    stopped);
//  - per-profile editor: the profile's groups (pick which ones
//    to copy), a "复制为自定义订阅" shortcut that creates an
//    upstream-shaped custom profile pre-filled with the selected
//    groups (+ the proxy providers those groups `use:`) and
//    opens it in CustomProfileView, and the manual-nodes section
//    (clipboard import feeds the shared local nodes).
// The custom-subscription mode (group selection written back
// into a CustomSubscription, attach-subscription flows, applyNow
// with bake + validateBakedSubscription + noteBaked) is DELETED,
// not rewired: upstream rs.2 has no node-sources page at all
// (no node_sources.dart under lib/views/profiles/), and every
// one of those flows now lives in the upstream-shaped editor —
// groups/rules/providers in CustomProfileView, import via its
// app-bar 导入 button, activation via ProfilesView. The copy
// shortcut itself is kept deliberately: it only creates a
// CustomProfile (the upstream feature) pre-filled from a
// profile, the way upstream's Import button fills one from
// YAML — it is not a parallel custom system.
// The old copy wrote the groups into the subscription and then
// baked it into the host profile; the new copy writes them into
// a standalone CustomProfile whose buildConfigYAML renders the
// complete config, so each `use:` name also needs a provider
// reference (recreated below from the source profile's own
// `proxy-providers:` section). A `use:` name with no
// declaration is left dangling on purpose: the editor's
// validate() flags it as a missing provider instead of this
// page inventing a provider definition.

struct NodeSourcesView: View {
    /// The profile being edited, or nil for the root list.
    let profileId: UUID?

    init(profileId: UUID? = nil) {
        self.profileId = profileId
    }

    var body: some View {
        if profileId == nil {
            NodeSourcesRootView()
        } else {
            NodeSourcesEditorView(profileId: profileId)
        }
    }
}

// MARK: - Root: profile list + provenance

private struct NodeSourcesRootView: View {
    @EnvironmentObject private var profileStore: ProfileStore
    /// Upstream-shaped custom profiles (CustomProfileStore) —
    /// the old CustomSubscriptionStore list is gone with the
    /// bake system. Tap opens the profile in CustomProfileView.
    @ObservedObject private var customProfileStore = CustomProfileStore.shared
    @StateObject private var customProxyStore = CustomProxyStore()
    @State private var sections: [NodeSourceSection] = []
    @State private var createdProfileID: UUID?
    @State private var showCreatedEditor = false

    var body: some View {
        List {
            Section("选择一个订阅，管理它的节点来源") {
                ForEach(profileStore.profiles) { profile in
                    NavigationLink {
                        NodeSourcesView(profileId: profile.id).modifier(FullScreenDragBack())
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(profile.name).font(.headline)
                                Text(profile.kind == .url ? "远程订阅" : "本地文件")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
                ForEach(customProfileStore.profiles) { custom in
                    NavigationLink {
                        CustomProfileView(profileID: custom.id).modifier(FullScreenDragBack())
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(custom.name).font(.headline)
                                Text("自定义配置 · \(custom.groups.count) 分组")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
                Button {
                    let created = customProfileStore.addProfile()
                    createdProfileID = created.id
                    showCreatedEditor = true
                } label: {
                    Label("新建自定义配置", systemImage: "plus")
                }
                .buttonStyle(UpstreamInkButtonStyle())
            }
            if sections.isEmpty {
                Section {
                    Text("暂无节点来源：先导入一个订阅，或在「代理」里添加自定义节点")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("节点来源（只读）")
                }
            }
            ForEach(sections) { section in
                Section("\(section.profileName) · \(section.kindLabel)（\(section.nodes.count) 个）") {
                    ForEach(section.nodes) { node in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(node.name).font(.footnote)
                                if !node.type.isEmpty || node.provider != nil {
                                    Text(nodeDetail(node))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                    }
                }
            }
        }
        // v0.2.66: tab-bar clearance for pushed pages
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .font(.footnote.weight(.semibold))
        .navigationTitle("节点来源")
        .navigationBarTitleDisplayMode(.inline)
        .concordNativeNavigationChrome()
        .navigationDestination(isPresented: $showCreatedEditor) {
            if let createdProfileID {
                CustomProfileView(profileID: createdProfileID, isNew: true)
            }
        }
        .task {
            let profiles = profileStore.profiles
            let customs = customProxyStore.proxies
            let raws = customProxyStore.rawProxies
            let storeRef = profileStore
            sections = await Task.detached(priority: .userInitiated) {
                NodeSourceSection.buildSections(profiles: profiles, customProxies: customs, rawProxies: raws, store: storeRef)
            }.value
        }
    }

    private func nodeDetail(_ node: NodeSourceSection.NodeEntry) -> String {
        var parts: [String] = []
        if !node.type.isEmpty { parts.append(node.type) }
        if let provider = node.provider, !provider.isEmpty {
            parts.append("提供方：\(provider)")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Per-profile editor (url/file profiles only)

private struct NodeSourcesEditorView: View {
    let profileId: UUID?

    @EnvironmentObject private var profileStore: ProfileStore
    @ObservedObject private var customProfileStore = CustomProfileStore.shared
    @StateObject private var customProxyStore = CustomProxyStore()
    @State private var localGroups: [ProfileStore.LocalProxyGroup] = []
    /// The source profile's `proxy-providers:` declarations —
    /// the copy recreates the ones the selected groups `use:`
    /// as references in the new custom profile.
    @State private var localProviders: [ProfileStore.LocalProxyProvider] = []
    /// Groups to copy (smart defaults, as before: groups with
    /// `use:` first, else Selector / URLTest / Smart).
    @State private var selectedGroupNames: Set<String> = []
    @State private var groupSearch = ""
    @State private var showCopyConfirm = false
    @State private var clipboardMessage: String?
    @State private var createdProfileID: UUID?
    @State private var showCreatedEditor = false

    private var profile: Profile? {
        profileId.flatMap { id in profileStore.profiles.first(where: { $0.id == id }) }
    }

    private var visibleGroups: [ProfileStore.LocalProxyGroup] {
        guard !groupSearch.isEmpty else { return localGroups }
        return localGroups.filter { $0.name.localizedCaseInsensitiveContains(groupSearch) }
    }

    var body: some View {
        List {
            if let profile {
                Section("分组（选择复制到自定义配置的分组）") {
                    if localGroups.isEmpty {
                        Text("这个订阅里还没有分组。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        TextField("搜索分组", text: $groupSearch)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        HStack {
                            Button(selectedGroupNames.count == localGroups.count ? "取消全选" : "全选") {
                                if selectedGroupNames.count == localGroups.count {
                                    selectedGroupNames.removeAll()
                                } else {
                                    selectedGroupNames = Set(localGroups.map { $0.name })
                                }
                            }
                            .buttonStyle(UpstreamTintButtonStyle())
                            Spacer()
                            Text("已选 \(selectedGroupNames.count) / \(localGroups.count)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(visibleGroups, id: \.name) { group in
                            Button {
                                if selectedGroupNames.contains(group.name) {
                                    selectedGroupNames.remove(group.name)
                                } else {
                                    selectedGroupNames.insert(group.name)
                                }
                            } label: {
                                HStack {
                                    Image(systemName: selectedGroupNames.contains(group.name) ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(selectedGroupNames.contains(group.name) ? ConcordTheme.accent : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(group.name).font(.headline)
                                        Text("\(group.type) · \(group.nodeNames.count) 个节点")
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(UpstreamInkButtonStyle())
                        }
                    }
                }
                Section {
                    Text("复制一份成为自定义配置后，就能在自定义配置编辑器里管理它的分组、规则和提供方（原订阅不受影响）。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("复制为自定义配置") { showCopyConfirm = true }
                        .buttonStyle(UpstreamInkButtonStyle())
                        .disabled(selectedGroupNames.isEmpty)
                }
                Section("手动节点") {
                    ForEach(customProxyStore.proxies) { node in
                        NavigationLink {
                            CustomProxiesView().modifier(FullScreenDragBack())
                        } label: {
                            HStack {
                                Text(node.name).font(.headline)
                                Spacer()
                                Text(node.type)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button { Task { await importClipboardLinks() } } label: {
                        Label("从剪贴板导入节点链接", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                    NavigationLink {
                        CustomProxiesView().modifier(FullScreenDragBack())
                    } label: {
                        Label("新建 / 管理手动节点", systemImage: "plus")
                    }
                    if let clipboardMessage {
                        Text(clipboardMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        // v0.2.66: tab-bar clearance for pushed pages
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .font(.footnote.weight(.semibold))
        .navigationTitle(profile?.name ?? "节点来源")
        .navigationBarTitleDisplayMode(.inline)
        .concordNativeNavigationChrome()
        .task { await loadGroups() }
        .alert("复制为自定义配置？", isPresented: $showCopyConfirm) {
            Button("复制") { createCopy() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会新建一个自定义配置，复制当前订阅已选分组的成员，原订阅不受影响。")
        }
        .navigationDestination(isPresented: $showCreatedEditor) {
            if let createdProfileID {
                CustomProfileView(profileID: createdProfileID, isNew: true)
            }
        }
    }

    private func loadGroups() async {
        guard let profile else { return }
        let storeRef = profileStore
        let parsed = await Task.detached(priority: .userInitiated) {
            storeRef.localProxyGroups(for: profile)
        }.value
        localGroups = parsed?.groups ?? []
        localProviders = parsed?.providers ?? []
        if selectedGroupNames.isEmpty {
            // Smart defaults (FlClash _selectedGroups): groups with
            // `use:` first, else Selector / URLTest / Smart (smart
            // picks like url-test, so it belongs in the same set).
            let withUse = localGroups.filter { !$0.useProviders.isEmpty }
            selectedGroupNames = Set(
                withUse.isEmpty
                    ? localGroups.filter { $0.type == "select" || $0.type == "url-test" || $0.type == "smart" }.map { $0.name }
                    : withUse.map { $0.name }
            )
        }
    }

    /// Create a custom profile copying this profile's selected
    /// groups (the old createCopy, minus the bake: the copy is
    /// a standalone CustomProfile now, edited in
    /// CustomProfileView and activated via
    /// ProfileStore.activateCustomProfile — there is no host
    /// profile to bake into and no "立即应用" step here).
    private func createCopy() {
        guard let profile else { return }
        var custom = customProfileStore.addProfile(name: "\(profile.name)（自定义）")
        custom.groups = localGroups
            .filter { selectedGroupNames.contains($0.name) }
            .map { group in
                CustomProfileGroup(
                    name: group.name,
                    type: CustomProfileGroupType(rawValue: group.type) ?? .select,
                    members: group.nodeNames,
                    useProviders: group.useProviders,
                    url: group.testURL,
                    hidden: group.hidden,
                    filter: group.filter,
                    excludeFilter: group.excludeFilter,
                    icon: group.icon)
            }
        // S-P3: a copied group needs its member NODE definitions,
        // not just the member names — activation only passes
        // CustomProxyStore().rawProxies as the built YAML's
        // `proxies:`, so a direct-member group whose nodes live in
        // the source subscription's `proxies:` section would
        // otherwise be dangling (the core rejects the config on
        // switch, while the editor shows a normal "N 个成员" row).
        // Copy those definitions into the shared manual node
        // library (addRawProxies dedupes by name). A member that
        // names another group pulls that group in transitively;
        // built-in targets (DIRECT / REJECT …) and provider
        // nodes (a `use:` group's members) need no definition.
        var queue = custom.groups
        while let group = queue.popLast() {
            for member in group.members {
                guard !custom.groups.contains(where: { $0.name == member }),
                      let nested = localGroups.first(where: { $0.name == member }) else { continue }
                let copy = CustomProfileGroup(
                    name: nested.name,
                    type: CustomProfileGroupType(rawValue: nested.type) ?? .select,
                    members: nested.nodeNames,
                    useProviders: nested.useProviders,
                    url: nested.testURL,
                    hidden: nested.hidden,
                    filter: nested.filter,
                    excludeFilter: nested.excludeFilter,
                    icon: nested.icon)
                custom.groups.append(copy)
                queue.append(copy)
            }
        }
        copyMemberNodeDefinitions(for: custom.groups, from: profile)
        // Every `use:` name the copied groups name needs a
        // definition in the new profile, or buildConfigYAML
        // throws missingProvider at activation. Recreate each
        // one from the source profile's own `proxy-providers:`
        // declaration (http → same URL, file → same path). A
        // name with no declaration is left dangling on purpose:
        // the editor flags it as a missing provider instead of
        // this page inventing a definition.
        var refs: [CustomProfileProviderRef] = []
        for name in Set(custom.groups.flatMap(\.useProviders)) {
            guard !refs.contains(where: { $0.name == name }),
                  let declared = localProviders.first(where: { $0.name == name }) else { continue }
            if declared.type.lowercased() == "file" {
                refs.append(CustomProfileProviderRef(
                    name: name, kind: .file,
                    path: declared.path.isEmpty ? nil : declared.path))
            } else {
                refs.append(CustomProfileProviderRef(
                    name: name, kind: .http,
                    url: declared.url.isEmpty ? nil : declared.url))
            }
        }
        custom.proxyProviders = refs
        customProfileStore.updateProfile(custom)
        createdProfileID = custom.id
        showCreatedEditor = true
    }

    /// Read the source profile's `proxies:` definitions from its
    /// YAML file (absolutePathForPreflight — the downloaded /
    /// local file in the App Group) and copy the ones the copied
    /// groups name as members into the manual node library, so
    /// buildConfigYAML emits them under `proxies:`. Best-effort:
    /// when the file cannot be read or parsed, the groups are
    /// still copied and validate() flags the dangling members at
    /// edit time instead of failing the copy here.
    private func copyMemberNodeDefinitions(for groups: [CustomProfileGroup], from profile: Profile) {
        let memberNames = Set(groups.flatMap(\.members))
            .subtracting(groups.map(\.name))
            .subtracting(CustomProfileGroup.reservedTargets14)
        guard !memberNames.isEmpty,
              let path = profileStore.absolutePathForPreflight(profile),
              let text = try? String(contentsOfFile: path, encoding: .utf8),
              let doc = try? YamlParser.parse(text),
              case .object(let top) = doc else { return }
        let definitions = (top["proxies"]?.arrayValue ?? []).filter { value in
            guard case .object(let dict) = value,
                  case .string(let name) = dict["name"] else { return false }
            return memberNames.contains(name)
        }
        CustomProxyStore().addRawProxies(definitions)
    }

    /// Clipboard import is general (paste node links → local
    /// nodes), not custom-subscription work: it feeds
    /// CustomProxyStore only now — the old version also wrote
    /// the imported nodes into the custom subscription's
    /// selected groups, which no longer exists. Imported nodes
    /// are picked up as group members from the custom profile
    /// editor's members picker.
    private func importClipboardLinks() async {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            clipboardMessage = "剪贴板里没有内容"
            return
        }
        let lines = UnifiedImporter.nonEmptyLines(text)
        var added: [String] = []
        var failed = 0
        for line in lines {
            switch NodeLinkParser.parse(line) {
            case .success(let node):
                if !customProxyStore.rawProxies.contains(where: { $0.objectValue?["name"]?.stringValue == node.name }) {
                    customProxyStore.rawProxies.append(node.jsonValue)
                    added.append(node.name)
                }
            case .failure:
                failed += 1
            }
        }
        customProxyStore.save()
        clipboardMessage = added.isEmpty
            ? "剪贴板里没有可导入的节点链接\(failed > 0 ? "（\(failed) 行解析失败）" : "")"
            : "已导入 \(added.count) 个本地节点\(failed > 0 ? "，\(failed) 行解析失败" : "")，可在自定义配置的成员里选用"
    }
}

// MARK: - Read-only provenance (kept from the previous version)

struct NodeSourceSection: Identifiable {
    var id: UUID { profileID }
    let profileID: UUID
    let profileName: String
    let kindLabel: String
    var nodes: [NodeEntry]

    struct NodeEntry: Identifiable, Hashable {
        var id: String { name }
        let name: String
        var type: String
        /// Proxy-provider the node came from, when it did not come
        /// from the profile's own `proxies:` section.
        var provider: String?

        init(name: String, type: String, provider: String? = nil) {
            self.name = name
            self.type = type
            self.provider = provider
        }
    }

    /// Local provenance only: every profile's own `proxies:` names
    /// plus the locally added custom nodes. Pure file work (no
    /// @Published state touched), so it runs in a detached task.
    static func buildSections(profiles: [Profile], customProxies: [CustomProxy], rawProxies: [JSONValue], store: ProfileStore) -> [NodeSourceSection] {
        var built: [NodeSourceSection] = profiles.map { profile in
            let nodes: [NodeEntry]
            if let parsed = store.localProxyGroups(for: profile) {
                nodes = parsed.nodes.map {
                    NodeEntry(name: $0.name, type: $0.type == "unknown" ? "" : $0.type, provider: $0.provider)
                }
            } else {
                nodes = store.localNodeNames(for: profile).map {
                    NodeEntry(name: $0, type: "")
                }
            }
            return NodeSourceSection(
                profileID: profile.id,
                profileName: profile.name,
                kindLabel: profile.kind.rawValue,
                nodes: nodes
            )
        }
        let customNames = customProxies.map { NodeEntry(name: $0.name, type: $0.type) }
            + rawProxies.compactMap { value -> NodeEntry? in
                guard let name = value.objectValue?["name"]?.stringValue else { return nil }
                return NodeEntry(name: name, type: value.objectValue?["type"]?.stringValue ?? "")
            }
        if !customNames.isEmpty {
            built.append(NodeSourceSection(
                profileID: UUID(),
                profileName: "自定义节点",
                kindLabel: "本地添加",
                nodes: customNames
            ))
        }
        return built.filter { !$0.nodes.isEmpty }
    }
}
