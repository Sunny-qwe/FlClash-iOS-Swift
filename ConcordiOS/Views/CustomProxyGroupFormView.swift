import SwiftUI

// MARK: - Add / edit proxy group form (v0.2.247, Package C)
//
// Upstream shape: FlClash rs.2 lib/views/profiles/custom/groups.dart
// (EditProxyGroupView) + members.dart (ProxyGroupMembersSliver,
// categorized picker page) + icon.dart (IconPickerView).
//
// 常规 section: name field with inline validation + issues banner,
// 代理类型 picker, icon picker. Members via a categorized picker
// page (基础策略 / 自动包含 / 代理集 / 筛选 / 排除筛选 + search +
// named-filter presets — NOT the old Swift flat toggles). 选项
// section as a dynamic add-entry list (13 options, each with a
// remove button, type/strategy-gated applicability). Quick edit
// (YAML, schema proxyGroup). Save with validation dialog listing
// ALL issues ("名称为空 · 未选择任何代理或代理集，内核会拒绝该策略组"
// etc. — save confirm uses rs.2 wording "是否保存更改？", NOT the
// video's "是否保存修改？"). Delete inside the form with in-use
// confirm.
//
// Deliberately NO UI for exclude-type or policy-priority (they
// exist in the model but have no upstream form UI — stored, not
// editable). emptyFallback / defaultSelected are PICKERS, not
// free text. hashKey is the upstream switch only: 按用户哈希
// (in-user) on/off (groups.dart _buildHashKeyItem).
//
// Icon picker note: upstream IconPickerView scores icon packs +
// URL. Swift has no icon-pack picker for groups; this form offers
// a URL field + preview + clear (the old editor's 从图标源匹配
// idea, without the icon-source system). Pack scoring is an open
// item (see APPLY-LOG-editor.md).

enum CustomGroupOption: String, CaseIterable {
    case emptyFallback, url, interval, timeout, maxFailedTimes, lazy,
         expectedStatus, tolerance, defaultSelected, strategy, hashKey,
         hidden, disableUDP

    var label: String {
        switch self {
        case .emptyFallback: return "空组回退"
        case .url: return "测速地址"
        case .interval: return "测速间隔"
        case .timeout: return "超时"
        case .maxFailedTimes: return "最大失败次数"
        case .lazy: return "按需测速"
        case .expectedStatus: return "期望状态码"
        case .tolerance: return "容差"
        case .defaultSelected: return "默认选中"
        case .strategy: return "负载均衡策略"
        case .hashKey: return "按用户哈希"
        case .hidden: return "在列表中隐藏"
        case .disableUDP: return "禁用 UDP"
        }
    }

    var section: String {
        switch self {
        case .url, .interval, .timeout, .maxFailedTimes, .lazy,
             .expectedStatus, .tolerance: return "健康检查"
        case .emptyFallback, .defaultSelected, .strategy, .hashKey,
             .hidden, .disableUDP: return "其他"
        }
    }

    /// Upstream _GroupOption.appliesTo: tolerance only url-test /
    /// smart, defaultSelected only select, strategy / hashKey only
    /// load-balance (and no hashKey on round-robin).
    func appliesTo(_ group: CustomProfileGroup) -> Bool {
        switch self {
        case .tolerance:
            return group.type == .urlTest || group.type == .smart
        case .defaultSelected:
            return group.type == .select
        case .strategy, .hashKey:
            if group.type != .loadBalance { return false }
            if self == .hashKey { return group.strategy != .roundRobin }
            return true
        default:
            return true
        }
    }

    func isSet(in group: CustomProfileGroup) -> Bool {
        switch self {
        case .emptyFallback: return group.emptyFallback != nil
        case .url: return !group.url.isEmpty
        case .interval: return group.interval != 0
        case .timeout: return group.timeout != 0
        case .maxFailedTimes: return group.maxFailedTimes != nil
        case .lazy: return group.lazy != nil
        case .expectedStatus: return group.expectedStatus != nil
        case .tolerance: return group.tolerance != 0
        case .defaultSelected: return group.defaultSelected != nil
        case .strategy: return group.strategy != nil
        case .hashKey: return group.hashKey != nil
        case .hidden: return group.hidden
        case .disableUDP: return group.disableUDP
        }
    }

