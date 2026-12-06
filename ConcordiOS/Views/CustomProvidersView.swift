import SwiftUI

// MARK: - External resources page (v0.2.247, Package C; editable v0.2.249, S-P9)
//
// Upstream shape: FlClash rs.2 lib/views/profiles/custom/
// providers.dart (CustomProvidersView): two sections (代理 / 规则)
// of the providers actually referenced by groups / rules, each row
// name + last-update (+ edit button for proxy providers, opening
// the 10 upstream options). Upstream's own page is read-only —
// providers arrive through import / the group `use:` picker —
// but the Swift store already has the full CRUD
// (add/update/deleteProxyProvider + add/update/deleteRuleProvider)
// with zero UI callers, so a provider could only enter through
// import / migration / copy and could never be fixed or removed
// afterwards (S-P9). This page therefore adds the CRUD around the
// upstream shape: every DEFINED provider is listed (not only the
// referenced ones — a just-added provider shows before any group
// uses it), with add (+ menu), edit (source URL / path, interval,
// behavior / format; the proxy options sheet stays one tap away
// inside the edit sheet) and swipe-to-delete, plus the missing-
// reference rows upstream shows (red + info). A provider the
// profile's groups/rules reference but does not define is still
// flagged, never silently invented here.

struct CustomProvidersView: View {
    let profileID: UUID

    @ObservedObject private var store = CustomProfileStore.shared
    @EnvironmentObject private var profileStore: ProfileStore
    @StateObject private var clashStore = ClashProviderStore()
    @State private var editingProvider: CustomProviderEditDraft?
    @State private var invalidInfoName: String?
    /// (ref, isRule) pending a delete confirm.
    @State private var deleteTarget: CustomProfileProviderRef?
    @State private var deleteTargetIsRule = false
    @State private var showPageMenu = false
    @Environment(\.dismiss) private var dismiss

    private var profile: CustomProfile? { store.profile(id: profileID) }

    /// Every DEFINED provider (S-P9): upstream's page lists only
    /// the referenced ones, but an added provider must show before
    /// any group/rule uses it, and a defined-but-unreferenced one
    /// must be deletable.
    private var definedProxyProviders: [CustomProfileProviderRef] {
        (profile?.proxyProviders ?? []).sorted { $0.name < $1.name }
    }

    private var definedRuleProviders: [CustomProfileProviderRef] {
        (profile?.ruleProviders ?? []).sorted { $0.name < $1.name }
    }

    /// Referenced names with no definition (upstream's invalid
    /// rows): shown red, never silently invented.
    private var missingProxyNames: [String] {
        Array(profile?.referencedProxyProviders ?? [])
            .filter { name in !(profile?.proxyProviders.contains(where: { $0.name == name }) ?? false) }
            .sorted()
    }

    private var missingRuleNames: [String] {
        Array(profile?.referencedRuleProviders ?? [])
            .filter { name in !(profile?.ruleProviders.contains(where: { $0.name == name }) ?? false) }
            .sorted()
    }

    private var isEmpty: Bool {
        definedProxyProviders.isEmpty && definedRuleProviders.isEmpty
            && missingProxyNames.isEmpty && missingRuleNames.isEmpty
    }

