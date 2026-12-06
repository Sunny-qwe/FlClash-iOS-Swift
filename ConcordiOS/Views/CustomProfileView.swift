import SwiftUI
import Combine

// MARK: - Custom profile editor (v0.2.247, Package C)
//
// Upstream shape: FlClash rs.2 lib/views/profiles/custom/custom.dart
// (CustomProfileView). Title menu (重命名 / 运行时配置), app-bar 导入
// button (URL / 文件, replace-confirm + dropped-sub-rules notice),
// body = _Overview (exactly upstream's 4 rows) + 策略组 section
// below. PopGuard: isNew discard-if-untouched + rename-before-
// leaving. Autosave on dispose (the store persists on every
// mutation; disappear stamps updatedAt via updateProfile — and
// S-P2 re-applies the profile when it is the ACTIVE one and the
// session changed it, via ProfileStore.activateCustomProfile, the
// same call the profile card runs). The only other ProfileStore
// touch is the isNew-discard delete, which routes
// through ProfileStore.deleteCustomProfile (v0.2.247, Package
// F1) so an active profile falls back instead of vanishing.
//
// This view is pushed inside ProfilesView's NavigationStack
// (Package D wires it in); it does NOT create its own
// NavigationStack. Sub-pages are NavigationLinks in the same stack;
// form sheets carry their own NavigationStack.
//
// Conventions (245/246): UpstreamBackButton (bare arrow) for
// navigation; picker values default dark text (ConcordTheme.onSurface,
// never accent blue); no white-circle buttons.

/// The editor's entry point. Package D pushes this from
/// ProfilesView for a CustomProfile in CustomProfileStore.
/// - `profileID`: the CustomProfile's id (CustomProfileStore).
/// - `isNew`: true when the profile was just created from the `+`
///   自定义 menu item — upstream drops it again if left untouched,
///   and asks for a rename before leaving when it was edited but
///   never renamed.
struct CustomProfileView: View {
    let profileID: UUID
    var isNew: Bool = false

    @ObservedObject private var store = CustomProfileStore.shared
    @EnvironmentObject private var profileStore: ProfileStore
    @Environment(\.dismiss) private var dismiss

    @State private var showRename = false
    @State private var presentedMenu: CustomProfileMenu?
    @State private var renameDraft = ""
    @State private var showRuntimeConfig = false
    @State private var showImportURL = false
    @State private var importURLText = ""
    @State private var dismissAfterRename = false
    @State private var pendingImport: CustomProfileYAMLImportResult?
    @State private var showReplaceConfirm = false
    @State private var showImportNotice = false
    @State private var importNoticeText = ""
    @State private var importError: String?
    @State private var isImporting = false
    @State private var showGroupsSort = false
    @State private var selectingGroups = false
    @State private var selectedGroupIDs = Set<String>()
    @State private var editingGroup: CustomProfileGroup?
    @State private var showAddGroup = false
    @State private var groupDeleteTarget: CustomProfileGroup?
    @State private var groupDeleteUsers: [String] = []
    @State private var showDeleteSelectedConfirm = false
    @State private var initialName = ""
    @State private var didCaptureInitial = false
    /// JSON snapshot of the profile when the editor first
    /// appeared (S-P2): compared on disappear so the active
    /// profile is only re-applied when the session actually
    /// changed it. Captured once — sub-page edits must still
    /// count at the final pop, so re-appears do not re-snapshot.
    @State private var initialProfileSnapshot: Data?

    private var profile: CustomProfile? { store.profile(id: profileID) }

    /// Upstream _isUntouched: same name as created, no groups, no
    /// rules, no dialers, no overrides.
    private var isUntouched: Bool {
        guard let profile else { return true }
        return profile.name == initialName
            && profile.groups.isEmpty && profile.rules.isEmpty
            && profile.dialers.isEmpty && profile.proxyProviders.isEmpty
            && profile.ruleProviders.isEmpty && profile.exitTargets.isEmpty
            && !profile.overrides.hasAnyOverride
    }

    private var issues: [CustomProfileIssue] {
        guard let profile else { return [] }
        return store.validate(profile)
    }

    private var ruleIssues: Int {
        issues.filter { $0.scope == "rule" || $0.scope == "subRule" }.count
    }

    private var moreInEffect: Int {
        guard let profile else { return 0 }
        var count = 0
        if !profile.dialers.isEmpty { count += 1 }
        if profile.overrides.ntpEnabled { count += 1 }
        if profile.overrides.snifferEnabled { count += 1 }
        // TUN is desktop-only upstream (custom.dart:82) — no iOS row,
        // so tun keys never count here.
        return count
    }

