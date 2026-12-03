import SwiftUI

// MARK: - Edit profile (FlClash: lib/views/profiles/edit.dart)
//
// Name field, URL field (URL profiles only), age 私钥 field,
// auto-update toggle + interval (minutes), profile file item
// (size + last modified, tap -> ConfigEditorView, menu 编辑 / 上传）.
// Save (check button) validates like FlClash and calls
// ProfileStore.updateProfileMeta; when the URL changed it also
// re-downloads via update (FlClash behavior). Renaming a URL
// profile (v0.2.156, upstream Profiles.put → renameUse) rewrites
// the mapped proxy provider in every custom profile that links
// it and re-applies the active custom profile when it is one of
// them.
//
// Wiring (v0.2.219 audit, all verified in code):
// - Auto-update: updateProfileMeta persists the per-profile switch
//   + interval; ProfileStore.updateDueProfiles() fires when a URL
//   profile is due (updatedAt + interval, default 1440 min) and
//   ContentView drives it with a 20-minute timer + a launch check
//   behind the global auto-update switch (default on).
// - The age key is stored per profile and never logged; it is now
//   consumed on download / update / file upload via the core's
//   config.decrypt (ProfileStore), which needs a running tunnel.
// - ConfigEditorView now edits THIS profile's file (v0.2.32),
//   active or not, so the file row's editor opens the right file.
// - An uploaded file is staged until save (FlClash stages its
//   _fileData the same way); backing out discards it.

struct EditProfileView: View {
    let profile: Profile
    @EnvironmentObject private var profileStore: ProfileStore
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var urlString: String
    @State private var ageSecretKey: String
    @State private var autoUpdate: Bool
    @State private var intervalText: String
    @State private var validationError: String?
    @State private var fileInfo: (size: Int, lastModified: Date?)?
    @State private var pendingFileData: Data?
    @State private var pendingFileSize: Int?
    @State private var showEditor = false
    @State private var uploadError: String?
    @State private var isSaving = false
    @State private var showAutoUpdatePrompt = false
    @State private var showDiscardAlert = false
    /// v0.2.219: age-key visibility (upstream FormRowSecretTextField
    /// eye toggle, form_row.dart:230-294).
    @State private var ageRevealed = false

    init(profile: Profile) {
        self.profile = profile
        _name = State(initialValue: profile.name)
        _urlString = State(initialValue: profile.urlString ?? "")
        _ageSecretKey = State(initialValue: profile.ageSecretKey ?? "")
        _autoUpdate = State(initialValue: profile.autoUpdate)
        _intervalText = State(initialValue: profile.autoUpdateIntervalMinutes.map(String.init) ?? "1440")
    }

    private var isURLProfile: Bool { profile.kind == .url }

