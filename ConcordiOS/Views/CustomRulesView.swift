import SwiftUI

// MARK: - Rules page (v0.2.247, Package C)
//
// Upstream shape: FlClash rs.2 lib/views/profiles/custom/rules.dart
// (CustomRulesView, ListEditorPage): search, reorder, multi-select
// delete, per-item menu (复制 / 删除-with-confirm), add menu
// (添加规则 / 快捷操作 7 presets / 快速编辑). Form:
// _AddOrEditRuleView — type picker EXCLUDING SUB_RULE and FINAL
// and URL-REGEX and USER-AGENT (SUB_RULE only arrives via quick
// edit/paste; FINAL migrates to MATCH; SCRIPT is core-only and
// hidden from the picker, never dropped), 附加参数 shown ONLY when
// hasParams (GEOIP/IP-ASN/IP-CIDR/IP-CIDR6/IP-SUFFIX/RULE-SET),
// 分流策略 picker with 3 sections (基础策略 / 策略组 / 本地节点),
// form 删除 action section. Quick edit: YAML text editor, schema
// rules (CustomProfileRule.parse backs validation).
//
// Presets are reused as-is: Models/AddedRulesStore.swift
// (RulePreset, 7 presets, byte-identical to rule_preset.dart) +
// RulePresetSheetView in Views/AddedRulesView.swift (read, not
// edited).

struct CustomRulesView: View {
    let profileID: UUID

    @ObservedObject private var store = CustomProfileStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var sorting = false
    @State private var selecting = false
    @State private var selectedIDs = Set<String>()
    @State private var editingRule: CustomProfileRule?
    @State private var showAddRule = false
    @State private var showPresets = false
    @State private var showQuickEdit = false
    @State private var deleteTarget: CustomProfileRule?
    @State private var showDeleteSelectedConfirm = false

    private var profile: CustomProfile? { store.profile(id: profileID) }

    private var rules: [CustomProfileRule] { profile?.rules ?? [] }