    var body: some View {
        Group {
            if let profile {
                editorBody(profile: profile)
            } else {
                ContentUnavailableView("配置不存在", systemImage: "doc",
                                       description: Text("该自定义配置已被删除。"))
            }
        }
        .onAppear {
            if !didCaptureInitial {
                didCaptureInitial = true
                initialName = profile?.name ?? ""
                renameDraft = profile?.name ?? ""
                initialProfileSnapshot = profile.flatMap { try? JSONEncoder().encode($0) }
            }
        }
        .onDisappear {
            // Autosave on dispose (upstream touchProfile +
            // autoApplyProfile): the store already persisted every
            // mutation; stamp updatedAt so the list order / time
            // reflects the edit.
            if let profile, !isUntouched || profile.name != initialName {
                store.updateProfile(profile)
            }
            // S-P2: when the edited profile is the ACTIVE one and
            // the session changed it, re-apply it — the same
            // activateCustomProfile the profile card runs — so the
            // tunnel stops running the pre-edit config. Silent,
            // like EditProfileView.saveConfirmed → applyIfActive
            // for url/file profiles: with the tunnel stopped this
            // only rewrites the shared config.yaml for the next
            // start; with it running it live-applies. A failed
            // re-apply surfaces through ProfileStore.lastError
            // exactly as a failed card tap does. Skipped for the
            // isNew-untouched discard below (the profile is about
            // to be deleted, not re-applied).
            if let profile, !(isNew && isUntouched),
               profileStore.activeCustomProfileID == profile.id,
               let fresh = store.profile(id: profile.id),
               (try? JSONEncoder().encode(fresh)) != initialProfileSnapshot {
                Task { await profileStore.activateCustomProfile(fresh) }
            }
            // Never discard onDisappear: pushing Rules/DNS/More also calls it.
            // Only the explicit root back action may discard an untouched new
            // draft. Deleting here used to invalidate the just-pushed editor.
        }
        .alert("重命名", isPresented: $showRename) {
            TextField("名称", text: $renameDraft)
            Button("保存") {
                guard let profile else { return }
                let name = renameDraft.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty {
                    store.renameProfile(profile, to: name)
                    if dismissAfterRename { dismiss() }
                }
                dismissAfterRename = false
            }
            Button("取消", role: .cancel) {}
        }
        .alert("导入链接", isPresented: $showImportURL) {
            TextField("https://…", text: $importURLText)
                .autocapitalization(.none)
                .keyboardType(.URL)
            Button("导入") { Task { await importFromURL(importURLText) } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("输入一个 Clash 配置链接，导入为当前自定义配置的内容。")
        }
        .alert("替换已有内容？", isPresented: $showReplaceConfirm) {
            Button("替换", role: .destructive) { applyPendingImport() }
            Button("取消", role: .cancel) { pendingImport = nil }
        } message: {
            Text("导入会替换当前自定义配置的策略组、规则、提供方、拨号代理和覆盖设置。")
        }
        .alert("导入", isPresented: $showImportNotice) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(importNoticeText)
        }
        .alert("导入失败", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        .alert("删除策略组", isPresented: Binding(
            get: { groupDeleteTarget != nil },
            set: { if !$0 { groupDeleteTarget = nil } }
        )) {
            Button("删除", role: .destructive) {
                if let target = groupDeleteTarget, let profile {
                    store.deleteGroup(target, in: profile)
                }
                groupDeleteTarget = nil
            }
            Button("取消", role: .cancel) { groupDeleteTarget = nil }
        } message: {
            if let target = groupDeleteTarget {
                if groupDeleteUsers.isEmpty {
                    Text("确定删除策略组「\(target.name)」吗？")
                } else {
                    Text("策略组「\(target.name)」正被 \(groupDeleteUsers.joined(separator: "、")) 使用，删除后这些引用会失效。")
                }
            } else {
                Text("")
            }
        }
        .alert("删除所选策略组", isPresented: $showDeleteSelectedConfirm) {
            Button("删除", role: .destructive) { deleteSelectedGroups() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("确定删除所选的 \(selectedGroupIDs.count) 个策略组吗？")
        }
        .sheet(isPresented: $showRuntimeConfig) {
            if let profile {
                CustomProfileRuntimeConfigSheet(profile: profile)
            }
        }
        .sheet(item: $editingGroup) { group in
            if let profile {
                CustomProxyGroupFormView(profileID: profile.id, group: group)
            }
        }
        .sheet(isPresented: $showAddGroup) {
            CustomProxyGroupFormView(profileID: profileID, group: nil)
        }
    }

    @ViewBuilder
    private func editorBody(profile: CustomProfile) -> some View {
        List {
            // _Overview (custom.dart:330-420): exactly 4 rows.
            Section {
                NavigationLink {
                    CustomRulesView(profileID: profile.id)
                } label: {
                    overviewRow(icon: "list.bullet", title: "规则",
                                state: ruleIssues > 0
                                    ? "\(ruleIssues) / \(profile.ruleCount)"
                                    : "\(profile.ruleCount)",
                                stateRed: ruleIssues > 0)
                }
                NavigationLink {
                    CustomProvidersView(profileID: profile.id)
                } label: {
                    overviewRow(icon: "square.stack", title: "外部资源",
                                state: "\(profile.externalResourceCount)",
                                stateRed: !profile.missingProviders.isEmpty,
                                stateSuffix: profile.missingProviders.isEmpty
                                    ? nil : "缺 \(profile.missingProviders.count)")
                }
                NavigationLink {
                    CustomProfileDnsView(profileID: profile.id)
                } label: {
                    overviewRow(icon: "network", title: "DNS",
                                state: profile.overrides.dnsEnabled ? "已启用" : "已停用",
                                stateRed: false)
                }
                NavigationLink {
                    CustomProfileMoreView(profileID: profile.id)
                } label: {
                    overviewRow(icon: "slider.horizontal.3", title: "更多",
                                state: moreInEffect > 0 ? "\(moreInEffect) 项生效" : "默认",
                                stateRed: false)
                }
            }
            // 策略组 section (groups.dart CustomProxyGroupsSection).
            Section {
                if profile.groups.isEmpty {
                    VStack(spacing: 24) {
                        ProfileGroupsEmptyIllustration()
                        Text("策略组为空").font(.body).foregroundStyle(ConcordTheme.onSurface)
                    }
                    .frame(maxWidth: .infinity, minHeight: 300)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                ForEach(profile.groups) { group in
                    groupRow(group, profile: profile)
                }
                .onMove { from, to in
                    store.moveGroup(profile, fromOffsets: from, toOffset: to)
                }
                .onDelete { offsets in
                    for index in offsets where profile.groups.indices.contains(index) {
                        let target = profile.groups[index]
                        groupDeleteUsers = store.groupUsers(target, in: profile)
                        groupDeleteTarget = target
                    }
                }

            } header: {
                HStack {
                    Text("策略组")
                    Spacer()
                    Button { showAddGroup = true } label: {
                        Image(systemName: "plus.circle").font(.system(size: 20))
                            .foregroundStyle(ConcordTheme.onSurface)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    if selectingGroups {
                        Button("取消") {
                            selectingGroups = false
                            selectedGroupIDs.removeAll()
                        }
                        .buttonStyle(UpstreamTintButtonStyle())
                    } else if !profile.groups.isEmpty {
                        Button { presentedMenu = presentedMenu == .groups ? nil : .groups } label: {
                            Image(systemName: "ellipsis")
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ConcordTheme.onSurface)
                        .accessibilityLabel("更多")
                        .anchorPreference(key: CustomProfileMenuAnchorKey.self, value: .bounds) { [.groups: $0] }
                    }
                }
            }
            if selectingGroups, !selectedGroupIDs.isEmpty {
                Section {
                    Button("复制所选 (\(selectedGroupIDs.count))", role: .none) {
                        duplicateSelectedGroups(profile: profile)
                    }
                    Button("删除所选 (\(selectedGroupIDs.count))", role: .destructive) {
                        showDeleteSelectedConfirm = true
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(16)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        .environment(\.editMode, .constant(showGroupsSort ? .active : .inactive))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 8) {
                Button(action: handleBack) {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 20, weight: .regular))
                        .frame(width: 44, height: 44)
                        .background(ConcordTheme.cardBackground, in: Circle())
                }
                .accessibilityLabel("返回")
                Button { presentedMenu = presentedMenu == .title ? nil : .title } label: {
                    HStack(spacing: 4) {
                        Text(profile.name.isEmpty ? "未命名" : profile.name)
                            .font(.system(size: 20, weight: .regular))
                            .lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 12))
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .anchorPreference(key: CustomProfileMenuAnchorKey.self, value: .bounds) { [.title: $0] }
                Spacer(minLength: 8)
                Button { presentedMenu = presentedMenu == .imports ? nil : .imports } label: {
                    Text("导入")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(ConcordTheme.accent, in: Capsule())
                }
                .disabled(isImporting)
                .anchorPreference(key: CustomProfileMenuAnchorKey.self, value: .bounds) { [.imports: $0] }
            }
            .buttonStyle(.plain)
            .foregroundStyle(ConcordTheme.onSurface)
            .frame(height: 56)
            .padding(.horizontal, 16)
            .background(ConcordTheme.pageBackground)
        }
        .overlayPreferenceValue(CustomProfileMenuAnchorKey.self) { anchors in
            GeometryReader { geometry in
                if let presentedMenu, let anchor = anchors[presentedMenu] {
                    let rect = geometry[anchor]
                    Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                        .onTapGesture { self.presentedMenu = nil }
                        .accessibilityLabel("关闭菜单")
                    ReferenceScreenshotMenu(items: menuItems(for: presentedMenu, profile: profile), width: 168)
                        .accessibilityAddTraits(.isModal)
                        .offset(x: max(16, min(presentedMenu == .title ? rect.minX : rect.maxX - 168,
                                               geometry.size.width - 184)),
                                y: max(0, rect.maxY))
                }
            }
        }
        .onDisappear { presentedMenu = nil }
    }

    private func menuItems(for menu: CustomProfileMenu, profile: CustomProfile) -> [ReferenceScreenshotMenuItem] {
        switch menu {
        case .title:
            return [
                ReferenceScreenshotMenuItem(title: "重命名", systemImage: "pencil") {
                    presentedMenu = nil
                    dismissAfterRename = false
                    renameDraft = profile.name
                    showRename = true
                },
                ReferenceScreenshotMenuItem(title: "运行时配置", systemImage: "eye") {
                    presentedMenu = nil
                    showRuntimeConfig = true
                }
            ]
        case .imports:
            return [
                ReferenceScreenshotMenuItem(title: "导入链接", systemImage: "icloud.and.arrow.down", isEnabled: !isImporting) {
                    presentedMenu = nil
                    importURLText = ""
                    showImportURL = true
                },
                ReferenceScreenshotMenuItem(title: "导入文件", systemImage: "doc.badge.arrow.up", isEnabled: !isImporting) {
                    presentedMenu = nil
                    FileImportPresenter.shared.present { url in
                        Task { await importFromFile(url) }
                    }
                }
            ]
        case .groups:
            return [
                ReferenceScreenshotMenuItem(title: showGroupsSort ? "完成排序" : "排序", systemImage: "line.3.horizontal.decrease") {
                    presentedMenu = nil
                    showGroupsSort.toggle()
                },
                ReferenceScreenshotMenuItem(title: "选择", systemImage: "checkmark.circle") {
                    presentedMenu = nil
                    selectingGroups = true
                }
            ]
        }
    }

    private func overviewRow(icon: String, title: String, state: String,
                             stateRed: Bool, stateSuffix: String? = nil) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(ConcordTheme.onSurface)
                .frame(width: 24)
            Text(title)
                .font(.body)
                .foregroundStyle(ConcordTheme.onSurface)
            Spacer()
            Text(stateSuffix.map { "\(state) · \($0)" } ?? state)
                .font(.body)
                .foregroundStyle(stateRed ? .red : ConcordTheme.onSurfaceVariant)
                .lineLimit(1)
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private func groupRow(_ group: CustomProfileGroup, profile: CustomProfile) -> some View {
        HStack(spacing: 12) {
            if selectingGroups {
                Button {
                    if selectedGroupIDs.contains(group.id) {
                        selectedGroupIDs.remove(group.id)
                    } else {
                        selectedGroupIDs.insert(group.id)
                    }
                } label: {
                    Image(systemName: selectedGroupIDs.contains(group.id)
                          ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selectedGroupIDs.contains(group.id)
                                         ? ConcordTheme.accent : Color(.tertiaryLabel))
                }
                .buttonStyle(.plain)
            }
            Button {
                editingGroup = group
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.name.isEmpty ? "未命名策略组" : group.name)
                            .font(.body)
                            .foregroundStyle(ConcordTheme.onSurface)
                        Text("\(group.type.rawValue) · \(group.members.count + group.useProviders.count) 个成员")
                            .font(.caption)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Color(.tertiaryLabel))
                }
            }
            .buttonStyle(.plain)
        }
        .contextMenu {
            Button("复制") {
                _ = store.duplicateGroup(group, in: profile)
            }
            Button("删除", role: .destructive) {
                groupDeleteUsers = store.groupUsers(group, in: profile)
                groupDeleteTarget = group
            }
        }
    }

    private func duplicateSelectedGroups(profile: CustomProfile) {
        for id in selectedGroupIDs {
            if let group = profile.groups.first(where: { $0.id == id }) {
                _ = store.duplicateGroup(group, in: profile)
            }
        }
        selectedGroupIDs.removeAll()
        selectingGroups = false
    }

    private func deleteSelectedGroups() {
        guard let profile else { return }
        for id in selectedGroupIDs {
            if let group = profile.groups.first(where: { $0.id == id }) {
                store.deleteGroup(group, in: profile)
            }
        }
        selectedGroupIDs.removeAll()
        selectingGroups = false
    }

    /// PopGuard (custom.dart): a new profile left untouched is
    /// discarded; a new profile edited but never renamed asks for a
    /// name before leaving.
    private func handleBack() {
        guard isNew else { dismiss(); return }
        if isUntouched {
            // v0.2.247 (Package F1): see .onDisappear — the
            // discard goes through ProfileStore so an active
            // profile falls back instead of vanishing under
            // a running tunnel.
            if let profile { Task { await profileStore.deleteCustomProfile(profile) } }
            dismiss()
            return
        }
        if let profile, profile.name == initialName {
            renameDraft = profile.name
            dismissAfterRename = true
            showRename = true
            // The rename alert's 保存 path renames; leaving still
            // happens on the next back tap (upstream renames then
            // pops). Do not dismiss here — the user may cancel.
            return
        }
        dismiss()
    }

    // MARK: Import (upstream _handleImportFromUrl / _handleImportFromFile)

    private func importFromURL(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ProfileImportValidation.isHTTPURL(trimmed), let url = URL(string: trimmed) else {
            importError = "链接无效"
            return
        }
        isImporting = true
        defer { isImporting = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let response = response as? HTTPURLResponse, !(200...299).contains(response.statusCode) {
                importError = "下载失败（HTTP \(response.statusCode)）"
                return
            }
            guard let text = String(data: data, encoding: .utf8) else {
                importError = "文件不是有效的文本"
                return
            }
            receiveImport(text: text)
        } catch {
            importError = error.localizedDescription
        }
    }

    private func importFromFile(_ url: URL) async {
        isImporting = true
        defer { isImporting = false }
        let accessing = url.startAccessingSecurityScopedResource()
        // Inbox/asCopy URLs are app-owned: a false scoped-access result
        // is NOT a read failure. Attempt the read and surface its actual error.
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) else {
                importError = "文件不是有效的文本"
                return
            }
            receiveImport(text: text)
        } catch {
            importError = error.localizedDescription
        }
    }

    private func receiveImport(text: String) {
        guard let profile else { return }
        do {
            let result = try CustomProfileYAMLImporter.importText(text, into: profile)
            pendingImport = result
            if profile.groups.isEmpty && profile.rules.isEmpty
                && profile.dialers.isEmpty && profile.proxyProviders.isEmpty
                && profile.ruleProviders.isEmpty && profile.exitTargets.isEmpty
                && !profile.overrides.hasAnyOverride {
                applyPendingImport()
            } else {
                showReplaceConfirm = true
            }
        } catch {
            importError = error.localizedDescription
        }
    }

    private func applyPendingImport() {
        guard let result = pendingImport, let profile else { return }
        pendingImport = nil
        // S-P8: imported node definitions go to the manual node
        // library (upstream importCustomProfile's
        // customProxies.putAll) BEFORE the profile is saved, so
        // the groups that reference them build a valid YAML.
        // addRawProxies dedupes by name against nodes already held.
        if !result.proxies.isEmpty {
            CustomProxyStore().addRawProxies(result.proxies)
        }
        store.updateProfile(result.profile)
        var noticeParts: [String] = []
        if result.droppedSubRules > 0 {
            noticeParts.append("有 \(result.droppedSubRules) 条子规则被丢弃（上游导入不支持子规则）。")
        }
        if !result.droppedTunKeys.isEmpty {
            noticeParts.append("TUN 设置中有 \(result.droppedTunKeys.count) 个无法识别的键被丢弃：\(result.droppedTunKeys.joined(separator: "、"))。")
        }
        if result.proxies.count > 0 {
            noticeParts.append("已导入 \(result.proxies.count) 个本地节点（写入手动节点库）。")
        }
        if !noticeParts.isEmpty {
            importNoticeText = "导入完成。" + noticeParts.joined()
            showImportNotice = true
        }
    }
}