    /// Upstream reset(): the value an option starts from when added.
    func reset(_ group: CustomProfileGroup) -> CustomProfileGroup {
        var out = group
        switch self {
        case .emptyFallback: out.emptyFallback = "COMPATIBLE"
        case .url: out.url = CustomProfileStore.defaultTestURL
        case .interval: out.interval = 300
        case .timeout: out.timeout = 5000
        case .maxFailedTimes: out.maxFailedTimes = 5
        case .lazy: out.lazy = true
        case .expectedStatus: out.expectedStatus = ""
        case .tolerance: out.tolerance = 0
        case .defaultSelected: out.defaultSelected = ""
        case .strategy: out.strategy = .consistentHashing
        case .hashKey: out.hashKey = ""
        case .hidden: out.hidden = false
        case .disableUDP: out.disableUDP = false
        }
        return out
    }

    func clear(_ group: CustomProfileGroup) -> CustomProfileGroup {
        var out = group
        switch self {
        case .emptyFallback: out.emptyFallback = nil
        case .url: out.url = ""
        case .interval: out.interval = 0
        case .timeout: out.timeout = 0
        case .maxFailedTimes: out.maxFailedTimes = nil
        case .lazy: out.lazy = nil
        case .expectedStatus: out.expectedStatus = nil
        case .tolerance: out.tolerance = 0
        case .defaultSelected: out.defaultSelected = nil
        case .strategy: out.strategy = nil
        case .hashKey: out.hashKey = nil
        case .hidden: out.hidden = false
        case .disableUDP: out.disableUDP = false
        }
        return out
    }
}

struct CustomProxyGroupFormView: View {
    let profileID: UUID
    /// Nil = add; non-nil = edit (id preserved).
    let group: CustomProfileGroup?

    @ObservedObject private var store = CustomProfileStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var draft: CustomProfileGroup
    @State private var shownOptions: Set<CustomGroupOption>
    @State private var showTypePicker = false
    @State private var showIconField = false
    @State private var showAddOptionSheet = false
    @State private var showQuickEdit = false
    @State private var showDeleteConfirm = false
    @State private var showSaveConfirm = false
    @State private var blockedIssues: [String]?
    @State private var showEmptyFallbackPicker = false
    @State private var showDefaultSelectedPicker = false
    @State private var showStrategyPicker = false

    private var isNew: Bool { group == nil }

    init(profileID: UUID, group: CustomProfileGroup?) {
        self.profileID = profileID
        self.group = group
        let initial = group ?? CustomProfileGroup()
        _draft = State(initialValue: initial)
        _shownOptions = State(initialValue: Set(CustomGroupOption.allCases.filter { $0.isSet(in: initial) }))
    }

    private var profile: CustomProfile? { store.profile(id: profileID) }

    /// Live issues for this draft (upstream ProxyGroupIssueCheck,
    /// debounced in Flutter; here computed on demand from the
    /// store's validate() over a candidate profile).
    private var draftIssues: [CustomProfileIssue] {
        guard let profile else { return [] }
        var candidate = profile
        if let index = candidate.groups.firstIndex(where: { $0.id == draft.id }) {
            candidate.groups[index] = draft
        } else {
            candidate.groups.append(draft)
        }
        return store.validate(candidate).filter { issue in
            issue.subjectId == draft.id
                || (issue.scope == "group" && issue.message.contains(draft.name) && !draft.name.isEmpty)
        }
    }

    private var nameError: String? {
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty { return "名称为空" }
        if let profile, profile.groups.contains(where: { $0.id != draft.id && $0.name == draft.name }) {
            return "策略组名称「\(draft.name)」重复"
        }
        return nil
    }

    private var memberSummary: String {
        var parts: [String] = []
        if !draft.members.isEmpty { parts.append("\(draft.members.count) 个代理") }
        if !draft.useProviders.isEmpty { parts.append("\(draft.useProviders.count) 个代理集") }
        if draft.includeAllProxies { parts.append("全部本地节点") }
        if draft.includeAllProviders { parts.append("全部代理集") }
        if !draft.filter.isEmpty { parts.append("筛选") }
        if !draft.excludeFilter.isEmpty { parts.append("排除筛选") }
        return parts.isEmpty ? "未选择" : parts.joined(separator: "、")
    }

