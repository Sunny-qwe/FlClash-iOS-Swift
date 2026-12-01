import SwiftUI

// MARK: - Config editor (Profiles -> 编辑配置)
// A full-screen YAML editor for one profile — the active profile
// by default, or any profile passed in as targetProfile (FlClash
// edit.dart _editProfileFile). Loads the profile's YAML from the
// App Group container, edits it as monospace text, and saves it
// back.
//
// Save flow, in order:
//   1. Local sanity check (non-empty UTF-8, looks like a Clash /
//      mihomo document) — always.
//   2. Core validation (config.validate) when the core is reachable
//      (live mode + VPN running): the text is written to a temporary
//      file in the App Group (the core reads it with a plain fs::read
//      in the extension process) and validated there. Any issue aborts
//      the save before the active config is touched.
//   3. When the VPN is stopped the core is unreachable: the page says
//      so, saves after the local check only, and the extension
//      validates again at the next VPN start.
//   4. A confirmation alert before the file is actually overwritten.
// Unsaved changes: the page keeps a draft in tmp (restored with a
// prompt if you leave and come back), and 放弃修改 asks first.

struct ConfigEditorView: View {
    @EnvironmentObject private var profileStore: ProfileStore
    @EnvironmentObject private var client: ConcordClient
    @EnvironmentObject private var tunnelManager: TunnelManager
    // v0.2.211: refresh the Proxies page after a save. The page
    // only re-reads ProxyStore on mount / profile change, so an
    // edit saved with the VPN off left it showing the old groups
    // until the next VPN start. ProxyStore.refresh falls back to
    // the local YAML when the core is unreachable, so this works
    // with the tunnel off too.
    @EnvironmentObject private var proxyStore: ProxyStore

    /// The profile being edited. nil = the active profile (the old
    /// behaviour). FlClash edit.dart:242-290 opens *any* profile's
    /// file in the editor; a non-active target is saved straight to
    /// its own file without touching the shared config.
    let targetProfile: Profile?

    init(targetProfile: Profile? = nil) {
        self.targetProfile = targetProfile
    }

    /// The profile actually edited: the target, or the active one.
    private var editedProfile: Profile? {
        targetProfile ?? profileStore.activeProfile
    }

    private var isTargetActive: Bool {
        guard let editedProfile else { return false }
        return editedProfile.id == profileStore.activeProfile?.id
    }

    @State private var text = ""
    @State private var originalText = ""
    @State private var isLoaded = false
    @State private var loadError: String?
    @State private var validationIssues: [ConcordIssue] = []
    @State private var message: String?
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var showSaveConfirm = false
    @State private var showDraftAlert = false
    @State private var pendingSaveNote = ""
    /// YAML editing state: the caret (for key completion) and the
    /// controller the completion row uses to insert at the caret.
    @State private var selectedRange = NSRange(location: 0, length: 0)
    @StateObject private var yamlController = YamlEditorController()
    /// Find + find-and-replace bar (FlClash editor.dart:340-341,406,
    /// 593-594 FindController).
    @State private var showFind = false
    @State private var findText = ""
    @State private var replaceText = ""
    @State private var findIndex = 0
    /// v0.2.192 (C-35, upstream editor.dart:397-440 + enum.dart:
    /// 419-422): the editor's font size (标准 16 / 大 18 /
    /// 特大 20) and line wrap, persisted in UserDefaults like
    /// the other editor prefs. Upstream stores both in the app
    /// settings (editorFontSize / editorLineWrap, config.dart:
    /// 301-302); the FlClash backup key is "editorFontSize".
    @AppStorage("ConcordiOS.editorFontSize") private var fontSizeRaw = "standard"
    @AppStorage("ConcordiOS.editorLineWrap") private var lineWrap = true

    private var editorFontSize: EditorFontSize {
        EditorFontSize(rawValue: fontSizeRaw) ?? .standard
    }
    /// Editable title (FlClash editor.dart:99-101,185 titleEditable):
    /// the profile name, edited here and saved with the file.
    @State private var editorTitle = ""

    private var isDirty: Bool {
        isLoaded && (text != originalText || editorTitle != editedProfile?.name)
    }

    /// A draft per edited profile, so drafts for different
    /// profiles never overwrite each other.
    private var draftURL: URL {
        let suffix = editedProfile.map { "-\($0.id.uuidString)" } ?? ""
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("concord-editor-draft\(suffix).yaml")
    }