// MARK: - Runtime config preview (upstream PreviewProfileView)

/// Read-only preview of the YAML this custom profile builds into
/// (upstream 运行时配置). Activation itself is Package D's job.
private struct CustomProfileRuntimeConfigSheet: View {
    let profile: CustomProfile
    @StateObject private var proxyStore = CustomProxyStore()
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var yamlText: String {
        do {
            return try CustomProfileStore.shared.buildConfigYAML(
                profile: profile, localProxies: proxyStore.rawProxies)
        } catch {
            return "# 生成失败：\(error)"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(yamlText)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(ConcordTheme.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .textSelection(.enabled)
            }
            .navigationTitle("运行时配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(copied ? "已复制" : "复制") {
                        UIPasteboard.general.string = yamlText
                        copied = true
                    }
                    .buttonStyle(UpstreamTintButtonStyle())
                }
            }
        }
        .formSheetChrome()
    }
}

// MARK: - YAML import (upstream readCustomImport / importCustomProfile)

struct CustomProfileYAMLImportResult {
    var profile: CustomProfile
    /// Sub-rules the import could not carry over (upstream
    /// importConfigReplaceTip / customImportDroppedSubRules).
    var droppedSubRules: Int
    /// Imported `proxies:` node definitions (S-P8): written to
    /// the manual node library by applyPendingImport, so groups
    /// referencing them build a valid YAML.
    var proxies: [JSONValue]
    /// `tun:` keys the model has no field for (S-P8): dropped,
    /// and named in the import notice instead of silently lost.
    var droppedTunKeys: [String]
}