    private var filteredRules: [CustomProfileRule] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return rules }
        let lower = trimmed.lowercased()
        return rules.filter { rule in
            rule.action.rawValue.lowercased().contains(lower)
                || rule.content.lowercased().contains(lower)
                || rule.target.lowercased().contains(lower)
                || (rule.ruleProvider ?? "").lowercased().contains(lower)
                || rule.yamlLine.lowercased().contains(lower)
        }
    }

    private func issues(for rule: CustomProfileRule) -> [CustomProfileIssue] {
        guard let profile else { return [] }
        return store.validate(profile).filter { $0.subjectId == rule.id }
    }

    var body: some View {
        Group {
            if profile == nil {
                ContentUnavailableView("配置不存在", systemImage: "doc",
                                       description: Text("该自定义配置已被删除。"))
            } else if rules.isEmpty {
                ContentUnavailableView("暂无规则", systemImage: "list.bullet",
                                       description: Text("点右上角 ＋ 添加一条规则，或用快捷操作批量添加。"))
            } else {
                List {
                    ForEach(filteredRules) { rule in
                        ruleRow(rule)
                    }
                    .onMove { from, to in
                        guard let profile else { return }
                        store.moveRule(profile, fromOffsets: from, toOffset: to)
                    }
                }
                .environment(\.editMode, .constant(sorting ? .active : .inactive))
                .searchable(text: $query, prompt: "搜索规则")
            }
        }
        .navigationTitle("规则")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                UpstreamBackButton()
            }
            ToolbarItem(placement: .topBarTrailing) {
                if selecting {
                    Button("取消") {
                        selecting = false
                        selectedIDs.removeAll()
                    }
                    .buttonStyle(UpstreamTintButtonStyle())
                } else {
                    Button(sorting ? "完成" : "排序") { sorting.toggle() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if !selecting {
                    Button("选择") { selecting = true }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("添加规则") { showAddRule = true }
                    Button("快捷操作") { showPresets = true }
                    Button("快速编辑") { showQuickEdit = true }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color(.label))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(UpstreamSwellTintButtonStyle())
            }
        }
        .toolbar {
            if selecting, !selectedIDs.isEmpty {
                ToolbarItem(placement: .bottomBar) {
                    HStack {
                        Button("复制 (\(selectedIDs.count))") { duplicateSelected() }
                            .buttonStyle(UpstreamTintButtonStyle())
                        Spacer()
                        Button("删除 (\(selectedIDs.count))", role: .destructive) {
                            showDeleteSelectedConfirm = true
                        }
                        .buttonStyle(UpstreamTintButtonStyle())
                    }
                }
            }
        }
        .sheet(isPresented: $showAddRule) {
            CustomRuleFormView(profileID: profileID, rule: nil)
        }
        .sheet(item: $editingRule) { rule in
            CustomRuleFormView(profileID: profileID, rule: rule)
        }
        .sheet(isPresented: $showPresets) {
            RulePresetSheetView { preset in
                guard let profile else { return }
                var copy = profile
                for line in preset.rawRules {
                    copy.rules.append(CustomProfileRule.parse(line))
                }
                store.updateProfile(copy)
            }
            .formSheetChrome()
        }
        .sheet(isPresented: $showQuickEdit) {
            CustomRulesQuickEditSheet(profileID: profileID)
        }
        .alert("删除规则", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )) {
            Button("删除", role: .destructive) {
                if let target = deleteTarget, let profile {
                    store.deleteRule(target, in: profile)
                }
                deleteTarget = nil
            }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("确定删除这条规则吗？")
        }
        .alert("删除所选规则", isPresented: $showDeleteSelectedConfirm) {
            Button("删除", role: .destructive) { deleteSelected() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("确定删除所选的 \(selectedIDs.count) 条规则吗？")
        }
    }

    @ViewBuilder
    private func ruleRow(_ rule: CustomProfileRule) -> some View {
        let ruleIssues = issues(for: rule)
        HStack(spacing: 12) {
            if selecting {
                Button {
                    if selectedIDs.contains(rule.id) {
                        selectedIDs.remove(rule.id)
                    } else {
                        selectedIDs.insert(rule.id)
                    }
                } label: {
                    Image(systemName: selectedIDs.contains(rule.id)
                          ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selectedIDs.contains(rule.id)
                                         ? ConcordTheme.accent : Color(.tertiaryLabel))
                }
                .buttonStyle(.plain)
            }
            Button {
                editingRule = rule
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.yamlLine)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(ruleIssues.isEmpty ? Color(.label) : .red)
                        .lineLimit(2)
                    if !ruleIssues.isEmpty {
                        Text(ruleIssues.map(\.message).joined(separator: "；"))
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .contextMenu {
            Button("复制") { duplicate(rule) }
            Button("删除", role: .destructive) { deleteTarget = rule }
        }
    }

    private func duplicate(_ rule: CustomProfileRule) {
        guard let profile else { return }
        _ = store.duplicateRule(rule, in: profile)
    }

    private func duplicateSelected() {
        guard let profile else { return }
        for id in selectedIDs {
            if let rule = profile.rules.first(where: { $0.id == id }) {
                _ = store.duplicateRule(rule, in: profile)
            }
        }
        selectedIDs.removeAll()
        selecting = false
    }

    private func deleteSelected() {
        guard let profile else { return }
        for id in selectedIDs {
            if let rule = profile.rules.first(where: { $0.id == id }) {
                store.deleteRule(rule, in: profile)
            }
        }
        selectedIDs.removeAll()
        selecting = false
    }
}

// MARK: - Add / edit rule form (rules.dart _AddOrEditRuleView)

struct CustomRuleFormView: View {
    let profileID: UUID
    /// Nil = add; non-nil = edit (id preserved).
    let rule: CustomProfileRule?

    @ObservedObject private var store = CustomProfileStore.shared
    @StateObject private var proxyStore = CustomProxyStore()
    @Environment(\.dismiss) private var dismiss

    @State private var draft: CustomProfileRule
    @State private var showTypePicker = false
    @State private var showTargetPicker = false
    @State private var showProviderPicker = false
    @State private var showDeleteConfirm = false
    @State private var saveError: String?

    private var isNew: Bool { rule == nil }

    init(profileID: UUID, rule: CustomProfileRule?) {
        self.profileID = profileID
        self.rule = rule
        _draft = State(initialValue: rule ?? CustomProfileRule())
    }

    private var profile: CustomProfile? { store.profile(id: profileID) }

    /// Type picker: every upstream RuleAction EXCEPT SUB_RULE
    /// (rules.dart:224-225; SUB_RULE only arrives via quick edit /
    /// paste) and SCRIPT (core-only, hidden per Package C brief —
    /// existing SCRIPT data is never dropped, just not offered).
    /// FINAL / URL-REGEX / USER-AGENT do not exist in the model.
    /// 分流策略 picker, 3 sections (rules.dart:392-441):
    /// 基础策略 / 策略组 / 本地节点.
    private var basicTargets: [String] {
        let groupNames = Set(profile?.groups.map(\.name) ?? [])
        return CustomProfileGroup.reservedTargets14.filter { !groupNames.contains($0) }
    }

    private var groupTargets: [String] { profile?.groups.map(\.name) ?? [] }

    private var localTargets: [String] {
        proxyStore.proxies.map(\.name).sorted()
    }

    private var targetInvalid: Bool {
        guard let profile else { return false }
        let valid = Set(profile.groups.map(\.name))
            .union(CustomProfileGroup.reservedTargets14)
            .union(proxyStore.proxies.map(\.name))
        return !draft.target.isEmpty && !valid.contains(draft.target)
    }

    private var providerInvalid: Bool {
        guard draft.action == .ruleSet else { return false }
        guard let name = draft.ruleProvider, !name.isEmpty else { return true }
        return !(profile?.ruleProviders.contains(where: { $0.name == name }) ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    typeRow
                    if draft.action != .match {
                        if draft.action == .ruleSet {
                            providerRow
                        } else {
                            contentRow
                        }
                    }
                    targetRow
                }
                if draft.action.hasParams {
                    Section("附加参数") {
                        Toggle("不解析域名", isOn: Binding(
                            get: { draft.noResolve || draft.src },
                            set: { if !draft.src { draft.noResolve = $0 } }
                        ))
                        .disabled(draft.src)
                        Toggle("匹配源 IP", isOn: $draft.src)
                    }
                }
                if !isNew {
                    Section("操作") {
                        Button("删除", role: .destructive) {
                            showDeleteConfirm = true
                        }
                    }
                }
                if let saveError {
                    Section {
                        Text(saveError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(isNew ? "添加规则" : "编辑规则")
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
            .alert("删除规则", isPresented: $showDeleteConfirm) {
                Button("删除", role: .destructive) {
                    if let rule, let profile {
                        store.deleteRule(rule, in: profile)
                    }
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("确定删除这条规则吗？")
            }
            .sheet(isPresented: $showTypePicker) {
                CustomRuleTypePickerSheet(selected: draft.action) { action in
                    draft.action = action
                    // Switching away from RULE-SET clears the provider;
                    // switching to MATCH needs no content.
                    if action != .ruleSet { draft.ruleProvider = nil }
                }
            }
            .sheet(isPresented: $showTargetPicker) {
                CustomRuleTargetPickerSheet(
                    basicTargets: basicTargets,
                    groupTargets: groupTargets,
                    localTargets: localTargets,
                    selected: draft.target
                ) { target in
                    draft.target = target
                }
            }
            .sheet(isPresented: $showProviderPicker) {
                CustomRuleProviderPickerSheet(
                    providers: profile?.ruleProviders.map(\.name) ?? [],
                    selected: draft.ruleProvider
                ) { name in
                    draft.ruleProvider = name
                }
            }
        }
        .formSheetChrome()
    }

    private var typeRow: some View {
        Button { showTypePicker = true } label: {
            HStack {
                Text("类型").foregroundStyle(Color(.label))
                Spacer()
                Text(draft.action.rawValue)
                    .foregroundStyle(Color(.label))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(Color(.tertiaryLabel))
            }
        }
        .buttonStyle(.plain)
    }

    private var contentRow: some View {
        HStack {
            Text("内容").foregroundStyle(Color(.label))
            Spacer()
            TextField("输入规则内容", text: $draft.content)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color(.label))
                .autocapitalization(.none)
                .disableAutocorrection(true)
        }
    }

    private var providerRow: some View {
        Button { showProviderPicker = true } label: {
            HStack {
                Text("规则集").foregroundStyle(Color(.label))
                Spacer()
                if providerInvalid {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.red)
                }
                Text(draft.ruleProvider ?? "选择规则集")
                    .foregroundStyle(providerInvalid ? .red : Color(.label))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(Color(.tertiaryLabel))
            }
        }
        .buttonStyle(.plain)
    }

    private var targetRow: some View {
        Button { showTargetPicker = true } label: {
            HStack {
                Text("分流策略").foregroundStyle(Color(.label))
                Spacer()
                if targetInvalid {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.red)
                }
                Text(draft.target.isEmpty ? "选择分流策略" : draft.target)
                    .foregroundStyle(targetInvalid ? .red : Color(.label))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(Color(.tertiaryLabel))
            }
        }
        .buttonStyle(.plain)
    }

    private func save() {
        // rules.dart _ruleSaveError.
        if draft.action.needsContent, (draft.realContent ?? "").isEmpty {
            saveError = draft.action == .ruleSet ? "规则集不能为空" : "内容不能为空"
            return
        }
        if draft.action != .match, draft.target.isEmpty {
            saveError = "分流策略不能为空"
            return
        }
        guard let profile else { return }
        if isNew {
            guard let created = store.addRule(to: profile) else { return }
            var saved = draft
            saved.id = created.id
            store.updateRule(saved, in: profile)
        } else {
            store.updateRule(draft, in: profile)
        }
        dismiss()
    }
}

// MARK: - Rule pickers

private struct CustomRuleTypePickerSheet: View {
    let selected: CustomProfileRuleAction
    var onSelect: (CustomProfileRuleAction) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(CustomProfileRuleAction.allCases.filter { $0 != .subRule && $0 != .script },
                        id: \.self) { action in
                    Button {
                        onSelect(action)
                        dismiss()
                    } label: {
                        HStack {
                            Text(action.rawValue).foregroundStyle(Color(.label))
                            Spacer()
                            if action == selected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(ConcordTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("类型")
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

private struct CustomRuleTargetPickerSheet: View {
    let basicTargets: [String]
    let groupTargets: [String]
    let localTargets: [String]
    let selected: String
    var onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !basicTargets.isEmpty {
                    Section("基础策略") {
                        ForEach(basicTargets, id: \.self) { target in
                            targetRow(target)
                        }
                    }
                }
                if !groupTargets.isEmpty {
                    Section("策略组") {
                        ForEach(groupTargets, id: \.self) { target in
                            targetRow(target)
                        }
                    }
                }
                if !localTargets.isEmpty {
                    Section("本地节点") {
                        ForEach(localTargets, id: \.self) { target in
                            targetRow(target)
                        }
                    }
                }
            }
            .navigationTitle("分流策略")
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

    private func targetRow(_ target: String) -> some View {
        Button {
            onSelect(target)
            dismiss()
        } label: {
            HStack {
                Text(target).foregroundStyle(Color(.label))
                Spacer()
                if target == selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(ConcordTheme.accent)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

private struct CustomRuleProviderPickerSheet: View {
    let providers: [String]
    let selected: String?
    var onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if providers.isEmpty {
                    ContentUnavailableView("暂无规则集", systemImage: "square.stack",
                                           description: Text("该配置还没有定义规则提供方。"))
                }
                ForEach(providers, id: \.self) { name in
                    Button {
                        onSelect(name)
                        dismiss()
                    } label: {
                        HStack {
                            Text(name).foregroundStyle(Color(.label))
                            Spacer()
                            if name == selected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(ConcordTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("规则集")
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

// MARK: - Rules quick edit (rules.dart showQuickEdit, schema rules)

/// YAML text editor for the whole rule list. SUB-RULE lines are
/// skipped (upstream quick edit `continue`s past them); every
/// other line is validated with the same rules as the form, and
/// the first bad line is reported with its line number.
private struct CustomRulesQuickEditSheet: View {
    let profileID: UUID

    @ObservedObject private var store = CustomProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String = ""
    @State private var error: String?

    private var profile: CustomProfile? { store.profile(id: profileID) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $draft)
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
                Text("每行一条规则，例如 DOMAIN-SUFFIX,example.com,DIRECT。SUB-RULE 行会被跳过。")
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
            .onAppear {
                draft = (profile?.rules ?? []).map(\.yamlLine).joined(separator: "\n")
                if !draft.isEmpty { draft += "\n" }
            }
        }
        .formSheetChrome()
    }

    private func save() {
        guard let profile else { return }
        var rules: [CustomProfileRule] = []
        let lines = draft.components(separatedBy: .newlines)
        for (index, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let rule = CustomProfileRule.parse(line)
            if rule.action == .subRule { continue }
            if rule.action.needsContent, (rule.realContent ?? "").isEmpty {
                error = "第 \(index + 1) 行：内容不能为空"
                return
            }
            if rule.action != .match, (rule.realTarget ?? "").isEmpty {
                error = "第 \(index + 1) 行：分流策略不能为空"
                return
            }
            rules.append(rule)
        }
        var copy = profile
        copy.rules = rules
        store.updateProfile(copy)
        dismiss()
    }
}
