import SwiftUI

// MARK: - Edit provider (FlClash providers.dart _EditProviderView)
//
// FlClash's edit opens the provider's text in the editor and saves
// it back with provider.sideLoad. The core does not expose a
// provider URL (ConcordProviderInfo has no url field), so this form
// takes the name plus a fresh link: saving downloads the link and
// side-loads the content under that name (provider.sideLoad).
// Renaming alone via that flow creates the provider under the new
// name — the old name is left alone, since the core has no
// rename/delete for providers. A TRUE rename (v0.2.156, upstream
// ClashProviders.put) is offered in the "重命名提供方" section for
// a rule provider backed by a ClashProvider record: it renames
// the record label and rewrites the RULE-SET references in every
// custom profile linking the record. The record is resolved by
// matching the provider's file path against the record's
// downloaded content file (clash-providers/<md5(id@url)>);
// v0.2.247: the old confined-path resolution
// (providers/<sub-id>/rules/<token>) died with the custom
// subscriptions, and providers still pointing at confined files
// from an earlier version simply show no rename section until
// the profile is switched once (the shared config is then
// rewritten cleanly).

struct EditProviderView: View {
    let provider: ConcordProviderInfo

    @EnvironmentObject private var ruleStore: RuleStore
    @EnvironmentObject private var profileStore: ProfileStore
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var urlString = ""
    @State private var isSaving = false
    @State private var message: String?
    @State private var errorMessage: String?
    /// The ClashProvider record behind this provider, when the
    /// provider is a rule provider backed by one (v0.2.156).
    /// Nil for profile-defined / http-cache providers, which
    /// have no record to rename. Resolved by matching the
    /// provider's file path against the record's downloaded
    /// content file (see .task).
    @State private var linkedRecord: ClashProvider?
    @State private var isRenaming = false
    /// Provider text editing (FlClash providers.dart _EditProviderView
    /// IS an EditorPage over the provider's text file, load via
    /// _openProviderText, save via _sideLoadProvider). Rule sets load
    /// via core.dumpRuleSet; other providers are read from their file
    /// at `path` (resolved against the App Group container).
    @State private var providerText: String?
    @State private var originalProviderText: String?
    @State private var isLoadingText = false
    @State private var textLoadError: String?
    @State private var isSavingText = false
    /// Subscription info (FlClash providers.dart _TrafficMeter):
    /// provider.get carries subscriptionInfo when the provider is a
    /// subscription.
    @State private var detailInfo: ConcordProviderInfo?