/// Import mapping for a `tun:` YAML mapping (S-P8): every key
/// CustomProfileTun stores becomes an override key, so the value
/// round-trips through buildConfigYAML exactly like a migrated
/// TUN section. Keys the model has no field for are returned so
/// the caller can warn about them instead of dropping them
/// silently. Mirrors the Dns/Ntp/Sniffer import enums, but there
/// is no Tun fields table (no iOS editor), so the mapping is
/// written out directly against CustomProfileTunKey raw values.
enum CustomProfileTunImport {
    @discardableResult
    static func apply(json: JSONValue, to tun: inout CustomProfileTun,
                      keys: inout Set<CustomProfileTunKey>) -> [String] {
        guard case .object(let dict) = json else { return [] }
        var dropped: [String] = []
        func intList(_ value: JSONValue?) -> [Int]? {
            value?.arrayValue?.compactMap(\.intValue)
        }
        for (key, value) in dict {
            guard let tunKey = CustomProfileTunKey(rawValue: key) else {
                dropped.append(key)
                continue
            }
            keys.insert(tunKey)
            switch tunKey {
            case .enable: tun.enable = value.boolValue
            case .stack: tun.stack = value.stringValue
            case .mtu: tun.mtu = value.intValue
            case .congestionController: tun.congestionController = value.stringValue
            case .strictRoute: tun.strictRoute = value.boolValue
            case .routeAddress: tun.routeAddress = value.stringList
            case .routeExcludeAddress: tun.routeExcludeAddress = value.stringList
            case .dnsHijack: tun.dnsHijack = value.stringList
            case .udpTimeout: tun.udpTimeout = value.intValue
            case .disableIcmpForwarding: tun.disableIcmpForwarding = value.boolValue
            case .includeInterface: tun.includeInterface = value.stringList
            case .excludeInterface: tun.excludeInterface = value.stringList
            case .includeUid: tun.includeUid = intList(value)
            case .excludeUid: tun.excludeUid = intList(value)
            case .excludeSrcPort: tun.excludeSrcPort = intList(value)
            case .excludeDstPort: tun.excludeDstPort = intList(value)
            }
        }
        return dropped.sorted()
    }
}