    var body: some View {
        Group {
            if profile == nil {
                ContentUnavailableView("配置不存在", systemImage: "doc",
                                       description: Text("该自定义配置已被删除。"))
            } else if isEmpty {
                CustomProfilePagesEmptyState(title: "暂无外部资源", artwork: .providers) {
                    showPageMenu = true
                }
            } else {
                List {
                    if !definedProxyProviders.isEmpty || !missingProxyNames.isEmpty {
                        Section("代理") {
                            ForEach(definedProxyProviders) { ref in
                                proxyRow(ref: ref)
                            }
                            .onDelete { offsets in
                                for index in offsets {
                                    deleteTarget = definedProxyProviders[index]
                                    deleteTargetIsRule = false
                                }
                            }
                            ForEach(missingProxyNames, id: \.self) { name in
                                missingRow(name: name)
                            }
                        }
                    }
                    if !definedRuleProviders.isEmpty || !missingRuleNames.isEmpty {
                        Section("规则") {
                            ForEach(definedRuleProviders) { ref in
                                ruleRow(ref: ref)
                            }
                            .onDelete { offsets in
                                for index in offsets {
                                    deleteTarget = definedRuleProviders[index]
                                    deleteTargetIsRule = true
                                }
                            }
                            ForEach(missingRuleNames, id: \.self) { name in
                                missingRow(name: name)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .background(ConcordTheme.pageBackground)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ConcordTheme.pageBackground.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            ReferenceWhitePageBar(title: "外部资源", onBack: { dismiss() }) {
                CustomProfilePagesAddButton(label: "添加提供方菜单", identifier: "customProviders.add") {
                    showPageMenu.toggle()
                }
                .disabled(profile == nil)
            }
            .accessibilityIdentifier("customProviders.pageBar")
        }
        .overlayPreferenceValue(CustomProfilePagesMenuAnchorKey.self) { anchor in
            GeometryReader { geometry in
                if showPageMenu, let anchor {
                    ReferenceAnchoredMenuOverlay(anchor: geometry[anchor], availableSize: geometry.size,
                        items: pageMenuItems, identifier: "customProviders.menu", onDismiss: { showPageMenu = false })
                }
            }
        }
        .onDisappear { showPageMenu = false }
        .alert("提供方不存在", isPresented: Binding(
            get: { invalidInfoName != nil },
            set: { if !$0 { invalidInfoName = nil } }
        )) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("提供方「\(invalidInfoName ?? "")」不存在：它被策略组或规则引用，但该配置没有定义它。")
        }
        .alert("删除提供方", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )) {
            Button("删除", role: .destructive) { deleteConfirmed() }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            if let target = deleteTarget {
                let users = providerUsers(target, isRule: deleteTargetIsRule)
                if users.isEmpty {
                    Text("确定删除提供方「\(target.name)」吗？")
                } else {
                    Text("提供方「\(target.name)」正被\(users.joined(separator: "、"))使用，删除后这些引用会失效。")
                }
            } else {
                Text("")
            }
        }
        .sheet(item: $editingProvider) { draft in
            CustomProviderEditView(profileID: profileID, draft: draft)
        }
    }

    private var pageMenuItems: [ReferenceScreenshotMenuItem] {
        [
            ReferenceScreenshotMenuItem(title: "添加代理提供方", systemImage: "globe", isEnabled: profile != nil,
                                        accessibilityID: "customProviders.menu.proxy") {
                showPageMenu = false
                editingProvider = CustomProviderEditDraft(
                    ref: CustomProfileProviderRef(name: "代理提供方"),
                    isRule: false, isNew: true)
            },
            ReferenceScreenshotMenuItem(title: "添加规则提供方", systemImage: "list.bullet.rectangle", isEnabled: profile != nil,
                                        accessibilityID: "customProviders.menu.rule") {
                showPageMenu = false
                editingProvider = CustomProviderEditDraft(
                    ref: CustomProfileProviderRef(name: "规则提供方"),
                    isRule: true, isNew: true)
            }
        ]
    }

    /// Where a provider is referenced, for the delete confirm
    /// (same shape as the group in-use confirm).
    private func providerUsers(_ ref: CustomProfileProviderRef, isRule: Bool) -> [String] {
        guard let profile else { return [] }
        if isRule {
            return profile.rules
                .filter { $0.ruleProvider == ref.name }
                .map { "规则「\($0.yamlLine)」" }
        }
        return profile.groups
            .filter { $0.useProviders.contains(ref.name) }
            .map { "策略组「\($0.name)」" }
    }

    private func deleteConfirmed() {
        guard let target = deleteTarget, let profile else { deleteTarget = nil; return }
        if deleteTargetIsRule {
            store.deleteRuleProvider(target, in: profile)
        } else {
            store.deleteProxyProvider(target, in: profile)
        }
        deleteTarget = nil
    }

    /// One-line source summary for a row subtitle.
    private func sourceSummary(_ ref: CustomProfileProviderRef) -> String? {
        if ref.kind == .file {
            if ref.linkedProfileId != nil { return "关联订阅（文件来源）" }
            if ref.linkedClashProviderId != nil { return "关联规则提供方记录（文件来源）" }
            return ref.path?.isEmpty == false ? ref.path : "未设置文件路径"
        }
        if ref.linkedProfileId != nil { return "关联订阅" }
        if ref.linkedClashProviderId != nil { return "关联规则提供方记录" }
        return ref.url?.isEmpty == false ? ref.url : "未设置链接"
    }

    @ViewBuilder
    private func proxyRow(ref: CustomProfileProviderRef) -> some View {
        let linkedProfile = profileStore.profiles.first(where: { $0.name == ref.name })
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ref.name)
                    .font(.body)
                    .foregroundStyle(Color(.label))
                    .lineLimit(1)
                if let text = CustomProfileUI.lastUpdateText(linkedProfile?.updatedAt) {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                } else if let summary = sourceSummary(ref) {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                editingProvider = CustomProviderEditDraft(ref: ref, isRule: false, isNew: false)
            } label: {
                Image(systemName: "pencil")
                    .foregroundStyle(Color(.label))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func ruleRow(ref: CustomProfileProviderRef) -> some View {
        let record = clashStore.providers.first(where: { $0.label == ref.name })
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ref.name)
                    .font(.body)
                    .foregroundStyle(Color(.label))
                    .lineLimit(1)
                if let text = CustomProfileUI.lastUpdateText(record?.updatedAt) {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                } else if let summary = sourceSummary(ref) {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                        .lineLimit(1)
                }
                if let behavior = ref.behavior, !behavior.isEmpty {
                    Text("behavior：\(behavior)\(ref.format.map { " · \($0)" } ?? "")")
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                }
            }
            Spacer()
            Button {
                editingProvider = CustomProviderEditDraft(ref: ref, isRule: true, isNew: false)
            } label: {
                Image(systemName: "pencil")
                    .foregroundStyle(Color(.label))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func missingRow(name: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.body)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                invalidInfoName = name
            } label: {
                Image(systemName: "info.circle")
                    .foregroundStyle(.red)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
        }
    }
}

/// One provider being added / edited (S-P9). The sheet edits a
/// draft; nothing is written to the store until 保存, so cancelling
/// an add leaves no placeholder behind.
private struct CustomProviderEditDraft: Identifiable {
    var id: String { ref.id }
    var ref: CustomProfileProviderRef
    var isRule: Bool
    var isNew: Bool
}

/// Add / edit form for one provider (S-P9): name, source kind
/// (http/file) + URL / path, update interval, and — for rule
/// providers — behavior / format. A linked provider (a proxy
/// provider pointing at a URL profile, or a rule provider pointing
/// at a ClashProvider record) takes its source from the linked
/// record (S-P10 resolves it at build time); the URL / path fields
/// stay editable as the fallback, and the note says so.
private struct CustomProviderEditView: View {
    let profileID: UUID
    let draft: CustomProviderEditDraft

    @ObservedObject private var store = CustomProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var ref: CustomProfileProviderRef
    @State private var intervalText: String
    @State private var showOptions = false
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?

    init(profileID: UUID, draft: CustomProviderEditDraft) {
        self.profileID = profileID
        self.draft = draft
        _ref = State(initialValue: draft.ref)
        _intervalText = State(initialValue: draft.ref.interval.map(String.init) ?? "")
    }

    private var isLinked: Bool {
        ref.linkedProfileId != nil || ref.linkedClashProviderId != nil
    }

    private var validationError: String? {
        let name = ref.name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return "请填写提供方名称。" }
        if !isLinked {
            if ref.kind == .http, (ref.url ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                return "请填写来源链接。"
            }
            if ref.kind == .file, (ref.path ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                return "请填写文件路径。"
            }
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("提供方") {
                    HStack {
                        Text("名称").foregroundStyle(Color(.label))
                        Spacer()
                        TextField("必填", text: $ref.name)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(Color(.label))
                    }
                    Picker("来源", selection: $ref.kind) {
                        Text("链接").tag(CustomProfileProviderKind.http)
                        Text("文件").tag(CustomProfileProviderKind.file)
                    }
                    .pickerStyle(.segmented)
                    if ref.kind == .http {
                        HStack {
                            Text("链接").foregroundStyle(Color(.label))
                            Spacer()
                            TextField("https://…", text: Binding(
                                get: { ref.url ?? "" },
                                set: { ref.url = $0.isEmpty ? nil : $0 }
                            ))
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(Color(.label))
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        }
                    } else {
                        HStack {
                            Text("文件路径").foregroundStyle(Color(.label))
                            Spacer()
                            TextField("绝对路径", text: Binding(
                                get: { ref.path ?? "" },
                                set: { ref.path = $0.isEmpty ? nil : $0 }
                            ))
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(Color(.label))
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        }
                    }
                    HStack {
                        Text("更新间隔").foregroundStyle(Color(.label))
                        Spacer()
                        TextField("选填", text: $intervalText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                            .foregroundStyle(Color(.label))
                            .frame(width: 90)
                        Text("秒")
                            .font(.body)
                            .foregroundStyle(Color(.secondaryLabel))
                    }
                    if isLinked {
                        Text("该提供方已关联订阅 / 规则提供方记录：来源取自关联记录；这里的链接 / 路径仅在关联记录不可读时作备用。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                if draft.isRule {
                    Section("规则") {
                        Picker("行为", selection: Binding(
                            get: { ref.behavior ?? "" },
                            set: { ref.behavior = $0.isEmpty ? nil : $0 }
                        )) {
                            Text("默认（classical）").tag("")
                            Text("domain").tag("domain")
                            Text("ipcidr").tag("ipcidr")
                            Text("classical").tag("classical")
                        }
                        Picker("格式", selection: Binding(
                            get: { ref.format ?? "" },
                            set: { ref.format = $0.isEmpty ? nil : $0 }
                        )) {
                            Text("自动").tag("")
                            Text("yaml").tag("yaml")
                            Text("text").tag("text")
                            Text("mrs").tag("mrs")
                        }
                        Text("未填行为时核心按 classical 处理；格式留空时核心自动识别。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else if !draft.isNew {
                    Section("选项") {
                        Button { showOptions = true } label: {
                            HStack {
                                Text("提供方选项").foregroundStyle(Color(.label))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(Color(.tertiaryLabel))
                            }
                        }
                        .buttonStyle(.plain)
                        Text("健康检查、名称前后缀与连接选项（上游的 10 个选项）。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                if !draft.isNew {
                    Section {
                        Button("删除提供方", role: .destructive) { showDeleteConfirm = true }
                    }
                }
            }
            .navigationTitle(draft.isNew
                ? (draft.isRule ? "添加规则提供方" : "添加代理提供方")
                : (draft.isRule ? "编辑规则提供方" : "编辑代理提供方"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
            .alert("删除提供方", isPresented: $showDeleteConfirm) {
                Button("删除", role: .destructive) { delete() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("确定删除提供方「\(ref.name)」吗？")
            }
            .sheet(isPresented: $showOptions) {
                CustomProxyProviderOptionsView(profileID: profileID, provider: ref)
            }
        }
        .formSheetChrome()
    }

    private func save() {
        guard let profile = store.profile(id: profileID) else { return }
        if let error = validationError {
            errorMessage = error
            return
        }
        var edited = ref
        edited.name = edited.name.trimmingCharacters(in: .whitespaces)
        edited.interval = intervalText.isEmpty ? nil : Int(intervalText)
        if draft.isNew {
            // add* appends a placeholder with a fresh id; retarget
            // the draft onto that id, then update it in place.
            let created = draft.isRule
                ? store.addRuleProvider(to: profile)
                : store.addProxyProvider(to: profile)
            guard let created else { return }
            edited.id = created.id
            if draft.isRule {
                store.updateRuleProvider(edited, in: profile)
            } else {
                store.updateProxyProvider(edited, in: profile)
            }
        } else if draft.isRule {
            store.updateRuleProvider(edited, in: profile)
        } else {
            store.updateProxyProvider(edited, in: profile)
        }
        dismiss()
    }

    private func delete() {
        guard let profile = store.profile(id: profileID) else { return }
        if draft.isRule {
            store.deleteRuleProvider(ref, in: profile)
        } else {
            store.deleteProxyProvider(ref, in: profile)
        }
        dismiss()
    }
}

// MARK: - Proxy provider options (providers.dart _ProxyProviderOptionsView)

/// The 10 upstream provider options, as a dynamic add-entry list
/// (providers.dart _ProviderOption). Sections: 健康检查 (url /
/// interval / timeout / lazy / expectedStatus), 名称
/// (additionalPrefix / additionalSuffix), 连接 (udp /
/// skipCertVerify / ipVersion). Each shown option has a remove
/// button that clears it back to unset.
private enum CustomProviderOption: String, CaseIterable {
    case url, interval, timeout, lazy, expectedStatus
    case additionalPrefix, additionalSuffix
    case udp, skipCertVerify, ipVersion

    var label: String {
        switch self {
        case .url: return "测速地址"
        case .interval: return "测速间隔"
        case .timeout: return "超时"
        case .lazy: return "按需测速"
        case .expectedStatus: return "期望状态码"
        case .additionalPrefix: return "名称前缀"
        case .additionalSuffix: return "名称后缀"
        case .udp: return "UDP"
        case .skipCertVerify: return "跳过证书验证"
        case .ipVersion: return "IP 版本"
        }
    }

    var section: String {
        switch self {
        case .url, .interval, .timeout, .lazy, .expectedStatus: return "健康检查"
        case .additionalPrefix, .additionalSuffix: return "名称"
        case .udp, .skipCertVerify, .ipVersion: return "连接"
        }
    }

    func isSet(in options: CustomProfileProviderOptions) -> Bool {
        switch self {
        case .url: return options.healthCheck.url != nil
        case .interval: return options.healthCheck.interval != nil
        case .timeout: return options.healthCheck.timeout != nil
        case .lazy: return options.healthCheck.lazy != nil
        case .expectedStatus: return options.healthCheck.expectedStatus != nil
        case .additionalPrefix: return options.proxyOverride.additionalPrefix != nil
        case .additionalSuffix: return options.proxyOverride.additionalSuffix != nil
        case .udp: return options.proxyOverride.udp != nil
        case .skipCertVerify: return options.proxyOverride.skipCertVerify != nil
        case .ipVersion: return options.proxyOverride.ipVersion != nil
        }
    }

    /// Upstream reset(): the value an option starts from when added.
    func reset(_ options: CustomProfileProviderOptions) -> CustomProfileProviderOptions {
        var out = options
        switch self {
        case .url: out.healthCheck.url = CustomProfileStore.defaultTestURL
        case .interval: out.healthCheck.interval = 300
        case .timeout: out.healthCheck.timeout = 5000
        case .lazy: out.healthCheck.lazy = true
        case .expectedStatus: out.healthCheck.expectedStatus = ""
        case .additionalPrefix: out.proxyOverride.additionalPrefix = ""
        case .additionalSuffix: out.proxyOverride.additionalSuffix = ""
        case .udp: out.proxyOverride.udp = true
        case .skipCertVerify: out.proxyOverride.skipCertVerify = true
        case .ipVersion: out.proxyOverride.ipVersion = "dual"
        }
        return out
    }

    func clear(_ options: CustomProfileProviderOptions) -> CustomProfileProviderOptions {
        var out = options
        switch self {
        case .url: out.healthCheck.url = nil
        case .interval: out.healthCheck.interval = nil
        case .timeout: out.healthCheck.timeout = nil
        case .lazy: out.healthCheck.lazy = nil
        case .expectedStatus: out.healthCheck.expectedStatus = nil
        case .additionalPrefix: out.proxyOverride.additionalPrefix = nil
        case .additionalSuffix: out.proxyOverride.additionalSuffix = nil
        case .udp: out.proxyOverride.udp = nil
        case .skipCertVerify: out.proxyOverride.skipCertVerify = nil
        case .ipVersion: out.proxyOverride.ipVersion = nil
        }
        return out
    }
}

private struct CustomProxyProviderOptionsView: View {
    let profileID: UUID
    let provider: CustomProfileProviderRef

    @ObservedObject private var store = CustomProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var options: CustomProfileProviderOptions
    @State private var shown: Set<CustomProviderOption>
    @State private var showAddSheet = false
    @State private var showIpVersionPicker = false

    init(profileID: UUID, provider: CustomProfileProviderRef) {
        self.profileID = profileID
        self.provider = provider
        let options = provider.options ?? CustomProfileProviderOptions()
        _options = State(initialValue: options)
        _shown = State(initialValue: Set(CustomProviderOption.allCases.filter { $0.isSet(in: options) }))
    }

    private var remaining: [CustomProviderOption] {
        CustomProviderOption.allCases.filter { !shown.contains($0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("选项") {
                    ForEach(CustomProviderOption.allCases, id: \.self) { option in
                        if shown.contains(option) {
                            optionRow(option)
                        }
                    }
                    if !remaining.isEmpty {
                        Button {
                            showAddSheet = true
                        } label: {
                            Label("添加设置项", systemImage: "plus")
                                .foregroundStyle(ConcordTheme.accent)
                        }
                        .buttonStyle(UpstreamSwellButtonStyle(longestSide: 120))
                    }
                }
                Section {
                    Text("只列出上游的 10 个选项；提供方的 filter / exclude-filter 在成员页的筛选里编辑。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(provider.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
            .sheet(isPresented: $showAddSheet) {
                CustomProviderOptionAddSheet(remaining: remaining) { option in
                    options = option.reset(options)
                    shown.insert(option)
                }
            }
            .sheet(isPresented: $showIpVersionPicker) {
                CustomIpVersionPickerSheet(selected: options.proxyOverride.ipVersion ?? "dual") { value in
                    options.proxyOverride.ipVersion = value
                }
            }
        }
        .formSheetChrome()
    }

    private func save() {
        guard let profile = store.profile(id: profileID) else { return }
        var ref = provider
        ref.options = options.isEmpty ? nil : options
        store.updateProxyProvider(ref, in: profile)
        dismiss()
    }

    @ViewBuilder
    private func optionRow(_ option: CustomProviderOption) -> some View {
        let remove = Button(role: .destructive) {
            options = option.clear(options)
            shown.remove(option)
        } label: {
            Image(systemName: "minus.circle")
                .foregroundStyle(.red)
        }
        .buttonStyle(.plain)
        switch option {
        case .url:
            HStack {
                remove
                Text(option.label).foregroundStyle(Color(.label))
                Spacer()
                TextField("选填", text: Binding(
                    get: { options.healthCheck.url ?? "" },
                    set: { options.healthCheck.url = $0.isEmpty ? nil : $0 }
                ))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color(.label))
                .autocapitalization(.none)
                .disableAutocorrection(true)
            }
        case .interval:
            numberRow(option, remove: remove,
                      value: options.healthCheck.interval,
                      suffix: "秒",
                      set: { options.healthCheck.interval = $0 })
        case .timeout:
            numberRow(option, remove: remove,
                      value: options.healthCheck.timeout,
                      suffix: "毫秒",
                      set: { options.healthCheck.timeout = $0 })
        case .lazy:
            HStack {
                remove
                Toggle(option.label, isOn: Binding(
                    get: { options.healthCheck.lazy ?? true },
                    set: { options.healthCheck.lazy = $0 }
                ))
            }
        case .expectedStatus:
            HStack {
                remove
                Text(option.label).foregroundStyle(Color(.label))
                Spacer()
                TextField("选填", text: Binding(
                    get: { options.healthCheck.expectedStatus ?? "" },
                    set: { options.healthCheck.expectedStatus = $0.isEmpty ? nil : $0 }
                ))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color(.label))
                .autocapitalization(.none)
                .disableAutocorrection(true)
            }
        case .additionalPrefix:
            HStack {
                remove
                Text(option.label).foregroundStyle(Color(.label))
                Spacer()
                TextField("选填", text: Binding(
                    get: { options.proxyOverride.additionalPrefix ?? "" },
                    set: { options.proxyOverride.additionalPrefix = $0.isEmpty ? nil : $0 }
                ))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color(.label))
            }
        case .additionalSuffix:
            HStack {
                remove
                Text(option.label).foregroundStyle(Color(.label))
                Spacer()
                TextField("选填", text: Binding(
                    get: { options.proxyOverride.additionalSuffix ?? "" },
                    set: { options.proxyOverride.additionalSuffix = $0.isEmpty ? nil : $0 }
                ))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color(.label))
            }
        case .udp:
            HStack {
                remove
                Toggle(option.label, isOn: Binding(
                    get: { options.proxyOverride.udp ?? true },
                    set: { options.proxyOverride.udp = $0 }
                ))
            }
        case .skipCertVerify:
            HStack {
                remove
                Toggle(option.label, isOn: Binding(
                    get: { options.proxyOverride.skipCertVerify ?? true },
                    set: { options.proxyOverride.skipCertVerify = $0 }
                ))
            }
        case .ipVersion:
            Button { showIpVersionPicker = true } label: {
                HStack {
                    remove
                    Text(option.label).foregroundStyle(Color(.label))
                    Spacer()
                    Text(options.proxyOverride.ipVersion ?? "dual")
                        .foregroundStyle(Color(.label))
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Color(.tertiaryLabel))
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func numberRow(_ option: CustomProviderOption, remove: some View,
                           value: Int?, suffix: String,
                           set: @escaping (Int?) -> Void) -> some View {
        HStack {
            remove
            Text(option.label).foregroundStyle(Color(.label))
            Spacer()
            TextField("选填", text: Binding(
                get: { value.map(String.init) ?? "" },
                set: { set($0.isEmpty ? nil : Int($0)) }
            ))
            .multilineTextAlignment(.trailing)
            .keyboardType(.numberPad)
            .foregroundStyle(Color(.label))
            .frame(width: 90)
            Text(suffix)
                .font(.body)
                .foregroundStyle(Color(.secondaryLabel))
        }
    }
}

private struct CustomProviderOptionAddSheet: View {
    let remaining: [CustomProviderOption]
    var onSelect: (CustomProviderOption) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Dictionary(grouping: remaining, by: \.section).keys.sorted(), id: \.self) { section in
                    Section(section) {
                        ForEach(remaining.filter { $0.section == section }, id: \.self) { option in
                            Button {
                                onSelect(option)
                                dismiss()
                            } label: {
                                Text(option.label).foregroundStyle(Color(.label))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("添加设置项")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
        }
        .formSheetChrome()
    }
}

private struct CustomIpVersionPickerSheet: View {
    let selected: String
    var onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private let values = ["dual", "ipv4", "ipv6"]

    var body: some View {
        NavigationStack {
            List {
                ForEach(values, id: \.self) { value in
                    Button {
                        onSelect(value)
                        dismiss()
                    } label: {
                        HStack {
                            Text(value).foregroundStyle(Color(.label))
                            Spacer()
                            if value == selected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(ConcordTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("IP 版本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
        }
        .formSheetChrome()
    }
}