    init(provider: ConcordProviderInfo) {
        self.provider = provider
        _name = State(initialValue: provider.name)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespaces)
    }

    private var trimmedURL: String {
        urlString.trimmingCharacters(in: .whitespaces)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("当前提供方") {
                    detailRow("类型", provider.type)
                    detailRow("传输方式", provider.vehicleType)
                    detailRow("条目", "\(provider.count) 条")
                    detailRow("路径", provider.path)
                    if let updatedAt = provider.updatedAt {
                        detailRow(
                            "更新于",
                            Date(timeIntervalSince1970: TimeInterval(updatedAt))
                                .formatted(date: .abbreviated, time: .shortened)
                        )
                    }
                    if let behavior = provider.behavior, !behavior.isEmpty {
                        detailRow("行为", behavior)
                    }
                    if let format = provider.format, !format.isEmpty {
                        detailRow("格式", format)
                    }
                    if let info = detailInfo?.subscriptionInfo {
                        detailRow("已用流量", ByteCountFormatter.string(fromByteCount: info.upload + info.download, countStyle: .file))
                        if info.total > 0 {
                            detailRow("总流量", ByteCountFormatter.string(fromByteCount: info.total, countStyle: .file))
                            ProgressView(value: min(Double(info.upload + info.download) / Double(info.total), 1.0))
                        }
                        if info.expire > 0 {
                            detailRow("到期", Date(timeIntervalSince1970: TimeInterval(info.expire)).formatted(date: .abbreviated, time: .omitted))
                        }
                    }
                }
                // Provider content (FlClash _EditProviderView +
                // preview): rule sets via core.dumpRuleSet, other
                // providers from their file. Editing saves back with
                // provider.sideLoad under the same name.
                Section("提供方内容") {
                    if isLoadingText {
                        ProgressView("正在读取内容…")
                            .font(.footnote)
                    } else if let text = providerText {
                        TextEditor(text: Binding(
                            get: { providerText ?? "" },
                            set: { providerText = $0 }
                        ))
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 220)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        // v0.2.219 (B): List-row buttons take the
                        // Ink style like every other row button in
                        // the app (FontPickerView, EditProfileView).
                        Button(isSavingText ? "保存中…" : "保存内容") {
                            Task { await saveText() }
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                        .disabled(isSavingText || providerText == originalProviderText)
                        Text(text.isEmpty ? "内容为空。" : "共 \(text.count) 个字符。保存后以「\(provider.name)」重新载入（provider.sideLoad）。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(textLoadError ?? "还没有读取内容。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("读取内容") {
                            Task { await loadText() }
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                    }
                    if let error = ruleStore.lastError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                Section("编辑") {
                    TextField("提供方名称", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("订阅链接（https://…）", text: $urlString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Text("核心不保存提供方的订阅链接：这里重新填写链接，保存时会下载内容并以该名称载入（provider.sideLoad）。只改名称不填链接时，不会真正重命名——要真正重命名请用下面的「重命名提供方」。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                // True record rename (v0.2.156; upstream
                // ClashProviders.put): only for a rule provider
                // backed by a ClashProvider record — the record
                // label is renamed and every custom profile
                // linking the record has its RULE-SET references
                // rewritten, then the active profile is
                // re-applied when it references the record.
                // No URL is needed and no content is re-downloaded.
                if let record = linkedRecord {
                    Section("重命名提供方") {
                        Text("将记录「\(record.label)」真正重命名为上方填写的名称：所有引用该提供方的自定义配置里的规则集引用都会一起改名，正在使用的配置也会重新应用。不需要重新填写订阅链接。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button(isRenaming ? "重命名中…" : "重命名为「\(trimmedName)」") {
                            Task { await renameRecord() }
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                        .disabled(isRenaming || trimmedName.isEmpty || trimmedName == record.label || renameIssue != nil)
                        if let issue = renameIssue {
                            Text(issue)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                }
                Section {
                    Button(isSaving ? "保存中…" : "保存") {
                        Task { await save() }
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                    .disabled(isSaving || trimmedName.isEmpty || trimmedURL.isEmpty)
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .font(.footnote.weight(.semibold))
            .background(ConcordTheme.pageBackground)
            .navigationTitle("编辑提供方")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await ruleStore.loadProviderDetail(provider)
                detailInfo = ruleStore.providerDetail
                await loadText()
                // v0.2.247: resolve the ClashProvider record behind
                // a rule provider by its content file. The core
                // reports the provider's file path (absolute, or
                // relative to the core home); a record-backed
                // provider reads the record's downloaded content
                // file, clash-providers/<md5(id@url)>, so the
                // path ends with that suffix. Providers pointing
                // at anything else have no record to rename.
                if provider.type == "rule" {
                    linkedRecord = ClashProviderStore().providers.first { record in
                        provider.path.hasSuffix("clash-providers/\(record.fileName)")
                    }
                }
            }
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

    private var isRuleSet: Bool { provider.type == "rule" }

    /// Why the record rename to the current name cannot run
    /// (v0.2.156). Nil when the name is unchanged (the button is
    /// disabled instead) or the rename is safe.
    private var renameIssue: String? {
        guard let record = linkedRecord else { return nil }
        if trimmedName.isEmpty { return "请先输入提供方名称" }
        if trimmedName == record.label { return nil }
        return clashProviderRenameIssue(recordId: record.id, newLabel: trimmedName)
    }

    /// True record rename (v0.2.156): rename the ClashProvider
    /// record and rewrite every referencing custom profile, then
    /// re-apply the active profile when it references the
    /// record, so the running engine sees the new name (the
    /// re-apply rebuilds the provider sets fresh; no core RPC).
    /// A re-apply failure is surfaced, not swallowed (logic-audit
    /// B4, delete-flow pattern): the rename itself is already
    /// saved, only the live engine still runs the old names, so
    /// the sheet stays open with the error instead of dismissing
    /// with a false success.
    private func renameRecord() async {
        guard let record = linkedRecord else { return }
        let newName = trimmedName
        if let issue = clashProviderRenameIssue(recordId: record.id, newLabel: newName) {
            errorMessage = issue
            return
        }
        isRenaming = true
        defer { isRenaming = false }
        renameClashProviderRecord(id: record.id, newLabel: newName)
        // The record label is new now even if the live re-apply
        // below fails — refresh the section state so it shows the
        // new label and the button disables.
        linkedRecord = ClashProviderStore().provider(id: record.id)
        // Capture the re-apply failure BEFORE refresh(): a
        // successful refresh clears lastError, which would wipe
        // the failure message. The re-apply itself is a no-op
        // when nothing active references the record.
        let beforeError = profileStore.lastError
        await profileStore.reapplyActiveForRuleProviderRecord(id: record.id, label: newName)
        await ruleStore.refresh()
        if let error = profileStore.lastError, error != beforeError {
            errorMessage = "重命名已保存，但重新应用配置失败：\(error)（下次启动 VPN 时生效）"
            return
        }
        dismiss()
    }

    // MARK: - ClashProvider record rename (v0.2.247)
    //
    // v0.2.247 rewire of the deleted
    // CustomSubscriptionStore.renameClashProviderIssue /
    // renameClashProviderRecord (upstream ClashProviders.put →
    // rulesDao.renameRuleProvider). Matching is by
    // linkedClashProviderId, NOT by name — a local rename in
    // the editor may have diverged the custom profile's ref
    // name from the record label, and the record is still
    // found. Per affected custom profile: the ref(s) named by
    // the local name are renamed, RULE-SET rules are
    // rewritten, and the DNS `rule-set:` policy references
    // are rewritten (upstream renamedRuleSets). The old
    // label is healed the same way when no ref still owns it.
    // Callers validate with clashProviderRenameIssue first;
    // renameClashProviderRecord returns [] when the label is
    // unchanged or the record is gone, and the ids of the
    // custom profiles that changed otherwise.

    /// Why a ClashProvider record rename to `newLabel`
    /// cannot run. Nil = the rename is safe.
    private func clashProviderRenameIssue(recordId: UUID, newLabel: String) -> String? {
        let trimmed = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "请先输入提供方名称" }
        let clashStore = ClashProviderStore()
        guard let record = clashStore.provider(id: recordId) else { return "找不到该提供方记录" }
        guard trimmed != record.label else { return nil }
        if clashStore.providers.contains(where: { $0.id != recordId && $0.label == trimmed }) {
            return "已有同名提供方「\(trimmed)」"
        }
        for custom in CustomProfileStore.shared.profiles {
            let localNames = custom.ruleProviders
                .filter { $0.linkedClashProviderId == recordId }
                .map { $0.name }
            guard !localNames.isEmpty else { continue }
            if Set(localNames).count > 1 {
                return "自定义配置「\(custom.name)」里该提供方有两个不同的本地名称（\(localNames.joined(separator: "、"))），请先在自定义配置内统一名称再重命名"
            }
            let localName = localNames[0]
            if custom.ruleProviders.contains(where: { $0.name == trimmed && $0.name != localName }) {
                return "自定义配置「\(custom.name)」里已有规则提供方「\(trimmed)」"
            }
            // A policy-key rename must not silently overwrite
            // an existing key. Check both the local-name
            // rewrite and the old-label heal (same condition
            // as the heal in renameClashProviderRecord: only
            // when no provider still owns the old label).
            let healsOldLabel = record.label != localName
                && !custom.ruleProviders.contains(where: { $0.name == record.label })
            let oldNames = healsOldLabel ? [localName, record.label] : [localName]
            for policy in [custom.overrides.dns.nameserverPolicy, custom.overrides.dns.proxyServerNameserverPolicy].compactMap({ $0 }) {
                for key in policy.keys {
                    for old in oldNames {
                        let renamed = Self.renamedRuleSetList(key, oldName: old, newName: trimmed)
                        if renamed != key, policy[renamed] != nil {
                            return "自定义配置「\(custom.name)」的 DNS 策略里已有「\(renamed)」"
                        }
                    }
                }
            }
        }
        return nil
    }

    /// Renames a ClashProvider record's label and rewrites
    /// every custom profile linking the record. Returns the
    /// ids of the custom profiles that changed.
    @discardableResult
    private func renameClashProviderRecord(id: UUID, newLabel: String) -> [UUID] {
        let trimmed = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        // Validate first so a blocked rename is atomic — the
        // label must not move while a profile is skipped by a
        // defensive guard below.
        guard clashProviderRenameIssue(recordId: id, newLabel: trimmed) == nil else { return [] }
        let clashStore = ClashProviderStore()
        guard var record = clashStore.provider(id: id),
              !trimmed.isEmpty, trimmed != record.label else { return [] }
        // Capture the old label BEFORE the update: after a
        // local rename, DNS policy refs still carry the old
        // record label while the local name diverged — the
        // policy rewrite below must heal those refs too, not
        // just the local-name ones.
        let oldLabel = record.label
        record.label = trimmed
        clashStore.update(record)
        var affected: [UUID] = []
        for var custom in CustomProfileStore.shared.profiles {
            let localNames = custom.ruleProviders
                .filter { $0.linkedClashProviderId == id }
                .map { $0.name }
            // Defensive: the validator blocks a profile linking
            // the record under two local names (both would have
            // to become the same label) — if this ever runs
            // unvalidated, skip the profile rather than
            // half-renaming it.
            guard Set(localNames).count <= 1, let localName = localNames.first else { continue }
            // Refs named by the local name take the new label.
            for index in custom.ruleProviders.indices where custom.ruleProviders[index].name == localName {
                custom.ruleProviders[index].name = trimmed
            }
            for index in custom.rules.indices where custom.rules[index].action == .ruleSet && custom.rules[index].ruleProvider == localName {
                custom.rules[index].ruleProvider = trimmed
            }
            Self.renameRuleSetPolicyReferences(in: &custom, oldName: localName, newName: trimmed)
            // References still carrying the OLD record label —
            // left dangling by a local rename, which never
            // touched DNS policies — are healed too, but ONLY
            // when no rule provider in this profile is still
            // named the old label. A surviving provider of
            // that name owns those references; rewriting them
            // would break it, so they stay as they are — no
            // worse than before this rename. Refs are never
            // renamed by the old label (that would duplicate a
            // YAML key at build).
            if oldLabel != localName,
               !custom.ruleProviders.contains(where: { $0.name == oldLabel }) {
                for index in custom.rules.indices where custom.rules[index].action == .ruleSet && custom.rules[index].ruleProvider == oldLabel {
                    custom.rules[index].ruleProvider = trimmed
                }
                Self.renameRuleSetPolicyReferences(in: &custom, oldName: oldLabel, newName: trimmed)
            }
            CustomProfileStore.shared.updateProfile(custom)
            affected.append(custom.id)
        }
        return affected
    }

    /// Renames one name inside a `rule-set:` list key
    /// ("rule-set:a,b" → "rule-set:a,new"). Non-rule-set keys
    /// pass through unchanged.
    private static func renamedRuleSetList(_ text: String, oldName: String, newName: String) -> String {
        let lower = text.lowercased()
        guard lower.hasPrefix("rule-set:") else { return text }
        let prefix = String(text.prefix("rule-set:".count))
        let rest = String(text.dropFirst("rule-set:".count))
        let renamed = rest.split(separator: ",", omittingEmptySubsequences: false)
            .map { part -> String in
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                guard trimmed == oldName else { return String(part) }
                let leading = part.prefix(while: { $0.isWhitespace })
                let trailing = part.reversed().prefix(while: { $0.isWhitespace })
                return String(leading) + newName + String(trailing.reversed())
            }
        return prefix + renamed.joined(separator: ",")
    }

    /// Rewrites the DNS `rule-set:` policy keys of one custom
    /// profile (nameserver-policy +
    /// proxy-server-nameserver-policy).
    private static func renameRuleSetPolicyReferences(in custom: inout CustomProfile, oldName: String, newName: String) {
        if var policy = custom.overrides.dns.nameserverPolicy {
            var renamed: [String: String] = [:]
            for (key, value) in policy {
                renamed[renamedRuleSetList(key, oldName: oldName, newName: newName)] = value
            }
            policy = renamed
            custom.overrides.dns.nameserverPolicy = policy
        }
        if var policy = custom.overrides.dns.proxyServerNameserverPolicy {
            var renamed: [String: String] = [:]
            for (key, value) in policy {
                renamed[renamedRuleSetList(key, oldName: oldName, newName: newName)] = value
            }
            policy = renamed
            custom.overrides.dns.proxyServerNameserverPolicy = policy
        }
    }

    private func loadText() async {
        isLoadingText = true
        defer { isLoadingText = false }
        textLoadError = nil
        if isRuleSet {
            await ruleStore.dumpRuleSet(provider)
            if let dumped = ruleStore.dumpedRuleSetText, ruleStore.dumpedRuleSetName == provider.name {
                providerText = dumped
                originalProviderText = dumped
                return
            }
            textLoadError = ruleStore.lastError ?? "读取规则集失败"
            return
        }
        // Non-rule providers: read the file at `path` (relative to
        // the core's home directory, resolved by ConfigStore).
        guard let absolute = ConfigStore.absolutePath(relative: provider.path) else {
            textLoadError = "App Group 容器不可用，无法读取提供方文件"
            return
        }
        do {
            let text = try String(contentsOfFile: absolute, encoding: .utf8)
            providerText = text
            originalProviderText = text
        } catch {
            textLoadError = "读取提供方文件失败：\(error.localizedDescription)"
        }
    }

    private func saveText() async {
        guard let text = providerText else { return }
        isSavingText = true
        defer { isSavingText = false }
        await ruleStore.sideLoadProvider(name: provider.name, data: text)
        if ruleStore.lastError == nil {
            originalProviderText = text
            message = "已保存提供方内容「\(provider.name)」"
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func save() async {
        guard !trimmedName.isEmpty else {
            errorMessage = "请先输入提供方名称"
            return
        }
        guard let url = URL(string: trimmedURL),
              url.scheme == "http" || url.scheme == "https" else {
            errorMessage = "链接无效，请输入 http(s) 链接"
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                errorMessage = "下载失败：服务器返回异常状态"
                return
            }
            guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
                errorMessage = "下载失败：内容为空或不是文本"
                return
            }
            await ruleStore.sideLoadProvider(name: trimmedName, data: text)
            if ruleStore.lastError == nil {
                message = "已载入提供方 \(trimmedName)"
                dismiss()
            } else {
                errorMessage = ruleStore.lastError
            }
        } catch {
            errorMessage = "下载失败：\(error.localizedDescription)"
        }
    }
}