    private var remainingOptions: [CustomGroupOption] {
        CustomGroupOption.allCases.filter { !shownOptions.contains($0) && $0.appliesTo(draft) }
    }

    private var deleteUsers: [String] {
        guard let profile, let group else { return [] }
        return store.groupUsers(group, in: profile)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("常规") {
                    HStack {
                        Text("名称").foregroundStyle(Color(.label))
                        Spacer()
                        TextField("策略组名称", text: $draft.name)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(Color(.label))
                    }
                    if let nameError {
                        Text(nameError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    Button { showTypePicker = true } label: {
                        HStack {
                            Text("代理类型").foregroundStyle(Color(.label))
                            Spacer()
                            Text(draft.type.rawValue)
                                .foregroundStyle(Color(.label))
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(Color(.tertiaryLabel))
                        }
                    }
                    .buttonStyle(.plain)
                    iconRow
                }
                if !draftIssues.isEmpty {
                    Section {
                        ForEach(draftIssues, id: \.id) { issue in
                            Text(issue.message)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                }
                Section("成员") {
                    NavigationLink {
                        CustomGroupMembersView(profileID: profileID, group: $draft)
                    } label: {
                        HStack {
                            Text("成员").foregroundStyle(Color(.label))
                            Spacer()
                            Text(memberSummary)
                                .foregroundStyle(Color(.label))
                                .lineLimit(1)
                        }
                    }
                }
                Section("选项") {
                    ForEach(CustomGroupOption.allCases, id: \.self) { option in
                        if shownOptions.contains(option) {
                            optionRow(option)
                        }
                    }
                    if !remainingOptions.isEmpty {
                        Button {
                            showAddOptionSheet = true
                        } label: {
                            Label("添加设置项", systemImage: "plus")
                                .foregroundStyle(ConcordTheme.accent)
                        }
                        .buttonStyle(UpstreamSwellButtonStyle(longestSide: 120))
                    }
                }
                Section {
                    Button("快速编辑") { showQuickEdit = true }
                }
                if !isNew {
                    Section("操作") {
                        Button("删除", role: .destructive) {
                            showDeleteConfirm = true
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "添加策略组" : "编辑策略组")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { attemptSave() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
            .alert("无法保存", isPresented: Binding(
                get: { blockedIssues != nil },
                set: { if !$0 { blockedIssues = nil } }
            )) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text((blockedIssues ?? []).joined(separator: "\n"))
            }
            .alert("是否保存更改？", isPresented: $showSaveConfirm) {
                Button("保存") { commitSave() }
                Button("取消", role: .cancel) {}
            }
            .alert("删除策略组", isPresented: $showDeleteConfirm) {
                Button("删除", role: .destructive) {
                    if let group, let profile {
                        store.deleteGroup(group, in: profile)
                    }
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                if let group, !deleteUsers.isEmpty {
                    Text("策略组「\(group.name)」正被 \(deleteUsers.joined(separator: "、")) 使用，删除后这些引用会失效。")
                } else {
                    Text("确定删除该策略组吗？")
                }
            }
            .sheet(isPresented: $showTypePicker) {
                CustomGroupTypePickerSheet(selected: draft.type) { type in
                    draft.type = type
                    // Options that no longer apply leave the list
                    // (upstream _GroupOption.appliesTo gates them).
                    shownOptions = shownOptions.filter { $0.appliesTo(draft) }
                    if draft.type != .loadBalance {
                        draft.strategy = nil
                        draft.hashKey = nil
                    }
                }
            }
            .sheet(isPresented: $showAddOptionSheet) {
                CustomGroupOptionAddSheet(remaining: remainingOptions) { option in
                    draft = option.reset(draft)
                    shownOptions.insert(option)
                }
            }
            .sheet(isPresented: $showQuickEdit) {
                CustomGroupQuickEditSheet(draft: $draft)
            }
            .sheet(isPresented: $showEmptyFallbackPicker) {
                CustomGroupFallbackPickerSheet(
                    title: "空组回退",
                    options: emptyFallbackOptions,
                    selected: draft.emptyFallback ?? "COMPATIBLE"
                ) { value in
                    draft.emptyFallback = value
                }
            }
            .sheet(isPresented: $showDefaultSelectedPicker) {
                CustomGroupFallbackPickerSheet(
                    title: "默认选中",
                    options: defaultSelectedOptions,
                    selected: draft.defaultSelected ?? ""
                ) { value in
                    draft.defaultSelected = value.isEmpty ? nil : value
                }
            }
            .sheet(isPresented: $showStrategyPicker) {
                CustomGroupStrategyPickerSheet(selected: draft.strategy ?? .consistentHashing) { strategy in
                    draft.strategy = strategy
                    if strategy == .roundRobin { draft.hashKey = nil }
                    shownOptions = shownOptions.filter { $0.appliesTo(draft) }
                }
            }
        }
        .formSheetChrome()
    }

    private var iconRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("图标").foregroundStyle(Color(.label))
                Spacer()
                if !draft.icon.isEmpty {
                    AsyncImage(url: URL(string: draft.icon)) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        Image(systemName: "photo")
                            .foregroundStyle(Color(.secondaryLabel))
                    }
                    .frame(width: 28, height: 28)
                    Button("清除") { draft.icon = "" }
                        .buttonStyle(UpstreamTintButtonStyle())
                } else {
                    Button("设置图标链接") { showIconField = true }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
            if showIconField || !draft.icon.isEmpty {
                TextField("图标 URL", text: $draft.icon)
                    .foregroundStyle(Color(.label))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        }
    }

    /// emptyFallback picker (upstream _showEmptyFallbackOptions):
    /// COMPATIBLE + built-ins + other groups. Free text is NOT
    /// offered — upstream is a picker.
    private var emptyFallbackOptions: [String] {
        var options = ["COMPATIBLE"]
        options.append(contentsOf: CustomProfileGroup.reservedTargets14.filter { $0 != "COMPATIBLE" })
        options.append(contentsOf: (profile?.groups ?? []).map(\.name).filter { $0 != draft.name })
        return options
    }

    private var defaultSelectedOptions: [String] {
        var options = draft.members
        options.append(contentsOf: (profile?.groups ?? []).map(\.name).filter { $0 != draft.name })
        options.append(contentsOf: CustomProfileGroup.reservedTargets14)
        return Array(NSOrderedSet(array: options)) as? [String] ?? options
    }

    @ViewBuilder
    private func optionRow(_ option: CustomGroupOption) -> some View {
        let remove = Button(role: .destructive) {
            draft = option.clear(draft)
            shownOptions.remove(option)
        } label: {
            Image(systemName: "minus.circle")
                .foregroundStyle(.red)
        }
        .buttonStyle(.plain)
        switch option {
        case .emptyFallback:
            Button { showEmptyFallbackPicker = true } label: {
                HStack {
                    remove
                    Text(option.label).foregroundStyle(Color(.label))
                    Spacer()
                    Text(draft.emptyFallback ?? "COMPATIBLE")
                        .foregroundStyle(Color(.label))
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Color(.tertiaryLabel))
                }
            }
            .buttonStyle(.plain)
        case .url:
            textOptionRow(option, remove: remove, value: draft.url,
                          placeholder: "测速地址") { draft.url = $0 }
        case .interval:
            numberOptionRow(option, remove: remove, value: draft.interval,
                            suffix: "秒", set: { draft.interval = $0 })
        case .timeout:
            numberOptionRow(option, remove: remove, value: draft.timeout,
                            suffix: "毫秒", set: { draft.timeout = $0 })
        case .maxFailedTimes:
            HStack {
                remove
                Text(option.label).foregroundStyle(Color(.label))
                Spacer()
                TextField("选填", text: Binding(
                    get: { draft.maxFailedTimes.map(String.init) ?? "" },
                    set: { draft.maxFailedTimes = $0.isEmpty ? nil : Int($0) }
                ))
                .multilineTextAlignment(.trailing)
                .keyboardType(.numberPad)
                .foregroundStyle(Color(.label))
                .frame(width: 90)
            }
        case .lazy:
            HStack {
                remove
                Toggle(option.label, isOn: Binding(
                    get: { draft.lazy ?? true },
                    set: { draft.lazy = $0 }
                ))
            }
        case .expectedStatus:
            textOptionRow(option, remove: remove, value: draft.expectedStatus ?? "",
                          placeholder: "选填") { draft.expectedStatus = $0.isEmpty ? nil : $0 }
        case .tolerance:
            numberOptionRow(option, remove: remove, value: draft.tolerance,
                            suffix: "", set: { draft.tolerance = $0 })
        case .defaultSelected:
            Button { showDefaultSelectedPicker = true } label: {
                HStack {
                    remove
                    Text(option.label).foregroundStyle(Color(.label))
                    Spacer()
                    Text(draft.defaultSelected ?? "未设置")
                        .foregroundStyle(Color(.label))
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Color(.tertiaryLabel))
                }
            }
            .buttonStyle(.plain)
        case .strategy:
            Button { showStrategyPicker = true } label: {
                HStack {
                    remove
                    Text(option.label).foregroundStyle(Color(.label))
                    Spacer()
                    Text(draft.strategy?.rawValue ?? "未设置")
                        .foregroundStyle(Color(.label))
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Color(.tertiaryLabel))
                }
            }
            .buttonStyle(.plain)
        case .hashKey:
            // Upstream _buildHashKeyItem: a single switch for the
            // in-user hash key — no free-text hash key is offered.
            HStack {
                remove
                Toggle(option.label, isOn: Binding(
                    get: { draft.hashKey == "in-user" },
                    set: { draft.hashKey = $0 ? "in-user" : "" }
                ))
            }
        case .hidden:
            HStack {
                remove
                Toggle(option.label, isOn: $draft.hidden)
            }
        case .disableUDP:
            HStack {
                remove
                Toggle(option.label, isOn: $draft.disableUDP)
            }
        }
    }

    private func textOptionRow(_ option: CustomGroupOption, remove: some View,
                               value: String, placeholder: String,
                               set: @escaping (String) -> Void) -> some View {
        HStack {
            remove
            Text(option.label).foregroundStyle(Color(.label))
            Spacer()
            TextField(placeholder, text: Binding(get: { value }, set: set))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color(.label))
                .autocapitalization(.none)
                .disableAutocorrection(true)
        }
    }

    private func numberOptionRow(_ option: CustomGroupOption, remove: some View,
                                 value: Int, suffix: String,
                                 set: @escaping (Int) -> Void) -> some View {
        HStack {
            remove
            Text(option.label).foregroundStyle(Color(.label))
            Spacer()
            TextField("选填", text: Binding(
                get: { value == 0 ? "" : "\(value)" },
                set: { set(Int($0) ?? 0) }
            ))
            .multilineTextAlignment(.trailing)
            .keyboardType(.numberPad)
            .foregroundStyle(Color(.label))
            .frame(width: 90)
            if !suffix.isEmpty {
                Text(suffix)
                    .font(.body)
                    .foregroundStyle(Color(.secondaryLabel))
            }
        }
    }

    /// Upstream _handleSaveProxyGroup + showSaveBlocked: every
    /// blocking issue is listed; only a clean draft reaches the
    /// "是否保存更改？" confirm (rs.2 wording).
    private func attemptSave() {
        var messages: [String] = []
        if let nameError { messages.append(nameError) }
        messages.append(contentsOf: draftIssues.map(\.message))
        // De-duplicate (the name issue can appear twice: once from
        // the inline check, once from validate()).
        let unique = Array(NSOrderedSet(array: messages)) as? [String] ?? messages
        if !unique.isEmpty {
            blockedIssues = unique
            return
        }
        showSaveConfirm = true
    }

    private func commitSave() {
        guard let profile else { return }
        if isNew {
            guard let created = store.addGroup(to: profile) else { return }
            var saved = draft
            saved.id = created.id
            store.updateGroup(saved, in: profile)
        } else {
            store.updateGroup(draft, in: profile)
        }
        dismiss()
    }
}

// MARK: - Group pickers

private struct CustomGroupTypePickerSheet: View {
    let selected: CustomProfileGroupType
    var onSelect: (CustomProfileGroupType) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(CustomProfileGroup.types, id: \.self) { type in
                    Button {
                        onSelect(type)
                        dismiss()
                    } label: {
                        HStack {
                            Text(type.rawValue).foregroundStyle(Color(.label))
                            Spacer()
                            if type == selected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(ConcordTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("代理类型")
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

private struct CustomGroupOptionAddSheet: View {
    let remaining: [CustomGroupOption]
    var onSelect: (CustomGroupOption) -> Void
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

/// Picker sheet shared by emptyFallback and defaultSelected
/// (both are pickers upstream, not free text).
private struct CustomGroupFallbackPickerSheet: View {
    let title: String
    let options: [String]
    let selected: String
    var onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(options, id: \.self) { option in
                    Button {
                        onSelect(option)
                        dismiss()
                    } label: {
                        HStack {
                            Text(option.isEmpty ? "未设置" : option)
                                .foregroundStyle(Color(.label))
                            Spacer()
                            if option == selected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(ConcordTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle(title)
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

private struct CustomGroupStrategyPickerSheet: View {
    let selected: CustomProfileLoadBalanceStrategy
    var onSelect: (CustomProfileLoadBalanceStrategy) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(CustomProfileLoadBalanceStrategy.allCases, id: \.self) { strategy in
                    Button {
                        onSelect(strategy)
                        dismiss()
                    } label: {
                        HStack {
                            Text(strategy.rawValue).foregroundStyle(Color(.label))
                            Spacer()
                            if strategy == selected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(ConcordTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("负载均衡策略")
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

// MARK: - Members picker page (members.dart ProxyGroupMembersSliver)
//
// Categorized picker: 基础策略 / 自动包含 / 本地节点 / 策略组 /
// 代理集 / 筛选 / 排除筛选 + search + named-filter presets
// (NamedFilterStore). Filter parts are the `|`-joined pieces of
// the group's filter / exclude-filter strings (upstream
// filterParts / joinFilterParts).

struct CustomGroupMembersView: View {
    let profileID: UUID
    @Binding var group: CustomProfileGroup

    @ObservedObject private var store = CustomProfileStore.shared
    @StateObject private var proxyStore = CustomProxyStore()
    @ObservedObject private var namedFilterStore = NamedFilterStore.shared
    @State private var query = ""
    @State private var filterDraft = ""
    @State private var excludeFilterDraft = ""

    private var profile: CustomProfile? { store.profile(id: profileID) }

    private var otherGroups: [CustomProfileGroup] {
        (profile?.groups ?? []).filter { $0.id != group.id }
    }

    private var providerNames: [String] {
        (profile?.proxyProviders ?? []).map(\.name).sorted()
    }

    private var filterParts: [String] {
        group.filter.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private var excludeFilterParts: [String] {
        group.excludeFilter.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private func matches(_ text: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return true }
        return text.lowercased().contains(trimmed.lowercased())
    }

    var body: some View {
        List {
            Section("已选成员") {
                if group.members.isEmpty && group.useProviders.isEmpty
                    && !group.includeAllProxies && !group.includeAllProviders
                    && filterParts.isEmpty && excludeFilterParts.isEmpty {
                    Text("未选择任何代理或代理集")
                        .font(.footnote)
                        .foregroundStyle(Color(.secondaryLabel))
                }
                ForEach(group.members, id: \.self) { name in
                    memberRow(name: name, kind: kindOfMember(name)) {
                        group.members.removeAll { $0 == name }
                    }
                }
                ForEach(group.useProviders, id: \.self) { name in
                    memberRow(name: name, kind: "代理集") {
                        group.useProviders.removeAll { $0 == name }
                    }
                }
                if group.includeAllProxies {
                    memberRow(name: "全部本地节点", kind: "自动包含") {
                        group.includeAllProxies = false
                    }
                }
                if group.includeAllProviders {
                    memberRow(name: "全部代理集", kind: "自动包含") {
                        group.includeAllProviders = false
                    }
                }
                ForEach(filterParts, id: \.self) { part in
                    memberRow(name: part, kind: "筛选") {
                        removeFilterPart(part, exclude: false)
                    }
                }
                ForEach(excludeFilterParts, id: \.self) { part in
                    memberRow(name: part, kind: "排除筛选") {
                        removeFilterPart(part, exclude: true)
                    }
                }
            }
            Section("基础策略") {
                ForEach(CustomProfileGroup.reservedTargets14.filter {
                    !group.members.contains($0) && matches($0)
                }, id: \.self) { target in
                    addRow(name: target, subtitle: nil) {
                        group.members.append(target)
                    }
                }
            }
            Section("自动包含") {
                Toggle("全部本地节点", isOn: $group.includeAllProxies)
                Toggle("全部代理集", isOn: $group.includeAllProviders)
            }
            let localNodes = proxyStore.proxies.filter {
                !group.members.contains($0.name) && matches($0.name)
            }
            if !localNodes.isEmpty {
                Section("本地节点") {
                    ForEach(localNodes) { proxy in
                        addRow(name: proxy.name, subtitle: proxy.type) {
                            group.members.append(proxy.name)
                        }
                    }
                }
            }
            let groups = otherGroups.filter { matches($0.name) && !group.members.contains($0.name) }
            if !groups.isEmpty {
                Section("策略组") {
                    ForEach(groups) { other in
                        addRow(name: other.name, subtitle: other.type.rawValue) {
                            group.members.append(other.name)
                        }
                    }
                }
            }
            let providers = providerNames.filter {
                !group.useProviders.contains($0) && matches($0)
            }
            if !providers.isEmpty {
                Section("代理集") {
                    ForEach(providers, id: \.self) { name in
                        addRow(name: name, subtitle: "代理提供方") {
                            group.useProviders.append(name)
                        }
                    }
                }
            }
            Section("筛选") {
                filterPresetRows(exclude: false)
                HStack {
                    TextField("输入筛选表达式", text: $filterDraft)
                        .foregroundStyle(Color(.label))
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Button("添加") {
                        addFilterPart(filterDraft, exclude: false)
                        filterDraft = ""
                    }
                    .buttonStyle(UpstreamTintButtonStyle())
                    .disabled(filterDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            Section("排除筛选") {
                filterPresetRows(exclude: true)
                HStack {
                    TextField("输入排除筛选表达式", text: $excludeFilterDraft)
                        .foregroundStyle(Color(.label))
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Button("添加") {
                        addFilterPart(excludeFilterDraft, exclude: true)
                        excludeFilterDraft = ""
                    }
                    .buttonStyle(UpstreamTintButtonStyle())
                    .disabled(excludeFilterDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .navigationTitle("成员")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .searchable(text: $query, prompt: "搜索")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                UpstreamBackButton()
            }
        }
    }

    private func kindOfMember(_ name: String) -> String {
        if CustomProfileGroup.reservedTargets14.contains(name) { return "基础策略" }
        if (profile?.groups ?? []).contains(where: { $0.name == name }) { return "策略组" }
        return "本地节点"
    }

    private func memberRow(name: String, kind: String, remove: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.body)
                    .foregroundStyle(Color(.label))
                    .lineLimit(1)
                Text(kind)
                    .font(.caption)
                    .foregroundStyle(Color(.secondaryLabel))
            }
            Spacer()
            Button(role: .destructive) { remove() } label: {
                Image(systemName: "minus.circle")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
        }
    }

    private func addRow(name: String, subtitle: String?, add: @escaping () -> Void) -> some View {
        Button(action: add) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.body)
                        .foregroundStyle(Color(.label))
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(Color(.secondaryLabel))
                    }
                }
                Spacer()
                Image(systemName: "plus.circle")
                    .foregroundStyle(ConcordTheme.accent)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func filterPresetRows(exclude: Bool) -> some View {
        let parts = exclude ? excludeFilterParts : filterParts
        ForEach(namedFilterStore.filters.filter {
            !parts.contains($0.regex) && matches($0.label)
        }) { preset in
            Button {
                addFilterPart(preset.regex, exclude: exclude)
            } label: {
                HStack {
                    Text(preset.label).foregroundStyle(Color(.label))
                    Spacer()
                    Text(preset.regex)
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func addFilterPart(_ part: String, exclude: Bool) {
        let trimmed = part.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        if exclude {
            var parts = excludeFilterParts
            if !parts.contains(trimmed) { parts.append(trimmed) }
            group.excludeFilter = parts.joined(separator: "|")
        } else {
            var parts = filterParts
            if !parts.contains(trimmed) { parts.append(trimmed) }
            group.filter = parts.joined(separator: "|")
        }
    }

    private func removeFilterPart(_ part: String, exclude: Bool) {
        if exclude {
            group.excludeFilter = excludeFilterParts.filter { $0 != part }.joined(separator: "|")
        } else {
            group.filter = filterParts.filter { $0 != part }.joined(separator: "|")
        }
    }
}

// MARK: - Group quick edit (groups.dart:1147-1174, schema proxyGroup)

/// YAML text editor for one group. Unknown keys or mistyped
/// values are rejected with an error and the draft is kept.
private struct CustomGroupQuickEditSheet: View {
    @Binding var draft: CustomProfileGroup
    @Environment(\.dismiss) private var dismiss
    @State private var text: String = ""
    @State private var error: String?

    private var initialText: String {
        CustomProfileYamlValue.map(draft.definitionPairs()).lines(indent: 0)
            .joined(separator: "\n") + "\n"
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $text)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(Color(.label))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(8)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                if let error {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Text("只接受策略组的已知字段；未知项或类型不对会报错并保留原内容。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .navigationTitle("快速编辑")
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
            .onAppear { text = initialText }
        }
        .formSheetChrome()
    }

    private func save() {
        do {
            let doc = try YamlParser.parse(text)
            guard case .object(let dict) = doc else {
                throw YamlParserError(line: nil, message: "顶层必须是映射（key: value 形式）")
            }
            var out = draft
            for (key, value) in dict {
                switch key {
                case "name":
                    guard let v = value.stringValue, !v.isEmpty else {
                        error = "名称不能为空"; return
                    }
                    out.name = v
                case "type":
                    guard let v = value.stringValue,
                          let t = CustomProfileGroupType(rawValue: v) else {
                        error = "未知的代理类型「\(value.stringValue ?? "")」"; return
                    }
                    out.type = t
                case "proxies": out.members = value.stringList ?? []
                case "use": out.useProviders = value.stringList ?? []
                case "url": out.url = value.stringValue ?? ""
                case "interval": out.interval = value.intValue ?? 0
                case "timeout": out.timeout = value.intValue ?? 0
                case "tolerance": out.tolerance = value.intValue ?? 0
                case "lazy": out.lazy = value.boolValue
                case "hidden": out.hidden = value.boolValue ?? false
                case "disable-udp": out.disableUDP = value.boolValue ?? false
                case "filter": out.filter = value.stringValue ?? ""
                case "exclude-filter": out.excludeFilter = value.stringValue ?? ""
                case "exclude-type": out.excludeType = value.stringValue ?? ""
                case "include-all-proxies": out.includeAllProxies = value.boolValue ?? false
                case "include-all-providers": out.includeAllProviders = value.boolValue ?? false
                case "strategy":
                    guard let v = value.stringValue,
                          let s = CustomProfileLoadBalanceStrategy(rawValue: v) else {
                        error = "未知的负载均衡策略「\(value.stringValue ?? "")」"; return
                    }
                    out.strategy = s
                case "icon": out.icon = value.stringValue ?? ""
                case "max-failed-times": out.maxFailedTimes = value.intValue
                case "expected-status": out.expectedStatus = value.stringValue
                case "empty-fallback": out.emptyFallback = value.stringValue
                case "default-selected": out.defaultSelected = value.stringValue
                case "hash-key": out.hashKey = value.stringValue
                case "policy-priority": out.policyPriority = value.stringValue
                case "use-position":
                    if case .object(let positions) = value {
                        var map: [String: Int] = [:]
                        for (k, v) in positions { if let i = v.intValue { map[k] = i } }
                        out.usePosition = map.isEmpty ? nil : map
                    }
                default:
                    error = "未知字段「\(key)」"
                    return
                }
            }
            draft = out
            dismiss()
        } catch let caught {
            error = caught.localizedDescription
        }
    }
}