    // MARK: Field-level validity (FlClash edit.dart:420-424:
    // ErrorBanner + per-field invalid flags)
    private var isNameInvalid: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || duplicateNameIssue != nil
    }

    /// A rename to a name another profile already has (v0.2.156:
    /// upstream auto-dedups labels with optimizeLabel; the app
    /// blocks instead, the 155 pattern). Nil when the name is
    /// empty (the empty check owns that) or unchanged.
    private var duplicateNameIssue: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != profile.name else { return nil }
        guard profileStore.profiles.contains(where: { $0.id != profile.id && $0.name == trimmed }) else { return nil }
        return "已有同名配置「\(trimmed)」"
    }

    private var isURLInvalid: Bool {
        guard isURLProfile else { return false }
        let url = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        return url.isEmpty || URL(string: url)?.scheme?.hasPrefix("http") != true
    }

    private var isIntervalInvalid: Bool {
        guard isURLProfile, autoUpdate else { return false }
        guard let minutes = Int(intervalText), minutes > 0 else { return true }
        return false
    }

    private var displayedFileSize: Int {
        pendingFileSize ?? fileInfo?.size ?? 0
    }

    private var displayedLastModified: Date? {
        pendingFileData == nil ? fileInfo?.lastModified : Date()
    }

    private var validationIssue: String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "请填写名称"
        }
        if let dup = duplicateNameIssue { return dup }
        guard isURLProfile else { return nil }
        let url = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if url.isEmpty {
            return "请填写订阅链接"
        }
        guard URL(string: url)?.scheme?.hasPrefix("http") == true else {
            return "订阅链接无效"
        }
        if autoUpdate {
            guard let minutes = Int(intervalText), minutes > 0 else {
                return "请填写有效的自动更新间隔（分钟）"
            }
        }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let validationError {
                    Text(validationError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                }
                // v0.2.219 (upstream edit.dart:304-322 + screenshot):
                // one card, horizontal FormRow rows — title left,
                // field right-aligned, 17pt body (FormRowTextField
                // textAlign end). Labels are upstream l10n (名称 /
                // URL / age 私钥).
                UpstreamCardSection(header: nil) {
                    fieldRow(label: "名称", invalid: isNameInvalid, error: isNameInvalid ? (duplicateNameIssue ?? "请填写名称") : nil) {
                        TextField("必填", text: $name)
                            .font(.body)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    if isURLProfile {
                        UpstreamDivider(leading: 16)
                        fieldRow(label: "URL", invalid: isURLInvalid, error: isURLInvalid ? "订阅链接无效，应为 http(s) 链接" : nil) {
                            TextField("必填", text: $urlString)
                                .font(.body)
                                .multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                        }
                    }
                    UpstreamDivider(leading: 16)
                    fieldRow(label: "age 私钥") {
                        HStack(spacing: 8) {
                            Group {
                                if ageRevealed {
                                    TextField("可选", text: $ageSecretKey)
                                        .font(.body)
                                        .multilineTextAlignment(.trailing)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                } else {
                                    SecureField("可选", text: $ageSecretKey)
                                        .font(.body)
                                        .multilineTextAlignment(.trailing)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                }
                            }
                            Button { ageRevealed.toggle() } label: {
                                Image(systemName: ageRevealed ? "eye.slash" : "eye")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(UpstreamTintButtonStyle())
                            .accessibilityLabel(ageRevealed ? "隐藏私钥" : "显示私钥")
                        }
                    }
                }
            if isURLProfile {
                UpstreamCardSection(header: nil) {
                    // Upstream FormRow (edit.dart:324-328): the row
                    // toggles; trailing Switch (52x32 upstream
                    // track, UpstreamToggleStyle). The label tap
                    // toggles via gesture — wrapping the Toggle in
                    // a Button would double-toggle (the style is
                    // itself a Button).
                    HStack(spacing: 16) {
                        Text("自动更新")
                            .font(.body)
                            .foregroundStyle(Color(.label))
                            .onTapGesture { autoUpdate.toggle() }
                        Spacer()
                        Toggle("自动更新", isOn: $autoUpdate)
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 56)
                    if autoUpdate {
                        UpstreamDivider(leading: 16)
                        fieldRow(label: "自动更新间隔", invalid: isIntervalInvalid, error: isIntervalInvalid ? "请填写有效的自动更新间隔（分钟）" : nil) {
                            HStack(spacing: 4) {
                                TextField("必填", text: $intervalText)
                                    .font(.body)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .foregroundStyle(isIntervalInvalid ? .red : .primary)
                                Text("分钟")
                                    .font(.body)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
                // v0.2.219 (upstream _ProfileFileItem, edit.dart:
                // 534-606): title 配置, subtitle = last update time
                // under the title, trailing size + disclosure. The
                // size is traffic-style with no space ("44.3KB").
                // The staged-file note is gone: upstream shows the
                // staged size in this same row instead.
                UpstreamCardSection(header: nil) {
                    Button { showEditor = true } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("配置")
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                Text(fileSubtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            }
                            Spacer()
                            Text(formattedFileSize)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            UpstreamChevron()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(minHeight: 56)
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                    .contextMenu {
                        Button { showEditor = true } label: {
                            Label("编辑", systemImage: "square.and.pencil")
                                .font(.subheadline)
                        }
                        Button {
                            // v0.2.186: picked through FileImportPresenter
                            // (v0.2.177) — SwiftUI's .fileImporter orphans
                            // its coordinator here, so the pick never fires.
                            FileImportPresenter.shared.present { url in
                                handlePickedFile(.success(url))
                            }
                        } label: {
                            Label("上传", systemImage: "square.and.arrow.up")
                                .font(.subheadline)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            // v0.2.66: tab-bar clearance for pushed pages
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .navigationBarBackButtonHidden(true)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 16) {
                    UpstreamBackButton {
                        // v0.2.192 (C-37, upstream edit.dart:336-352
                        // PopGuard): the back guard fires ONLY when a
                        // file is staged — edited fields alone do not
                        // ask (upstream's PopGuard watches _fileData).
                        if pendingFileData != nil {
                            showDiscardAlert = true
                        } else {
                            dismiss()
                        }
                    }
                    Text("编辑")
                        .font(.system(size: 24, weight: .semibold))
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                // v0.2.219: the ✓ is a tonal circle, as in the
                // reference shot (upstream confirmationAction).
                UpstreamBarButton(systemName: "checkmark", label: "保存", tonal: true) {
                    Task { await save() }
                }
                .disabled(isSaving)
            }
        }
        .navigationDestination(isPresented: $showEditor) {
            ConfigEditorView(targetProfile: profile)
        }
        .alert("提示", isPresented: Binding(
            get: { uploadError != nil },
            set: { if !$0 { uploadError = nil } }
        )) {
            Button("common.ok".l10n, role: .cancel) {}
        } message: {
            Text(uploadError ?? "")
        }
        // FlClash edit.dart:290-300: replacing the file while
        // auto-update is on asks whether to turn auto-update off.
        // v0.2.192 (C-38, upstream edit.dart:147-155): a confirm
        // dialog — confirm turns auto-update OFF, cancel keeps
        // everything as-is (no "keep auto-update and save" option).
        .alert("提示", isPresented: $showAutoUpdatePrompt) {
            Button("确认") {
                Task { await saveConfirmed(turnOffAutoUpdate: true) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这个订阅开了自动更新，下次自动更新会把你手动换的文件覆盖掉。是否关闭自动更新？")
        }
        // FlClash edit.dart:336-352 PopGuard: backing out with a
        // staged file asks first. v0.2.192 (C-37): two buttons —
        // 确认保存 / 取消返回.
        .alert("提示", isPresented: $showDiscardAlert) {
            Button("确认保存") {
                Task { await save() }
            }
            Button("取消返回", role: .cancel) {
                dismiss()
            }
        } message: {
            Text("已暂存了新配置文件，返回前是否保存？")
        }
        .task {
            fileInfo = profileStore.profileFileInfo(profile)
        }
        // v0.2.219 audit: re-read the file row on every return
        // from the config editor (upstream _editProfileFile refreshes
        // _fileInfoNotifier when the editor pops with new data); a
        // .task alone does not reliably re-run on pop.
        .onAppear {
            fileInfo = profileStore.profileFileInfo(profile)
        }
    }

    private var fileSubtitle: String {
        if let modified = displayedLastModified {
            return ConcordRelativeTime.string(since: modified)
        }
        return "未知"
    }

    /// File size the way upstream shows it (traffic.show, no space:
    /// "44.3KB", not ByteCountFormatter's "44.3 KB").
    private var formattedFileSize: String {
        let bytes = displayedFileSize
        if bytes < 1024 { return "\(bytes)B" }
        if bytes < 1024 * 1024 { return String(format: "%.1fKB", Double(bytes) / 1024) }
        if bytes < 1024 * 1024 * 1024 { return String(format: "%.1fMB", Double(bytes) / (1024 * 1024)) }
        return String(format: "%.1fGB", Double(bytes) / (1024 * 1024 * 1024))
    }

    /// One horizontal FormRow (v0.2.219, upstream form_row.dart:
    /// FormRow — title left, max ~50% of the row, trailing field
    /// right-aligned in a row-height box; 56pt minimum row height).
    @ViewBuilder
    private func fieldRow<Content: View>(label: String, invalid: Bool = false, error: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 16) {
                Text(label)
                    .font(.body)
                    .foregroundStyle(invalid ? .red : .primary)
                    .frame(maxWidth: 160, alignment: .leading)
                content()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
    }

    /// Upload stages the file until save (FlClash stages _fileData
    /// the same way). The picked file is read through the
    /// security-scoped URL; a failed read is shown in an alert,
    /// never swallowed.
    private func handlePickedFile(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                pendingFileData = data
                pendingFileSize = data.count
            } catch {
                uploadError = "读取文件失败：\(error.localizedDescription)"
            }
        case .failure(let error):
            uploadError = "选择文件失败：\(error.localizedDescription)"
        }
    }

    private func save() async {
        if let issue = validationIssue {
            validationError = issue
            return
        }
        // C6: a manual file replacement while auto-update is on
        // asks whether to turn auto-update off first.
        if pendingFileData != nil, autoUpdate {
            showAutoUpdatePrompt = true
            return
        }
        await saveConfirmed(turnOffAutoUpdate: false)
    }

    private func saveConfirmed(turnOffAutoUpdate: Bool) async {
        isSaving = true
        defer { isSaving = false }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = ageSecretKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let interval = Int(intervalText)
        let effectiveAutoUpdate = turnOffAutoUpdate ? false : autoUpdate
        // v0.2.156: a renamed URL profile rewrites the mapped
        // proxy provider in every custom profile linking it
        // (upstream Profiles.put → renameUse +
        // renamedProxyProviders).
        // Validate BEFORE anything is persisted, so a blocked
        // rename leaves no half-saved state behind. Only URL
        // profiles can be provider profiles (file profiles are
        // never mapped), so only they rewrite.
        let profileRenamed = isURLProfile && trimmedName != profile.name
        if profileRenamed,
           let issue = renameProviderProfileIssue(
               profileId: profile.id, oldName: profile.name, newName: trimmedName,
               otherProfileNames: profileStore.profiles.filter { $0.id != profile.id }.map { $0.name }) {
            validationError = issue
            return
        }
        // FlClash edit.dart: a staged file wins over a URL change —
        // the file branch saves the file and never re-downloads in
        // the same save, so the upload cannot be overwritten by a
        // fresh download (B13). And meta is persisted only AFTER
        // the file write succeeds, so a file failure leaves no
        // partial save behind (B14).
        if let data = pendingFileData {
            await profileStore.updateProfileFile(
                profile, data: data,
                ageSecretKey: trimmedKey.isEmpty ? nil : trimmedKey
            )
            if let error = profileStore.lastError {
                validationError = error
                return
            }
        }
        let keyChanged = (profile.ageSecretKey ?? "") != trimmedKey
        let urlChanged = profileStore.updateProfileMeta(
            profile,
            name: trimmedName,
            urlString: isURLProfile ? trimmedURL : profile.urlString,
            ageSecretKey: trimmedKey.isEmpty ? nil : trimmedKey,
            autoUpdate: effectiveAutoUpdate,
            autoUpdateIntervalMinutes: effectiveAutoUpdate ? interval : profile.autoUpdateIntervalMinutes
        )
        // v0.2.156: after the new name is saved, rewrite the
        // mapped providers, then re-apply the active custom
        // profile when it is one of the affected ones (the
        // running engine only sees the new provider name at the
        // next apply).
        // Runs before the pending-file early return below so the
        // file-upload branch benefits too.
        // Logic-audit B4: a re-apply failure is surfaced, not
        // swallowed — the rename is already saved, only the live
        // engine still runs the old names, so the save stops here
        // with the error instead of dismissing with a false
        // success.
        if profileRenamed {
            let affected = renameProviderProfileReferences(profileId: profile.id, oldName: profile.name, newName: trimmedName)
            var reapplyError: String?
            for customId in affected {
                guard profileStore.activeCustomProfileID == customId,
                      let custom = CustomProfileStore.shared.profile(id: customId) else { continue }
                await profileStore.activateCustomProfile(custom)
                if let error = profileStore.lastError {
                    reapplyError = error
                    break
                }
            }
            if let error = reapplyError {
                validationError = "重命名已保存，但重新应用配置失败：\(error)（下次启动 VPN 时生效）"
                return
            }
        }
        // A file was just uploaded: do not re-download over it in
        // this save, even when the URL (or key) also changed. The
        // next manual / automatic update will fetch from the new
        // URL; the auto-update prompt above already warned about
        // that when auto-update is on.
        guard pendingFileData == nil else {
            // FlClash edit.dart dispose(): saving auto-applies the
            // profile — a saved edit to the ACTIVE profile takes
            // effect without a manual re-apply.
            if let failure = await applyIfActive() {
                validationError = failure
                return
            }
            dismiss()
            return
        }
        // FlClash edit.dart hasUpdate = URL or age-key changed:
        // either one re-downloads (the key is needed to decrypt an
        // age-encrypted download).
        if urlChanged || keyChanged,
           let fresh = profileStore.profiles.first(where: { $0.id == profile.id }) {
            await profileStore.update(fresh)
            if let error = profileStore.lastError {
                validationError = error
                return
            }
        }
        if let failure = await applyIfActive() {
            validationError = failure
            return
        }
        dismiss()
    }

    /// FlClash edit.dart dispose() autoApplyProfile: after a
    /// successful save, re-apply the profile when it is the active
    /// one, so the edit takes effect live (or at next start when
    /// the VPN is off — reapplyActive handles that). Returns the
    /// re-apply failure message, if any (logic-audit B4: the old
    /// `_ =` discard hid a live-apply failure behind a dismiss);
    /// nil when the profile is not active, the tunnel is stopped,
    /// or the re-apply succeeded.
    private func applyIfActive() async -> String? {
        guard profile.id == profileStore.activeProfile?.id else { return nil }
        let result = await profileStore.reapplyActive()
        guard let result, result.hasPrefix("重新应用失败") else { return nil }
        return result
    }

    // MARK: - URL-profile rename references (v0.2.247)
    //
    // v0.2.247 rewire of the deleted
    // CustomSubscriptionStore.renameProviderProfileIssue /
    // renameProviderProfileReferences (upstream Profiles.put →
    // renameUse + renamedProxyProviders). Custom profiles link
    // a URL profile by id (CustomProfileProviderRef
    // .linkedProfileId), so a rename only has to move the refs
    // still named the old profile name — a ref renamed locally
    // in the editor keeps its name, exactly like the old
    // map-key behaviour. Groups reference providers by name
    // (useProviders), so those follow the rename; members are
    // node/group names, not provider names, and are untouched.
    // NOTE: the same two helpers exist in ConfigEditorView
    // (the other rename path) — kept in sync by hand; do not
    // let them drift. A shared home needs a new file +
    // pbxproj entry, which is out of this package's scope.

    /// Why a URL Profile rename from `oldName` to `newName`
    /// cannot run. Nil = the rename is safe. Checks: empty;
    /// the new name collides with another Profile's name
    /// (exact match — upstream auto-dedups labels with
    /// optimizeLabel, the app blocks instead, the 155
    /// pattern); the new name collides with a proxy-provider
    /// name in an affected custom profile (other than the
    /// renamed one(s)).
    private func renameProviderProfileIssue(profileId: UUID, oldName: String, newName: String, otherProfileNames: [String]) -> String? {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "请填写名称" }
        guard trimmed != oldName else { return nil }
        if otherProfileNames.contains(trimmed) {
            return "已有同名配置「\(trimmed)」"
        }
        for custom in CustomProfileStore.shared.profiles {
            let mapped = custom.proxyProviders.filter { $0.linkedProfileId == profileId && $0.name == oldName }
            guard !mapped.isEmpty else { continue }
            // Two definitions sharing oldName would leave the
            // rewrite ambiguous — block it; the user renames
            // one twin in the editor first.
            if custom.proxyProviders.filter({ $0.name == oldName }).count > 1 {
                return "自定义配置「\(custom.name)」里代理提供方「\(oldName)」重名，请先在自定义配置内重命名其中一个再改名"
            }
            if custom.proxyProviders.contains(where: { $0.name == trimmed && $0.name != oldName }) {
                return "自定义配置「\(custom.name)」里已有代理提供方「\(trimmed)」"
            }
        }
        return nil
    }

    /// Rewrites proxy-provider references after a URL Profile
    /// is renamed. Only custom profiles linking the profile
    /// (by linkedProfileId) whose provider ref is still named
    /// the old profile name are touched: the ref takes the new
    /// name and groups using it follow. Returns the ids of the
    /// custom profiles that changed, so the caller can
    /// re-apply the active one.
    @discardableResult
    private func renameProviderProfileReferences(profileId: UUID, oldName: String, newName: String) -> [UUID] {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != oldName else { return [] }
        var affected: [UUID] = []
        for var custom in CustomProfileStore.shared.profiles {
            guard custom.proxyProviders.contains(where: { $0.linkedProfileId == profileId && $0.name == oldName }) else { continue }
            // Defensive (the validator blocks duplicate oldName
            // definitions and newName collisions): skip rather
            // than half-rename.
            guard custom.proxyProviders.filter({ $0.name == oldName }).count <= 1,
                  !custom.proxyProviders.contains(where: { $0.name == trimmed }) else { continue }
            for index in custom.proxyProviders.indices where custom.proxyProviders[index].name == oldName && custom.proxyProviders[index].linkedProfileId == profileId {
                custom.proxyProviders[index].name = trimmed
            }
            for index in custom.groups.indices {
                custom.groups[index].useProviders = custom.groups[index].useProviders.map { $0 == oldName ? trimmed : $0 }
            }
            CustomProfileStore.shared.updateProfile(custom)
            affected.append(custom.id)
        }
        return affected
    }
}