enum CustomProfileYAMLImporter {
    static func importText(_ text: String, into profile: CustomProfile) throws -> CustomProfileYAMLImportResult {
        let doc = try YamlParser.parse(text)
        guard case .object(let top) = doc else {
            throw YamlParserError(line: nil, message: "顶层必须是映射（key: value 形式）")
        }
        var out = profile
        var dropped = 0
        // Sub-rules: upstream's own import reports them as dropped.
        if case .object(let subRules) = top["sub-rules"] {
            dropped += subRules.count
        }
        out.groups = (top["proxy-groups"]?.arrayValue ?? []).compactMap { parseGroup($0) }
        out.rules = []
        for item in top["rules"]?.arrayValue ?? [] {
            guard case .string(let line) = item else { continue }
            let rule = CustomProfileRule.parse(line)
            if rule.action == .subRule { dropped += 1; continue }
            out.rules.append(rule)
        }
        out.proxyProviders = parseProviders(top["proxy-providers"]?.objectValue ?? [:], isRule: false)
        out.ruleProviders = parseProviders(top["rule-providers"]?.objectValue ?? [:], isRule: true)
        // Dialers live on local proxy entries (upstream
        // appProxiesPayload): name -> dialer-proxy.
        var dialers: [String: String] = [:]
        // S-P8: imported node definitions are KEPT (upstream
        // importCustomProfile writes every imported proxy into
        // the manual node library). Only the definitions with a
        // name are usable — a nameless entry cannot be selected,
        // so it is dropped with the dialer scan below.
        var importedProxies: [JSONValue] = []
        for item in top["proxies"]?.arrayValue ?? [] {
            guard case .object(let node) = item,
                  case .string(let name) = node["name"], !name.isEmpty else { continue }
            importedProxies.append(item)
            if case .string(let dialer) = node["dialer-proxy"], !dialer.isEmpty {
                dialers[name] = dialer
            }
        }
        out.dialers = dialers
        var overrides = CustomProfileOverrides()
        if case .object(let dns) = top["dns"] {
            CustomProfileDnsImport.apply(json: .object(dns), to: &overrides.dns, keys: &overrides.dnsKeys)
        }
        if case .object(let ntp) = top["ntp"] {
            CustomProfileNtpImport.apply(json: .object(ntp), to: &overrides.ntp, keys: &overrides.ntpKeys)
        }
        if case .object(let sniffer) = top["sniffer"] {
            CustomProfileSnifferImport.apply(json: .object(sniffer), to: &overrides.sniffer, keys: &overrides.snifferKeys)
        }
        // S-P8: TUN is imported like the other three sections
        // (CustomProfileTunImport maps every key the model has;
        // keys it does not know are reported back as dropped
        // instead of silently lost). TUN has no iOS editor
        // (desktop-only upstream), but the values are stored and
        // buildConfigYAML emits them — the same stored-only shape
        // migration already produces.
        var droppedTunKeys: [String] = []
        if case .object(let tun) = top["tun"] {
            droppedTunKeys = CustomProfileTunImport.apply(
                json: .object(tun), to: &overrides.tun, keys: &overrides.tunKeys)
        }
        out.overrides = overrides
        return CustomProfileYAMLImportResult(
            profile: out, droppedSubRules: dropped,
            proxies: importedProxies, droppedTunKeys: droppedTunKeys)
    }