    var body: some View {
        VStack(spacing: 0) {
            if let loadError {
                ContentUnavailableView("打不开配置", systemImage: "doc.text.magnifyingglass", description: Text(loadError))
            } else if !isLoaded {
                ProgressView("正在读取配置…")
                    .font(.footnote)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if showFind {
                    findBar
                }
                YamlEditorView(text: $text, selectedRange: $selectedRange, controller: yamlController, fontSize: editorFontSize.value, lineWrap: lineWrap)
                    .onChange(of: text) { _, _ in saveDraft() }
                if !completionSuggestions.isEmpty {
                    completionRow
                }
                statusArea
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // v0.2.191 P3 (upstream editor.dart:376-461): the top
            // bar holds ONLY the editable title (titleWidget =
            // _EditorTitleField, a borderless TextField), one
            // search icon (iconActions), one ✓ save
            // (confirmationAction, enabled only when dirty), and
            // the ⋯ menu (undo / redo). No white circles, no
            // header card below. The old leading 放弃修改 button
            // goes with it (upstream has no discard button;
            // discarding is still possible by leaving the page and
            // choosing 丢弃草稿 on re-entry). The old 4-circle bar
            // (v0.2.165 D) is reversed.
            ToolbarItem(placement: .principal) {
                TextField("未命名", text: $editorTitle)
                    .font(.headline)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 200)
            }
            ToolbarItem(placement: .topBarTrailing) {
                // v0.2.219 (B): bare top-bar icon — upstream
                // IconButtonData + ElasticPress (pages/editor.dart:
                // 381-386) is swell+tint; the hand-rolled Button
                // had no buttonStyle at all.
                UpstreamBarButton(systemName: "magnifyingglass", label: "查找与替换") {
                    showFind.toggle()
                }
                .disabled(!isLoaded)
                .opacity(isLoaded ? 1 : 0.4)
            }
            ToolbarItem(placement: .topBarTrailing) {
                // v0.2.219 (B): same — upstream confirmationAction
                // is an IconButton (pages/editor.dart:388-396).
                UpstreamBarButton(systemName: "checkmark", label: "保存") {
                    Task { await validateBeforeSave() }
                }
                .disabled(!isDirty || isWorking)
                .opacity(isDirty && !isWorking ? 1 : 0.4)
            }
            ToolbarItem(placement: .topBarTrailing) {
                // v0.2.219 (B): the ⋯ menu label had no
                // ButtonStyle (zero feedback); UpstreamBarButtonMenu
                // applies the merged swell+tint via
                // UpstreamPressEffect (v0.2.216 C4). Items inside
                // stay system Menu items.
                UpstreamBarButtonMenu(systemName: "ellipsis", label: "更多") {
                    Button { yamlController.undo() } label: {
                        Label("撤销", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(!yamlController.canUndo)
                    Button { yamlController.redo() } label: {
                        Label("重做", systemImage: "arrow.uturn.forward")
                    }
                    .disabled(!yamlController.canRedo)
                    // v0.2.192 (C-35, upstream editor.dart:397-440):
                    // font-size submenu + line-wrap toggle.
                    Menu("字体大小") {
                        ForEach(EditorFontSize.allCases, id: \.self) { size in
                            Button {
                                fontSizeRaw = size.rawValue
                            } label: {
                                HStack {
                                    Text(size.label)
                                    Spacer()
                                    if editorFontSize == size {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                    Toggle("自动换行", isOn: $lineWrap)
                    // v0.2.208 (auto-format, user-requested): fix
                    // the whole document's indentation in one tap.
                    // Pasting a multi-line block re-indents
                    // automatically too (Coordinator.shouldChangeTextIn).
                    Button { yamlController.format() } label: {
                        Label("自动排版", systemImage: "text.alignleft")
                    }
                    .disabled(!isLoaded)
                }
            }
        }
        .task { load() }
        .alert("保存并应用吗？", isPresented: $showSaveConfirm) {
            Button("保存") { Task { await save() } }
            Button("取消", role: .cancel) { }
        } message: {
            Text(pendingSaveNote)
        }
        .alert("恢复上次未保存的修改吗？", isPresented: $showDraftAlert) {
            Button("恢复草稿") {
                if let draft = try? String(contentsOf: draftURL, encoding: .utf8) {
                    text = draft
                    message = "已恢复上次未保存的草稿。"
                }
            }
            Button("丢弃草稿", role: .destructive) {
                try? FileManager.default.removeItem(at: draftURL)
            }
        } message: {
            Text("上次离开编辑器时还有未保存的修改。")
        }
    }

    // v0.2.191 P3: the header card is gone (upstream EditorPage
    // has no card below the top bar — body is EditorView only).
    // Its contents went with it: the title TextField (now the
    // editable title in the top bar), the 已保存/未保存 PillBadge,
    // the "正在编辑未激活的订阅" note and the "保存前会先用核心
    // 校验" note. The validation-issue list lives in statusArea
    // below and is untouched.

    private var statusArea: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isWorking {
                ProgressView("正在校验…")
                    .font(.footnote)
            }
            if !validationIssues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("校验发现 \(validationIssues.count) 个问题，未保存：")
                        .font(.footnote)
                        .fontWeight(.semibold)
                        .foregroundStyle(.red)
                    ForEach(Array(validationIssues.enumerated()), id: \.offset) { _, issue in
                        Text("· \(issue.message)")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .concordCard(padding: 12)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }

    // MARK: - Find + replace

    /// All matches of the find text (case-insensitive, literal).
    private var findMatches: [NSRange] {
        guard !findText.isEmpty else { return [] }
        var out: [NSRange] = []
        var searchFrom = text.startIndex
        while searchFrom < text.endIndex,
              let range = text.range(of: findText, options: [.caseInsensitive], range: searchFrom..<text.endIndex) {
            out.append(NSRange(range, in: text))
            searchFrom = range.upperBound
        }
        return out
    }

    private var findBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("查找", text: $findText)
                    .font(.footnote.weight(.semibold))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onChange(of: findText) { _, _ in findIndex = 0; jumpToFindMatch() }
                if !findText.isEmpty {
                    Text(findMatches.isEmpty ? "无匹配" : "\(findIndex + 1)/\(findMatches.count)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                // v0.2.219 (B): upstream find-bar controls are
                // IconButtons / FilledButtons in a TonalButtonGroup
                // (pages/editor.dart:1082-1123) — IconButton state
                // layer = tint; the group swell has no group to
                // attach to here (our bar has no tonal pill), so
                // Tint carries the feedback, as for the other bare
                // in-content icon buttons (AddedRulesView header).
                Button { stepFind(by: -1) } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(UpstreamTintButtonStyle())
                .disabled(findMatches.isEmpty)
                Button { stepFind(by: 1) } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(UpstreamTintButtonStyle())
                .disabled(findMatches.isEmpty)
            }
            HStack(spacing: 8) {
                TextField("替换为", text: $replaceText)
                    .font(.footnote.weight(.semibold))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("替换") { replaceCurrentMatch() }
                    .buttonStyle(UpstreamTintButtonStyle())
                    .disabled(findMatches.isEmpty)
                Button("全部替换") { replaceAllMatches() }
                    .buttonStyle(UpstreamTintButtonStyle())
                    .disabled(findText.isEmpty || findMatches.isEmpty)
            }
        }
        .concordCard(padding: 12)
        .padding(.vertical, 4)
        .padding(.horizontal, 16)
    }

    private func jumpToFindMatch() {
        let matches = findMatches
        guard !matches.isEmpty else { return }
        findIndex = min(max(findIndex, 0), matches.count - 1)
        yamlController.select(matches[findIndex])
    }

    private func stepFind(by delta: Int) {
        let matches = findMatches
        guard !matches.isEmpty else { return }
        findIndex = (findIndex + delta + matches.count) % matches.count
        yamlController.select(matches[findIndex])
    }

    private func replaceCurrentMatch() {
        let matches = findMatches
        guard !matches.isEmpty else { return }
        let range = matches[min(max(findIndex, 0), matches.count - 1)]
        yamlController.insert(replaceText, replacing: range)
    }

    private func replaceAllMatches() {
        guard !findText.isEmpty else { return }
        text = text.replacingOccurrences(of: findText, with: replaceText, options: [.caseInsensitive])
    }

    // MARK: - Key completion (FlClash clash_completion.dart,
    // top-level keys only — a full schema engine is out of scope)

    /// The word the caret is typing, if the caret sits at a
    /// top-level key position: an empty (or word-only) line at
    /// indent 0 with no ':' before the caret.
    private var currentKeyPrefix: (word: String, range: NSRange)? {
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length else { return nil }
        let lineRange = nsText.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let line = nsText.substring(with: lineRange)
        let caretInLine = selectedRange.location - lineRange.location
        let beforeCaret = String(line.prefix(caretInLine))
        guard !beforeCaret.contains(":") else { return nil }
        guard beforeCaret.prefix(while: { $0 == " " }).isEmpty else { return nil }
        var word = beforeCaret
        if word.hasPrefix("- ") { word = String(word.dropFirst(2)) }
        guard word.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." }) else {
            return nil
        }
        let wordStart = lineRange.location + (beforeCaret.count - word.count)
        return (word, NSRange(location: wordStart, length: word.count))
    }

    private var completionSuggestions: [String] {
        // Indented line: suggest the parent section's keys
        // (FlClash clash_schema.dart — schema-driven completion;
        // ours covers the common sections' keys, not the full
        // schema). The parent is the nearest indent-0 `key:` line
        // above the caret.
        if let nested = nestedKeyPrefix {
            let matches = (YamlClashKeys.nested[nested.parent] ?? []).filter {
                $0.hasPrefix(nested.word) && $0 != nested.word
            }
            return Array(matches.prefix(12))
        }
        guard let (word, _) = currentKeyPrefix else { return [] }
        let matches = YamlClashKeys.topLevel.filter {
            $0.hasPrefix(word) && $0 != word
        }
        return Array(matches.prefix(12))
    }

    /// (parent section, typed word) when the caret is on an
    /// indented key line under a top-level section.
    private var nestedKeyPrefix: (parent: String, word: String)? {
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length else { return nil }
        let lineRange = nsText.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let line = nsText.substring(with: lineRange)
        let caretInLine = selectedRange.location - lineRange.location
        let beforeCaret = String(line.prefix(caretInLine))
        guard beforeCaret.hasPrefix(" "), !beforeCaret.contains(":") else { return nil }
        let word = beforeCaret.trimmingCharacters(in: .whitespaces)
        guard word.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." }) else { return nil }
        // Walk up for the nearest indent-0 `key:` line.
        let lines = (text as NSString).substring(to: lineRange.location).components(separatedBy: "\n")
        for raw in lines.reversed() {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if raw.hasPrefix(" ") || raw.hasPrefix("\t") || trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            guard let colon = trimmed.firstIndex(of: ":") else { continue }
            let parent = String(trimmed[..<colon])
            if YamlClashKeys.nested[parent] != nil { return (parent, word) }
            return nil
        }
        return nil
    }

    /// Suggestion row above the keyboard: tapping a key inserts
    /// it plus ": " at the caret, replacing the typed prefix (works
    /// for top-level and nested-section keys alike).
    private var completionRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(completionSuggestions, id: \.self) { key in
                    Button(key) {
                        guard let range = completionWordRange else { return }
                        yamlController.insert("\(key): ", replacing: range)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .font(.system(.body, design: .monospaced))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .padding(.vertical, 4)
        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: ConcordTheme.cardRadius))
        .padding(.horizontal, 16)
    }

    /// The typed word's range at the caret — top-level or
    /// nested — for the completion row to replace.
    private var completionWordRange: NSRange? {
        if let (_, range) = currentKeyPrefix { return range }
        let nsText = text as NSString
        guard selectedRange.location <= nsText.length else { return nil }
        let lineRange = nsText.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let line = nsText.substring(with: lineRange)
        let caretInLine = selectedRange.location - lineRange.location
        let beforeCaret = String(line.prefix(caretInLine))
        let word = beforeCaret.trimmingCharacters(in: .whitespaces)
        guard !word.isEmpty else { return nil }
        return NSRange(location: lineRange.location + (beforeCaret.count - word.count), length: word.count)
    }

    private func load() {
        guard let profile = editedProfile else {
            loadError = "没有已激活的订阅，或者它的配置文件找不到了"
            return
        }
        editorTitle = profile.name
        let yaml: String?
        if isTargetActive || targetProfile == nil {
            yaml = profileStore.activeProfileYAML()
        } else {
            // Any profile's file: same <AppGroup>/profiles/<id>.yaml
            // layout ProfilePreviewView reads.
            let url = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID)?
                .appendingPathComponent("profiles")
                .appendingPathComponent("\(profile.id.uuidString).yaml")
            yaml = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
        guard let yaml else {
            loadError = "没有已激活的订阅，或者它的配置文件找不到了"
            return
        }
        originalText = yaml
        text = yaml
        isLoaded = true
        // A draft from a previous interrupted edit session wins a
        // prompt — it is never silently applied or discarded — unless
        // the file on disk is NEWER than the draft (FlClash
        // edit.dart:242-290: a stale draft is discarded when the
        // original was modified after it). Compare mtimes: a draft
        // older than the file is dropped silently.
        if let draft = try? String(contentsOf: draftURL, encoding: .utf8),
           draft != yaml {
            let draftDate = (try? FileManager.default.attributesOfItem(atPath: draftURL.path)[.modificationDate] as? Date) ?? .distantPast
            let fileDate = profileStore.profileFileInfo(profile)?.lastModified ?? .distantPast
            if fileDate > draftDate {
                try? FileManager.default.removeItem(at: draftURL)
            } else {
                showDraftAlert = true
            }
        }
    }

    private func saveDraft() {
        guard isLoaded else { return }
        try? text.write(to: draftURL, atomically: true, encoding: .utf8)
    }

    private func validateBeforeSave() async {
        validationIssues = []
        message = nil
        errorMessage = nil
        // 1. Local sanity check, always.
        if let problem = ProfileStore.localSanityCheckText(text) {
            errorMessage = "本地检查未通过：\(problem)"
            return
        }
        // 2. Core validation when the core is reachable.
        if client.mode == .live, tunnelManager.isRunning {
            isWorking = true
            defer { isWorking = false }
            do {
                let issues = try await profileStore.validateYAMLText(text)
                if !issues.isEmpty {
                    validationIssues = issues
                    return
                }
                pendingSaveNote = (isTargetActive || targetProfile == nil)
                    ? "核心校验通过。保存后会立即重新应用到核心（VPN 正在运行）。"
                    : "核心校验通过。保存只写该订阅自己的文件，下次切换到它时生效。"
            } catch {
                errorMessage = "核心校验失败：\(error.localizedDescription)。未保存——请稍后重试，或先停止 VPN 再用本地检查保存。"
                return
            }
        } else if client.mode == .live {
            pendingSaveNote = "VPN 未运行：只做了本地检查。保存后下次启动 VPN 时核心会再校验一次，校验失败时隧道会启动失败并报错。"
        } else {
            pendingSaveNote = "示例模式：只做了本地检查，不会发给核心。"
        }
        showSaveConfirm = true
    }

    private func save() async {
        isWorking = true
        defer { isWorking = false }
        // Editable title: a renamed profile keeps its other meta
        // (FlClash editor.dart titleEditable).
        // v0.2.156 (behaviour-audit B3): this raw-YAML editor is a
        // SECOND profile-rename path besides EditProfileView —
        // validate the rename BEFORE the meta is saved, then
        // rewrite the mapped providers + re-apply after, exactly
        // like the EditProfileView hook.
        var profileRenamed: (profile: Profile, newTitle: String)?
        if let profile = editedProfile, profile.kind == .url {
            let newTitle = editorTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !newTitle.isEmpty, newTitle != profile.name,
               let issue = CustomSubscriptionStore.renameProviderProfileIssue(
                   profileId: profile.id, oldName: profile.name, newName: newTitle,
                   otherProfileNames: profileStore.profiles.filter { $0.id != profile.id }.map { $0.name }) {
                errorMessage = issue
                return
            }
            if !newTitle.isEmpty, newTitle != profile.name {
                profileRenamed = (profile, newTitle)
            }
        }
        if let profile = editedProfile {
            let newTitle = editorTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !newTitle.isEmpty, newTitle != profile.name {
                _ = profileStore.updateProfileMeta(
                    profile, name: newTitle, urlString: profile.urlString,
                    ageSecretKey: profile.ageSecretKey, autoUpdate: profile.autoUpdate,
                    autoUpdateIntervalMinutes: profile.autoUpdateIntervalMinutes
                )
            }
        }
        let result: String
        if isTargetActive || targetProfile == nil {
            result = await profileStore.saveActiveProfileYAML(text)
            // v0.2.211: the Proxies page reads ProxyStore, which
            // only refreshes on mount / profile change — without
            // this an edit saved with the VPN off left the page
            // showing the old groups until the next VPN start.
            // refresh() falls back to the local YAML when the
            // core is unreachable, so the new groups show at once.
            await proxyStore.refresh(activeProfile: profileStore.activeProfile)
        } else if let profile = editedProfile,
                  let data = text.data(using: .utf8) {
            // A non-active profile: write its own file only (no
            // shared config copy, no live re-apply).
            await profileStore.updateProfileFile(profile, data: data)
            result = profileStore.lastError ?? "已保存，下次切换到该订阅时生效"
        } else {
            result = "配置不是有效的 UTF-8 文本"
        }
        // v0.2.156 (logic-audit B3): the rewrite + re-apply run
        // AFTER the file save, not before it. The active-branch
        // saveActiveProfileYAML writes the raw editor text (no
        // re-bake), so a rewrite before it would be clobbered by
        // the stale baked blocks in the file. Running it last
        // leaves the live config on the new names; the file's
        // stale blocks are re-baked from the store on the next
        // apply. (B4: a re-apply failure is surfaced, not
        // swallowed — the rename and the file are already saved,
        // only the live engine still runs the old names.)
        if let renamed = profileRenamed {
            let affected = CustomSubscriptionStore.renameProviderProfileReferences(
                profileId: renamed.profile.id, oldName: renamed.profile.name, newName: renamed.newTitle)
            var reapplyError: String?
            for subId in affected {
                if await profileStore.reapplyActiveForSubscription(id: subId),
                   let error = profileStore.lastError {
                    reapplyError = error
                    break
                }
            }
            if let error = reapplyError {
                errorMessage = "重命名已保存，但重新应用配置失败：\(error)（下次启动 VPN 时生效）"
                return
            }
        }
        message = result
        errorMessage = nil
        originalText = text
        try? FileManager.default.removeItem(at: draftURL)
    }
}

// MARK: - YAML highlighting + key completion
//
// TextEditor cannot colour text, so the editor is a UITextView
// (UIViewRepresentable) whose attributedText is re-built from the
// plain text on every edit, with the caret restored afterwards.
// Highlighting is line-based and deliberately small: keys, list
// dashes, comments, quoted strings and scalars. '#' inside a
// quoted string is treated as a comment start — a known
// simplification. A full schema engine (FlClash
// clash_completion.dart / clash_schema.dart) is out of scope:
// completion only offers the common top-level Clash keys when the
// caret is at a top-level key position.

/// Common top-level Clash / mihomo config keys (FlClash
/// clash_schema.dart `clashConfigSchema`).
enum YamlClashKeys {
    /// Nested keys per top-level section (FlClash clash_schema.dart
    /// subset — the common sections; not the full schema).
    static let nested: [String: [String]] = [
        "dns": ["enable", "ipv6", "listen", "enhanced-mode", "fake-ip-range",
                "fake-ip-filter", "nameserver", "fallback", "fallback-filter",
                "default-nameserver", "nameserver-policy", "proxy-server-nameserver",
                "direct-nameserver", "direct-nameserver-follow-policy",
                "use-hosts", "respect-rules", "cache-algorithm"],
        "tun": ["enable", "device", "stack", "dns-hijack", "auto-route",
                "auto-detect-interface", "mtu", "inet4-route-address",
                "inet6-route-address", "strict-route", "endpoint-independent-nat",
                "route-exclude-address", "include-interface", "exclude-interface"],
        "sniffer": ["enable", "force-dns-mapping", "parse-pure-ip", "skip-domain",
                    "override-destination", "sniff", "force-domain"],
        "sniff": ["TLS", "HTTP", "QUIC"],
        "ntp": ["enable", "server", "port", "interval", "dialer-proxy"],
        "profile": ["store-selected", "store-fake-ip"],
        "tls": ["certificate", "private-key"],
        "listeners": ["name", "type", "port", "listen", "proxy", "udp"],
        // v0.2.190 (G43): real experimental keys — the core only
        // reads `dialer-ip4p-convert` (profile.rs:602);
        // `quic-go-disable-ecn` / `quic-go-disable-gso` are
        // accepted but ignored (profile.rs:1123 test). The old
        // list named sections ("sniffer", "quic-go"), not keys.
        "experimental": ["dialer-ip4p-convert", "quic-go-disable-ecn", "quic-go-disable-gso"],
        // proxy-groups: upstream clash_schema.dart:1298-1352
        // (_proxyGroupFields + _proxyGroup's include-all-* +
        // _proxyGroupVariants). The union of all group-type variants
        // (fieldsFor(null), clash_schema.dart:132-147): when a group's
        // `type` is unknown/absent upstream offers every variant's
        // fields, so this flat per-section list does the same —
        // select's default-selected, url-test/smart's tolerance,
        // smart's policy-priority, load-balance's strategy/hash-key.
        // (CustomSubscriptionEditorView's CustomGroup already bakes
        // tolerance + policy-priority; the key names match.)
        "proxy-groups": ["name", "type", "proxies", "use", "use-position",
                         "url", "interval", "lazy", "timeout", "max-failed-times",
                         "empty-fallback", "expected-status", "filter",
                         "exclude-filter", "exclude-type", "disable-udp",
                         "hidden", "icon", "include-all",
                         "include-all-proxies", "include-all-providers",
                         "default-selected", "tolerance", "policy-priority",
                         "strategy", "hash-key"],
    ]

    static let topLevel: [String] = [
        "mixed-port", "port", "socks-port", "redir-port", "tproxy-port",
        "allow-lan", "bind-address", "lan-allowed-ips", "lan-disallowed-ips",
        "authentication", "mode", "log-level", "ipv6", "unified-delay",
        "tcp-concurrent", "find-process-mode", "global-ua",
        "keep-alive-interval", "keep-alive-idle", "disable-keep-alive",
        "interface-name", "routing-mark", "external-controller",
        "external-controller-cors", "secret", "external-ui",
        "external-ui-name", "external-ui-url", "external-doh-server",
        "profile", "geodata-mode", "geodata-loader", "geosite-matcher",
        "geo-auto-update", "geo-update-interval", "geox-url", "hosts",
        "tls", "experimental", "dns", "tun", "sniffer", "ntp",
        "listeners", "tunnels", "proxies", "proxy-groups",
        "proxy-providers", "rule-providers", "rules", "script",
    ]
}

/// Editor font sizes (v0.2.192, C-35 — upstream
/// EditorFontSize, enum.dart:419-422: standard 16 / large 18 /
/// extraLarge 20). The labels are upstream l10n (标准 / 大 /
/// 特大， editor.dart:415-417).
enum EditorFontSize: String, CaseIterable {
    case standard
    case large
    case extraLarge

    var value: CGFloat {
        switch self {
        case .standard: return 16
        case .large: return 18
        case .extraLarge: return 20
        }
    }

    var label: String {
        switch self {
        case .standard: return "标准"
        case .large: return "大"
        case .extraLarge: return "特大"
        }
    }
}

enum YamlHighlighter {
    static func highlighted(_ text: String, fontSize: CGFloat = 16) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text)
        let nsText = text as NSString
        let full = NSRange(location: 0, length: nsText.length)
        let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        result.addAttribute(.font, value: font, range: full)
        result.addAttribute(.foregroundColor, value: UIColor.label, range: full)
        guard nsText.length > 0 else { return result }

        let keyPattern = try? NSRegularExpression(pattern: #"^(\s*)(- )?([\w.\-]+)(:)"#, options: [])
        let scalarPattern = try? NSRegularExpression(pattern: #":\s*(true|false|null|~|-?\d[\w.:-]*)\s*$"#, options: [])
        let quotedPattern = try? NSRegularExpression(pattern: #"(['\"]).*?\1"#, options: [])

        nsText.enumerateSubstrings(in: full, options: [.byLines]) { _, lineRange, _, _ in
            let line = nsText.substring(with: lineRange)
            // Comment: '#' at line start, or ' #' after content.
            let commentStart: Int?
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("#") {
                commentStart = line.firstIndex(of: "#").map { line.distance(from: line.startIndex, to: $0) }
            } else if let hashRange = line.range(of: " #") {
                commentStart = line.distance(from: line.startIndex, to: hashRange.lowerBound) + 1
            } else {
                commentStart = nil
            }
            let codeEnd = commentStart ?? line.count
            if let start = commentStart {
                let range = NSRange(location: lineRange.location + start, length: lineRange.length - start)
                if range.length > 0 {
                    result.addAttribute(.foregroundColor, value: UIColor.secondaryLabel, range: range)
                }
            }
            guard codeEnd > 0 else { return }
            let codeRange = NSRange(location: lineRange.location, length: min(codeEnd, lineRange.length))
            let code = nsText.substring(with: codeRange)
            // Key + list dash.
            if let match = keyPattern?.firstMatch(in: code, options: [], range: NSRange(location: 0, length: (code as NSString).length)) {
                let keyRange = match.range(at: 3)
                if keyRange.location != NSNotFound {
                    let shifted = NSRange(location: codeRange.location + keyRange.location, length: keyRange.length)
                    result.addAttribute(.foregroundColor, value: UIColor.systemBlue, range: shifted)
                }
                let dashRange = match.range(at: 2)
                if dashRange.location != NSNotFound {
                    let shifted = NSRange(location: codeRange.location + dashRange.location, length: dashRange.length)
                    result.addAttribute(.foregroundColor, value: UIColor.systemOrange, range: shifted)
                }
            }
            // Quoted strings.
            quotedPattern?.enumerateMatches(in: code, options: [], range: NSRange(location: 0, length: (code as NSString).length)) { match, _, _ in
                guard let match else { return }
                let shifted = NSRange(location: codeRange.location + match.range.location, length: match.range.length)
                result.addAttribute(.foregroundColor, value: UIColor.systemGreen, range: shifted)
            }
            // Bare scalars (true/false/null/numbers) after a colon.
            if let match = scalarPattern?.firstMatch(in: code, options: [], range: NSRange(location: 0, length: (code as NSString).length)) {
                let valueRange = match.range(at: 1)
                if valueRange.location != NSNotFound {
                    let shifted = NSRange(location: codeRange.location + valueRange.location, length: valueRange.length)
                    result.addAttribute(.foregroundColor, value: UIColor.systemOrange, range: shifted)
                }
            }
        }
        return result
    }
}

/// Lets the SwiftUI completion row insert text at the UITextView's
/// caret; the coordinator wires the handler in makeUIView. Also
/// carries undo/redo (FlClash editor.dart:434-440 UndoRedoController)
/// through the text view's own undoManager.
final class YamlEditorController: ObservableObject {
    var insertHandler: ((NSRange, String) -> Void)?
    var undoHandler: (() -> Void)?
    var redoHandler: (() -> Void)?
    var selectHandler: ((NSRange) -> Void)?
    /// v0.2.208 (auto-format): re-indent the whole document.
    var formatHandler: (() -> Void)?
    @Published var canUndo = false
    @Published var canRedo = false

    func insert(_ text: String, replacing range: NSRange) {
        insertHandler?(range, text)
    }

    /// Select a range in the text view (find jumps) and scroll it
    /// into view.
    func select(_ range: NSRange) {
        selectHandler?(range)
    }

    func undo() { undoHandler?() }

    func redo() { redoHandler?() }

    /// Re-indent the whole document (YamlFormatter). Called from
    /// the ⋯ menu's 自动排版 item.
    func format() { formatHandler?() }
}

/// Monospace UITextView with YAML highlighting. The plain text is
/// the source of truth (bound to ConfigEditorView); the attributed
/// form is derived and never written back.
struct YamlEditorView: UIViewRepresentable {
    @Binding var text: String
    @Binding var selectedRange: NSRange
    var controller: YamlEditorController
    /// v0.2.192 (C-35): the font size (pt) and line wrap from the
    /// ⋯ menu. Defaults are upstream's (standard 16, wrap on).
    var fontSize: CGFloat = 16
    var lineWrap: Bool = true
    /// Theme changes re-invoke updateUIView so the editor background
    /// follows the page background (upstream editor.dart: the editor
    /// sits on colorScheme.surface, one surface for the whole page).
    @ObservedObject private var themeStore = ThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    /// Applies line wrap to a text view (v0.2.192, C-35): wrapping
    /// on = the container tracks the view's width; wrapping off =
    /// the container is effectively unbounded in width, so long
    /// lines extend past the edge and the view scrolls
    /// horizontally instead of wrapping.
    private static func applyWrap(_ textView: UITextView, lineWrap: Bool) {
        textView.textContainer.widthTracksTextView = lineWrap
        if !lineWrap {
            textView.textContainer.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.spellCheckingType = .no
        // Upstream editor.dart: the editor sits on
        // colorScheme.surface — one surface for the whole page, no
        // grey text box. pageBackground is the same idea here.
        textView.backgroundColor = UIColor(ConcordTheme.pageBackground)
        // v0.2.66: bottom inset clears the floating tab bar so the last YAML lines
        // are not hidden behind it on pushed pages.
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8 + ConcordTheme.pushedPageClearance, right: 8)
        textView.delegate = context.coordinator
        textView.attributedText = YamlHighlighter.highlighted(text, fontSize: fontSize)
        context.coordinator.lastAppliedText = text
        context.coordinator.lastFontSize = fontSize
        context.coordinator.lastLineWrap = lineWrap
        Self.applyWrap(textView, lineWrap: lineWrap)
        controller.insertHandler = { [weak textView] range, replacement in
            guard let textView else { return }
            context.coordinator.replace(range: range, with: replacement, in: textView)
        }
        controller.undoHandler = { [weak textView] in
            guard let textView else { return }
            textView.undoManager?.undo()
            context.coordinator.refreshUndoState(textView)
        }
        controller.redoHandler = { [weak textView] in
            guard let textView else { return }
            textView.undoManager?.redo()
            context.coordinator.refreshUndoState(textView)
        }
        controller.selectHandler = { [weak textView] range in
            guard let textView else { return }
            textView.selectedRange = range
            textView.scrollRangeToVisible(range)
            context.coordinator.refreshUndoState(textView)
        }
        controller.formatHandler = { [weak textView] in
            guard let textView else { return }
            context.coordinator.formatDocument(in: textView)
        }
        context.coordinator.refreshUndoState(textView)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        // Theme switch (accent / light-dark): re-apply the page
        // background so the editor keeps blending with the page.
        textView.backgroundColor = UIColor(ConcordTheme.pageBackground)
        // v0.2.192 (C-35): a font-size / wrap change re-highlights
        // at the new size and re-applies the wrap mode.
        if context.coordinator.lastFontSize != fontSize || context.coordinator.lastLineWrap != lineWrap {
            context.coordinator.lastFontSize = fontSize
            context.coordinator.lastLineWrap = lineWrap
            textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            Self.applyWrap(textView, lineWrap: lineWrap)
            let caret = textView.selectedRange
            textView.attributedText = YamlHighlighter.highlighted(text, fontSize: fontSize)
            textView.selectedRange = caret
            context.coordinator.lastAppliedText = text
        }
        // External change (load / discard / draft restore): the
        // binding moved without a user edit, so re-highlight.
        if context.coordinator.lastAppliedText != text {
            let caret = textView.selectedRange
            textView.attributedText = YamlHighlighter.highlighted(text, fontSize: fontSize)
            textView.selectedRange = caret
            context.coordinator.lastAppliedText = text
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: YamlEditorView
        var lastAppliedText = ""
        /// v0.2.192 (C-35): the font size / wrap last applied, so
        /// updateUIView only re-highlights when they change.
        var lastFontSize: CGFloat = 16
        var lastLineWrap = true
        private var isApplying = false
        /// v0.2.208 (auto-format): a multi-line paste just landed.
        /// The flag is set in shouldChangeTextIn; the caret is
        /// restored by line, not by searching for the pasted
        /// text — the anchor search could land on a duplicate
        /// line later in the file and jump the view to the end
        /// (v0.2.211). Typing Return (a lone "\n") and IME input
        /// are not pastes and are left alone.
        private var pendingAutoFormat = false

        init(_ parent: YamlEditorView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isApplying else { return }
            let plain = textView.text ?? ""
            lastAppliedText = plain
            parent.text = plain
            parent.selectedRange = textView.selectedRange
            refreshUndoState(textView)
            // Do not re-highlight while an IME is composing (pinyin
            // etc.): replacing the attributed text would drop the
            // marked text. The next committed edit re-highlights.
            guard textView.markedTextRange == nil else { return }
            rehighlight(textView)
            // v0.2.208 (auto-format): a multi-line paste landed;
            // re-indent the whole document so the pasted block
            // lines up with its new context. The caret is the
            // paste end (where the system left it); map it through
            // the re-indent by line so the view stays put.
            if pendingAutoFormat {
                pendingAutoFormat = false
                autoFormatAfterPaste(in: textView)
            }
        }

        /// v0.2.208 (auto-format): remember a multi-line paste so
        /// textViewDidChange can re-indent after it. Typing Return
        /// (a lone "\n") and IME input are not pastes and are left
        /// alone. Returns true so the paste proceeds normally and
        /// stays undoable; the re-indent runs right after it.
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text.contains("\n") && text.count > 1 && textView.markedTextRange == nil {
                pendingAutoFormat = true
            }
            return true
        }

        func refreshUndoState(_ textView: UITextView) {
            parent.controller.canUndo = textView.undoManager?.canUndo ?? false
            parent.controller.canRedo = textView.undoManager?.canRedo ?? false
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            parent.selectedRange = textView.selectedRange
        }

        private func rehighlight(_ textView: UITextView) {
            let caret = textView.selectedRange
            isApplying = true
            textView.attributedText = YamlHighlighter.highlighted(textView.text ?? "", fontSize: parent.fontSize)
            textView.selectedRange = caret
            isApplying = false
        }

        func replace(range: NSRange, with replacement: String, in textView: UITextView) {
            let current = textView.text ?? ""
            guard let swiftRange = Range(range, in: current) else { return }
            var newText = current
            newText.replaceSubrange(swiftRange, with: replacement)
            isApplying = true
            parent.text = newText
            lastAppliedText = newText
            textView.attributedText = YamlHighlighter.highlighted(newText, fontSize: parent.fontSize)
            let newCaret = NSRange(location: range.location + (replacement as NSString).length, length: 0)
            textView.selectedRange = newCaret
            parent.selectedRange = newCaret
            isApplying = false
        }

        /// v0.2.208 (auto-format): re-indent the whole document
        /// (⋯ menu → 自动排版). Only leading whitespace changes, so
        /// the line count is unchanged; the caret keeps its position
        /// relative to the line's content.
        func formatDocument(in textView: UITextView) {
            let current = textView.text ?? ""
            let formatted = YamlFormatter.reindent(current)
            guard formatted != current else { return }
            let caret = caretKeepingContentOffset(from: current, to: formatted, caret: textView.selectedRange.location)
            isApplying = true
            parent.text = formatted
            lastAppliedText = formatted
            textView.attributedText = YamlHighlighter.highlighted(formatted, fontSize: parent.fontSize)
            textView.selectedRange = NSRange(location: caret, length: 0)
            parent.selectedRange = textView.selectedRange
            refreshUndoState(textView)
            isApplying = false
        }

        /// v0.2.208 (auto-format): re-indent after a multi-line
        /// paste. The caret is the paste end (where the system
        /// left it after the insert); map it through the
        /// re-indent by line (same helper as ⋯ → 自动排版) so it
        /// stays at the end of the pasted block instead of
        /// jumping — the old anchor search could match a
        /// duplicate line later in the file and throw the view
        /// to the end of the document (v0.2.211).
        private func autoFormatAfterPaste(in textView: UITextView) {
            let current = textView.text ?? ""
            let formatted = YamlFormatter.reindent(current)
            guard formatted != current else { return }
            let caret = caretKeepingContentOffset(from: current, to: formatted, caret: textView.selectedRange.location)
            isApplying = true
            parent.text = formatted
            lastAppliedText = formatted
            textView.attributedText = YamlHighlighter.highlighted(formatted, fontSize: parent.fontSize)
            textView.selectedRange = NSRange(location: caret, length: 0)
            parent.selectedRange = textView.selectedRange
            textView.scrollRangeToVisible(textView.selectedRange)
            refreshUndoState(textView)
            isApplying = false
        }

        /// Map a caret offset from `oldText` to `newText` keeping its
        /// position relative to the line's content: same line index,
        /// same offset inside the line after its leading spaces.
        /// Re-indenting never adds or removes lines, so the line
        /// index is stable.
        private func caretKeepingContentOffset(from oldText: String, to newText: String, caret: Int) -> Int {
            let nsOld = oldText as NSString
            let nsNew = newText as NSString
            let clamped = min(max(caret, 0), nsOld.length)
            let lineRange = nsOld.lineRange(for: NSRange(location: clamped, length: 0))
            // Line index = number of newlines before this line.
            let before = nsOld.substring(to: lineRange.location)
            let lineIndex = before.components(separatedBy: "\n").count - 1
            let oldLine = nsOld.substring(with: lineRange)
            let oldLeading = oldLine.prefix(while: { $0 == " " }).count
            let contentOffset = max(0, clamped - lineRange.location - oldLeading)
            // Find the same line index in the new text.
            let newLines = newText.components(separatedBy: "\n")
            guard lineIndex < newLines.count else { return nsNew.length }
            var newLocation = 0
            for i in 0..<lineIndex {
                newLocation += (newLines[i] as NSString).length + 1
            }
            let newLine = newLines[lineIndex]
            let newLeading = newLine.prefix(while: { $0 == " " }).count
            let newLineLength = (newLine as NSString).length
            let newCaret = newLocation + newLeading + min(contentOffset, max(0, newLineLength - newLeading))
            return min(newCaret, nsNew.length)
        }
    }
}