    private static func parseGroup(_ value: JSONValue) -> CustomProfileGroup? {
        guard case .object(let dict) = value,
              case .string(let name) = dict["name"], !name.isEmpty else { return nil }
        var group = CustomProfileGroup(name: name)
        if let type = dict["type"]?.stringValue,
           let parsed = CustomProfileGroupType(rawValue: type) {
            group.type = parsed
        }
        group.members = dict["proxies"]?.stringList ?? []
        group.useProviders = dict["use"]?.stringList ?? []
        if case .object(let positions) = dict["use-position"] {
            var map: [String: Int] = [:]
            for (key, value) in positions {
                if let int = value.intValue { map[key] = int }
            }
            group.usePosition = map.isEmpty ? nil : map
        }
        group.url = dict["url"]?.stringValue ?? ""
        group.interval = dict["interval"]?.intValue ?? 0
        group.timeout = dict["timeout"]?.intValue ?? 0
        group.tolerance = dict["tolerance"]?.intValue ?? 0
        group.lazy = dict["lazy"]?.boolValue
        group.hidden = dict["hidden"]?.boolValue ?? false
        group.disableUDP = dict["disable-udp"]?.boolValue ?? false
        group.filter = dict["filter"]?.stringValue ?? ""
        group.excludeFilter = dict["exclude-filter"]?.stringValue ?? ""
        group.excludeType = dict["exclude-type"]?.stringValue ?? ""
        group.includeAllProxies = dict["include-all-proxies"]?.boolValue ?? false
        group.includeAllProviders = dict["include-all-providers"]?.boolValue ?? false
        if let strategy = dict["strategy"]?.stringValue,
           let parsed = CustomProfileLoadBalanceStrategy(rawValue: strategy) {
            group.strategy = parsed
        }
        group.icon = dict["icon"]?.stringValue ?? ""
        group.maxFailedTimes = dict["max-failed-times"]?.intValue
        group.expectedStatus = dict["expected-status"]?.stringValue
        group.emptyFallback = dict["empty-fallback"]?.stringValue
        group.defaultSelected = dict["default-selected"]?.stringValue
        group.hashKey = dict["hash-key"]?.stringValue
        group.policyPriority = dict["policy-priority"]?.stringValue
        return group
    }

    private static func parseProviders(_ dict: [String: JSONValue], isRule: Bool) -> [CustomProfileProviderRef] {
        dict.compactMap { (name, value) -> CustomProfileProviderRef? in
            guard case .object(let entry) = value else { return nil }
            var ref = CustomProfileProviderRef(name: name)
            let type = entry["type"]?.stringValue ?? "http"
            ref.kind = type == "file" ? .file : .http
            ref.url = entry["url"]?.stringValue
            ref.path = entry["path"]?.stringValue
            ref.interval = entry["interval"]?.intValue
            if isRule {
                ref.behavior = entry["behavior"]?.stringValue
                ref.format = entry["format"]?.stringValue
            } else {
                var options = CustomProfileProviderOptions()
                if case .object(let hc) = entry["health-check"] {
                    options.healthCheck = CustomProfileProviderHealthCheck(
                        url: hc["url"]?.stringValue,
                        interval: hc["interval"]?.intValue,
                        timeout: hc["timeout"]?.intValue,
                        lazy: hc["lazy"]?.boolValue,
                        expectedStatus: hc["expected-status"]?.stringValue)
                }
                options.filter = entry["filter"]?.stringValue
                options.excludeFilter = entry["exclude-filter"]?.stringValue
                if case .object(let ov) = entry["override"] {
                    options.proxyOverride = CustomProfileProviderOverride(
                        additionalPrefix: ov["additional-prefix"]?.stringValue,
                        additionalSuffix: ov["additional-suffix"]?.stringValue,
                        udp: ov["udp"]?.boolValue,
                        skipCertVerify: ov["skip-cert-verify"]?.boolValue,
                        ipVersion: ov["ip-version"]?.stringValue)
                }
                ref.options = options.isEmpty ? nil : options
            }
            return ref
        }
        .sorted { $0.name < $1.name }
    }
}

// MARK: - JSONValue accessors (shared by the editor files)
//
// v0.2.247 CI fix: stringValue / arrayValue / objectValue used to be
// defined here too, but ConcordClient.swift already defines all three
// on JSONValue with identical bodies — the duplicate definitions broke
// the CI build ("invalid redeclaration"). They live there now; this
// extension keeps only the accessors ConcordClient does NOT have.

extension JSONValue {
    var intValue: Int? {
        switch self {
        case .int(let value): return Int(value)
        case .double(let value): return Int(value)
        case .string(let value): return Int(value)
        default: return nil
        }
    }

    var boolValue: Bool? {
        switch self {
        case .bool(let value): return value
        case .string(let value):
            if value == "true" { return true }
            if value == "false" { return false }
            return nil
        default: return nil
        }
    }

    /// A string list, or a single string treated as one item.
    var stringList: [String]? {
        switch self {
        case .array(let values):
            return values.compactMap(\.stringValue)
        case .string(let value):
            return [value]
        default:
            return nil
        }
    }

    var stringMap: [String: String]? {
        guard case .object(let dict) = self else { return nil }
        var out: [String: String] = [:]
        for (key, value) in dict {
            if let string = value.stringValue { out[key] = string }
        }
        return out
    }
}

// MARK: - Shared small UI

/// "最后更新" text for a provider row (upstream LastUpdateTimeText).
/// Nil date renders nothing.
enum CustomProfileUI {
    static func lastUpdateText(_ date: Date?) -> String? {
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return "更新于 \(formatter.string(from: date))"
    }
}

/// Static vector approximation; device pixel/animation QA is still required.
private struct ProfileGroupsEmptyIllustration: View {
    var body: some View {
        ZStack {
            Circle().fill(ConcordTheme.accent.opacity(0.08)).frame(width: 116, height: 116)
            RoundedRectangle(cornerRadius: 28).fill(ConcordTheme.accent.opacity(0.08))
                .frame(width: 100, height: 104).rotationEffect(.degrees(18))
            VStack(spacing: 5) {
                Capsule().fill(ConcordTheme.accent).frame(width: 62, height: 19)
                RoundedRectangle(cornerRadius: 12).fill(ConcordTheme.accent)
                    .frame(width: 60, height: 40)
                    .overlay { Capsule().fill(.white).frame(width: 20, height: 5) }
            }
            Circle().fill(ConcordTheme.accent).frame(width: 8, height: 8).offset(x: -49, y: -52)
            Circle().fill(ConcordTheme.accent.opacity(0.45)).frame(width: 6, height: 6).offset(x: 47, y: -45)
            Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                .foregroundStyle(ConcordTheme.accent).offset(x: 52, y: 43)
            Circle().stroke(ConcordTheme.accent, lineWidth: 3)
                .frame(width: 10, height: 10).offset(x: -42, y: 53)
        }
        .frame(width: 150, height: 150).accessibilityHidden(true)
    }
}

private enum CustomProfileMenu: Hashable {
    case title, imports, groups
}

private struct CustomProfileMenuAnchorKey: PreferenceKey {
    static var defaultValue: [CustomProfileMenu: Anchor<CGRect>] = [:]
    static func reduce(value: inout [CustomProfileMenu: Anchor<CGRect>],
                       nextValue: () -> [CustomProfileMenu: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}
