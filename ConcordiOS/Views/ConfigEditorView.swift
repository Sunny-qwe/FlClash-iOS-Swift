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
    /// 593-594 FindController; FindPanel editor.dart:1216-1227 has
    /// two toggles: match case and regex — wired here too, v0.2.219
    /// audit: literal mode is case-insensitive by default, as
    /// upstream's FindController is until match case is on).
    @State private var showFind = false
    @State private var findText = ""
    @State private var replaceText = ""
    @State private var findIndex = 0
    @State private var matchCase = false
    @State private var useRegex = false
    /// v0.2.192 (C-35, upstream editor.dart:397-440 + enum.dart:
    /// 419-422): the editor's font size (标准 16 / 大 18 /
    /// 超大 20) and line wrap, persisted in UserDefaults like
    /// the other editor prefs. Upstream stores both in the app
    /// settings (editorFontSize / editorLineWrap, config.dart:
    /// 301-302); the FlClash backup key is "editorFontSize".
    @AppStorage("ConcordiOS.editorFontSize") private var fontSizeRaw = "standard"
    @AppStorage("ConcordiOS.editorLineWrap") private var lineWrap = true
    /// v0.2.219: the ⋯ menu is a custom overlay, not a SwiftUI Menu:
    /// upstream's PopupMenu renders the font-size submenu as a second
    /// card IN FRONT of the parent menu — header "Tt 大小 ∨", divider,
    /// 标准 ✓ / 大 / 超大 with the check on the selected row's right
    /// (1000086797_12_6ily.jpg). A nested SwiftUI Menu shows no such
    /// header and dismisses the parent; the custom overlay keeps the
    /// parent visible behind the submenu, as in the shot.
    @State private var showOverflowMenu = false
    @State private var showFontSubmenu = false
    /// Shared press state for the search+save capsule (upstream
    /// TonalButtonGroup: one ElasticPress for the whole pill).
    @State private var capsulePressed = false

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
        .navigationBarBackButtonHidden(true)
        // v0.2.230: the .toolbarBackground(pageBackground) that
        // 228 added here is REMOVED. It made the bar white again:
        // SwiftUI applies a pushed view's toolbarBackground after
        // onAppear (and re-applies it on re-render), overwriting
        // the opaque UIKit appearance with a translucent one, so
        // the bar rendered pure white over the white window
        // (IMG_1575, y=142-274 = 255,255,255). The opaque
        // appearance from .applyOpaqueNavBarBackground (on appear
        // + on theme change) is the single source of truth for
        // this bar's colour — no SwiftUI override.
        .applyOpaqueNavBarBackground()
        .toolbar {
            // v0.2.219 (upstream editor.dart:376-461 + scaffold.dart):
            // the bar is a 44pt back circle + the editable title on
            // the left, the search+save TonalButtonGroup capsule
            // (88x44 — the first two actions grouped,
            // scaffold_actions.dart _maxGroupedActions = 2) and the
            // standalone ⋯ button on the right, all on the bar's
            // centreline (56pt bar, title 24pt/30 semibold).
            // iOS note: UINavigationBar's content height is 44pt,
            // not upstream's 56pt — the buttons (44pt) and the 24pt
            // title are exact; only the bar itself is 12pt shorter,
            // so the capsule's top sits at the bar's top instead of
            // 6pt below it. The centreline matches.
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 16) {
                    UpstreamBackButton()
                    TextField("未命名", text: $editorTitle)
                        .font(.system(size: 24, weight: .semibold))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: 150)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                // 12pt between the capsule and the ⋯ button:
                // upstream _searchFieldGap (scaffold_search.dart:33).
                HStack(spacing: 12) {
                    searchSaveCapsule
                    Button { showOverflowMenu.toggle() } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16))
                            .foregroundStyle(Color(.label))
                            .frame(width: 44, height: 44)
                            .background(ConcordTheme.tonalFill, in: Circle())
                            .accessibilityLabel("更多")
                    }
                    .buttonStyle(UpstreamSwellTintButtonStyle())
                }
            }
        }
        .overlay {
            if showOverflowMenu {
                overflowMenuOverlay
            }
        }
        .onDisappear {
            showOverflowMenu = false
            showFontSubmenu = false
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

    /// The search+save capsule (v0.2.219): upstream groups the first
    /// two bar actions into one TonalButtonGroup pill
    /// (scaffold_actions.dart: _maxGroupedActions = 2,
    /// _SelectionButtons / _foldBarActions) — 88x44, tonal fill, one
    /// shared press. Modelled on UpstreamBarButtonGroup
    /// (DesignSystem.swift), which cannot express the per-glyph dim
    /// upstream shows (the ✓ is grey while the text is clean,
    /// 1000086795_10_8hes.jpg) and lives in DesignSystem.swift,
    /// frozen for this task — so the capsule lives here with the same
    /// 44pt frames / 16pt glyphs / shared press. Selecting a size in
    /// the ⋯ menu changes editorFontSize (16/18/20), which
    /// YamlEditorView re-highlights at (C-35, unchanged).
    private var searchSaveCapsule: some View {
        MergedPressEffect(isPressed: capsulePressed, longestSide: 88) {
            HStack(spacing: 0) {
                Button { showFind.toggle() } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16))
                        .foregroundStyle(Color(.label))
                        .frame(width: 44, height: 44)
                        .accessibilityLabel("查找与替换")
                }
                .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $capsulePressed))
                .disabled(!isLoaded)
                .opacity(isLoaded ? 1 : 0.4)
                Button { Task { await validateBeforeSave() } } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16))
                        .foregroundStyle(Color(.label))
                        .frame(width: 44, height: 44)
                        .accessibilityLabel("保存")
                }
                .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $capsulePressed))
                .disabled(!isDirty || isWorking)
                .opacity(isDirty && !isWorking ? 1 : 0.4)
            }
            .background(ConcordTheme.tonalFill, in: Capsule())
        }
    }

    /// The ⋯ menu + font-size submenu (v0.2.219, upstream
    /// editor.dart:397-440 + 1000086796_11_892p.jpg /
    /// 1000086797_12_6ily.jpg). Parent card, in upstream order:
    /// 撤销 / 重做 (grey while unavailable) / 大小 > / 自动换行
    /// (✓ while on) / 自动排版. The font-size submenu is a second
    /// card IN FRONT of the parent (same trailing edge, 210pt wide
    /// vs the parent's 190pt), header "Tt 大小 ∨" (tap = back),
    /// hairline divider, then 标准 / 大 / 超大 with the check on the
    /// selected row's right. Rows are 48pt; cards are 20pt-radius
    /// with a popup shadow. Tapping a row runs it and closes the
    /// menu, as a Flutter PopupMenuItem does.
    private var overflowMenuOverlay: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    showFontSubmenu = false
                    showOverflowMenu = false
                }
            VStack(spacing: 0) {
                overflowMenuRow(glyph: "arrow.uturn.backward", label: "撤销", disabled: !yamlController.canUndo) {
                    yamlController.undo()
                }
                overflowMenuRow(glyph: "arrow.uturn.forward", label: "重做", disabled: !yamlController.canRedo) {
                    yamlController.redo()
                }
                Button { showFontSubmenu = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "textformat.size")
                            .font(.system(size: 16))
                            .frame(width: 20)
                        Text("大小")
                            .font(.system(size: 17))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(Color(.label))
                    .padding(.horizontal, 16)
                    .frame(height: 48)
                }
                .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 12))
                overflowMenuRow(glyph: "arrow.turn.down.right", label: "自动换行", checked: lineWrap) {
                    lineWrap.toggle()
                }
                // v0.2.208 (auto-format, user-requested): not
                // upstream — kept last, after the upstream items.
                overflowMenuRow(glyph: "text.alignleft", label: "自动排版", disabled: !isLoaded) {
                    yamlController.format()
                }
            }
            .frame(width: 190)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 16, x: 0, y: 4)
            .padding(.top, 8)
            .padding(.trailing, 16)
            .opacity(showFontSubmenu ? 0.6 : 1)
            if showFontSubmenu {
                VStack(spacing: 0) {
                    Button { showFontSubmenu = false } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "textformat.size")
                                .font(.system(size: 16))
                                .frame(width: 20)
                            Text("大小")
                                .font(.system(size: 17, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.down")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .foregroundStyle(Color(.label))
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                    }
                    .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 12))
                    Rectangle()
                        .fill(Color(.label).opacity(0.14))
                        .frame(height: 1 / UIScreen.main.scale)
                        .padding(.horizontal, 16)
                    ForEach(EditorFontSize.allCases, id: \.self) { size in
                        Button {
                            fontSizeRaw = size.rawValue
                            showFontSubmenu = false
                            showOverflowMenu = false
                        } label: {
                            HStack(spacing: 12) {
                                Text(size.label)
                                    .font(.system(size: 17))
                                Spacer()
                                if editorFontSize == size {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                            }
                            .foregroundStyle(Color(.label))
                            .padding(.horizontal, 16)
                            .frame(height: 48)
                        }
                        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 12))
                    }
                }
                .frame(width: 210)
                .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 16, x: 0, y: 4)
                // Aligned with the 大小 row: two 48pt rows down.
                .padding(.top, 104)
                .padding(.trailing, 16)
            }
        }
    }

    /// One 48pt row of the custom ⋯ menu: 16pt glyph, 17pt label,
    /// optional trailing ✓. Unavailable rows are greyed (upstream
    /// PopupMenuItem with onPressed nil, 1000086796_11_892p.jpg).
    @ViewBuilder
    private func overflowMenuRow(glyph: String, label: String, disabled: Bool = false, checked: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            action()
            showOverflowMenu = false
            showFontSubmenu = false
        } label: {
            HStack(spacing: 12) {
                Image(systemName: glyph)
                    .font(.system(size: 16))
                    .frame(width: 20)
                Text(label)
                    .font(.system(size: 17))
                Spacer()
                if checked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                }
            }
            .foregroundStyle(Color(.label))
            .padding(.horizontal, 16)
            .frame(height: 48)
        }
        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 12))
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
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

    /// All matches of the find text: regex mode (upstream
    /// FindController.isRegex) or literal mode, case-sensitive only
    /// when the match-case toggle is on.
    private var findMatches: [NSRange] {
        guard !findText.isEmpty else { return [] }
        if useRegex {
            guard let regex = try? NSRegularExpression(pattern: findText, options: matchCase ? [] : .caseInsensitive) else { return [] }
            return regex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)).map { $0.range }
        }
        var out: [NSRange] = []
        var searchFrom = text.startIndex
        let options: String.CompareOptions = matchCase ? [] : [.caseInsensitive]
        while searchFrom < text.endIndex,
              let range = text.range(of: findText, options: options, range: searchFrom..<text.endIndex) {
            out.append(NSRange(range, in: text))
            searchFrom = range.upperBound
        }
        return out
    }

    /// True while regex mode is on but the pattern does not compile.
    private var isRegexInvalid: Bool {
        useRegex && !findText.isEmpty && (try? NSRegularExpression(pattern: findText)) == nil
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
                    Text(isRegexInvalid ? "正则无效" : (findMatches.isEmpty ? "无匹配" : "\(findIndex + 1)/\(findMatches.count)"))
                        .font(.footnote)
                        .foregroundStyle(isRegexInvalid ? .red : .secondary)
                }
                // v0.2.219 audit: upstream FindPanel's two toggles
                // (editor.dart:1216-1227) — match case ("Aa") and
                // regex (".*"). Selected = accent fill, as upstream's
                // selected IconButton (primary background).
                findOptionToggle(label: "Aa", selected: matchCase, accessibilityLabel: "区分大小写") {
                    matchCase.toggle()
                }
                findOptionToggle(label: ".*", selected: useRegex, accessibilityLabel: "正则表达式") {
                    useRegex.toggle()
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
                // v0.2.219 audit: upstream FindPanel closes with Esc
                // (editor.dart:1056-1060) — iPhone has no Esc key, so
                // the bar gets an explicit × button instead.
                Button { showFind = false } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(UpstreamTintButtonStyle())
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
        .onChange(of: matchCase) { _, _ in findIndex = 0; jumpToFindMatch() }
        .onChange(of: useRegex) { _, _ in findIndex = 0; jumpToFindMatch() }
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
        if useRegex {
            guard let regex = try? NSRegularExpression(pattern: findText, options: matchCase ? [] : .caseInsensitive) else { return }
            // escapedTemplate: the replacement is literal text, not
            // a template ($1 must stay "$1").
            text = regex.stringByReplacingMatches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length), withTemplate: NSRegularExpression.escapedTemplate(for: replaceText))
        } else if matchCase {
            text = text.replacingOccurrences(of: findText, with: replaceText)
        } else {
            text = text.replacingOccurrences(of: findText, with: replaceText, options: [.caseInsensitive])
        }
    }

    /// One FindPanel option toggle (upstream _FindOptionToggle,
    /// editor.dart:1287-1326): selected = accent fill, unselected =
    /// plain. Text labels ("Aa" match case, ".*" regex) — SF Symbols
    /// has no match-case / regex glyphs.
    private func findOptionToggle(label: String, selected: Bool, accessibilityLabel: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(selected ? .white : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(selected ? ConcordTheme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(UpstreamTintButtonStyle())
        .accessibilityLabel(accessibilityLabel)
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
               let issue = renameProviderProfileIssue(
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
            let affected = renameProviderProfileReferences(
                profileId: renamed.profile.id, oldName: renamed.profile.name, newName: renamed.newTitle)
            var reapplyError: String?
            for customId in affected {
                // v0.2.247: the re-apply target is the ACTIVE
                // custom profile only — re-activating rebuilds
                // its YAML from the store (new provider name)
                // and live-applies it. A custom profile that
                // is not active needs nothing: its next
                // activation builds from the renamed refs.
                guard profileStore.activeCustomProfileID == customId,
                      let custom = CustomProfileStore.shared.profile(id: customId) else { continue }
                await profileStore.activateCustomProfile(custom)
                if let error = profileStore.lastError {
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
    // NOTE: the same two helpers exist in EditProfileView (the
    // other rename path) — kept in sync by hand; do not let
    // them drift. A shared home needs a new file + pbxproj
    // entry, which is out of this package's scope.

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
        // (CustomProfileGroup already carries tolerance +
        // policy-priority; the key names match.)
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
/// 超大， editor.dart:415-417, l10n_zh.dart extraLarge => '超大').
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
        case .extraLarge: return "超大"
        }
    }
}

/// YAML highlighting, upstream colours (v0.2.219).
///
/// Upstream renders the editor with highlight.js through CodeForge
/// (editor.dart:988-1015 `_highlightTheme`): the `atom-one-dark` /
/// `atom-one-light` palettes (re_highlight), with `attr` / `property`
/// remapped to `name`. For YAML the scopes that occur are:
///   key (`attr` → `name`)  |  plain + quoted string  |  `true` /
///   `false` / `null` (`literal`)  |  number  |  comment  |  list
///   dash (`bullet`).
/// Dark — root #abb2bf, key #e06c75, string #98c379, literal #56b6c2,
/// number #d19a66, comment #5c6370 italic, bullet #61aeee.
/// Light — root #383a42, key #e45649, string #50a14f, literal #0184bb,
/// number #986801, comment #a0a1a7 italic, bullet #4078f2.
/// Deviations, both deliberate: the editor background stays
/// ConcordTheme.pageBackground (the app-wide page surface, not
/// upstream `colorScheme.surface` / atom-one #282c34 / #fafafa), and
/// a quoted value that is all digits ('7890') takes the number
/// colour — the reference shots show it orange while other quoted
/// strings are green, which is what highlight.js's YAML grammar
/// produces. '#' inside a quoted string is treated as a comment
/// start only when the quote scan says so — a known simplification.
enum YamlHighlighter {
    private struct Palette {
        let root: UIColor
        let key: UIColor
        let string: UIColor
        let literal: UIColor
        let number: UIColor
        let comment: UIColor
        let bullet: UIColor
    }

    private static func palette(dark: Bool) -> Palette {
        if dark {
            return Palette(
                root: UIColor(red: 0xab / 255, green: 0xb2 / 255, blue: 0xbf / 255, alpha: 1),
                key: UIColor(red: 0xe0 / 255, green: 0x6c / 255, blue: 0x75 / 255, alpha: 1),
                string: UIColor(red: 0x98 / 255, green: 0xc3 / 255, blue: 0x79 / 255, alpha: 1),
                literal: UIColor(red: 0x56 / 255, green: 0xb6 / 255, blue: 0xc2 / 255, alpha: 1),
                number: UIColor(red: 0xd1 / 255, green: 0x9a / 255, blue: 0x66 / 255, alpha: 1),
                comment: UIColor(red: 0x5c / 255, green: 0x63 / 255, blue: 0x70 / 255, alpha: 1),
                bullet: UIColor(red: 0x61 / 255, green: 0xae / 255, blue: 0xee / 255, alpha: 1)
            )
        }
        return Palette(
            root: UIColor(red: 0x38 / 255, green: 0x3a / 255, blue: 0x42 / 255, alpha: 1),
            key: UIColor(red: 0xe4 / 255, green: 0x56 / 255, blue: 0x49 / 255, alpha: 1),
            string: UIColor(red: 0x50 / 255, green: 0xa1 / 255, blue: 0x4f / 255, alpha: 1),
            literal: UIColor(red: 0x01 / 255, green: 0x84 / 255, blue: 0xbb / 255, alpha: 1),
            number: UIColor(red: 0x98 / 255, green: 0x68 / 255, blue: 0x01 / 255, alpha: 1),
            comment: UIColor(red: 0xa0 / 255, green: 0xa1 / 255, blue: 0xa7 / 255, alpha: 1),
            bullet: UIColor(red: 0x40 / 255, green: 0x78 / 255, blue: 0xf2 / 255, alpha: 1)
        )
    }

    /// A quoted value that is all digits ('7890') is a number in
    /// the reference shots; any other quoted value is a string.
    private static func isQuotedNumber(_ inner: String) -> Bool {
        !inner.isEmpty && inner.allSatisfy { $0.isNumber || $0 == "." || $0 == "-" }
            && inner.contains(where: { $0.isNumber })
    }

    /// Offset of the comment '#' in a line, or nil: '#' at the line
    /// start, or ' #' after content, and never inside quotes.
    private static func commentStartOffset(in line: String) -> Int? {
        var inSingle = false
        var inDouble = false
        var previous: Character = " "
        var idx = 0
        for ch in line {
            if inSingle {
                if ch == "'" { inSingle = false }
            } else if inDouble {
                if ch == "\"" { inDouble = false }
            } else if ch == "'" {
                inSingle = true
            } else if ch == "\"" {
                inDouble = true
            } else if ch == "#" && (previous == " " || previous == "\t" || idx == 0) {
                return idx
            }
            previous = ch
            idx += 1
        }
        return nil
    }

    static func highlighted(_ text: String, fontSize: CGFloat = 16, colorScheme: ColorScheme = .light) -> NSAttributedString {
        let palette = palette(dark: colorScheme == .dark)
        let result = NSMutableAttributedString(string: text)
        let nsText = text as NSString
        let full = NSRange(location: 0, length: nsText.length)
        let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        result.addAttribute(.font, value: font, range: full)
        result.addAttribute(.foregroundColor, value: palette.root, range: full)
        guard nsText.length > 0 else { return result }
        let italicFont: UIFont = {
            let descriptor = font.fontDescriptor.withSymbolicTraits(.traitItalic) ?? font.fontDescriptor
            return UIFont(descriptor: descriptor, size: fontSize)
        }()

        let quotedPattern = try? NSRegularExpression(pattern: #"(['\"])[^\n]*?\1"#, options: [])
        // A key: `word:` at a line start, after `- `, or after `{ ` —
        // the colon must be followed by a space or end of line, so
        // `https://` and `12:30` never match.
        let keyPattern = try? NSRegularExpression(pattern: #"([\w.\-\"']+):(?=[ \t]|$)"#, options: [])
        let boolPattern = try? NSRegularExpression(pattern: #"\b(true|false|null)\b"#, options: [])
        // Dotted numbers / IPs / ports; not when followed by `/`
        // (`198.18.0.1/16` is a plain string, not a number).
        let numberPattern = try? NSRegularExpression(pattern: #"-?\b\d+(\.\d+)*(:\d+)?\b(?!/)"#, options: [])
        // A plain scalar after `:` or `- `: up to `,`, `}` or `#`.
        let scalarPattern = try? NSRegularExpression(pattern: #"(?::|-)\s*([^\s,\]}#][^,\]}#]*)"#, options: [])
        let dashPattern = try? NSRegularExpression(pattern: #"^(\s*)-(?=[ \t])"#, options: [])

        nsText.enumerateSubstrings(in: full, options: [.byLines]) { _, lineRange, _, _ in
            let line = nsText.substring(with: lineRange)
            let commentStart = commentStartOffset(in: line)
            let codeEnd = commentStart ?? line.count
            if let start = commentStart {
                let range = NSRange(location: lineRange.location + start, length: lineRange.length - start)
                if range.length > 0 {
                    result.addAttribute(.foregroundColor, value: palette.comment, range: range)
                    result.addAttribute(.font, value: italicFont, range: range)
                }
            }
            guard codeEnd > 0 else { return }
            let codeRange = NSRange(location: lineRange.location, length: min(codeEnd, lineRange.length))
            let code = nsText.substring(with: codeRange)
            let codeNSString = code as NSString
            var claimed: [NSRange] = []
            func overlapsClaimed(_ range: NSRange) -> Bool {
                claimed.contains { NSIntersectionRange($0, range).length > 0 }
            }
            func shift(_ range: NSRange) -> NSRange {
                NSRange(location: codeRange.location + range.location, length: range.length)
            }
            // List dash.
            if let match = dashPattern?.firstMatch(in: code, options: [], range: NSRange(location: 0, length: codeNSString.length)) {
                let dashRange = match.range(at: 0)
                let trimmed = (codeNSString.substring(with: dashRange) as NSString)
                    .range(of: "-", options: [])
                if trimmed.location != NSNotFound {
                    let shifted = shift(NSRange(location: dashRange.location + trimmed.location, length: 1))
                    result.addAttribute(.foregroundColor, value: palette.bullet, range: shifted)
                    claimed.append(shifted)
                }
            }
            // Quoted strings (numeric-looking ones are numbers).
            quotedPattern?.enumerateMatches(in: code, options: [], range: NSRange(location: 0, length: codeNSString.length)) { match, _, _ in
                guard let match else { return }
                let shifted = shift(match.range)
                let inner = codeNSString.substring(with: NSRange(location: match.range.location + 1, length: max(0, match.range.length - 2)))
                result.addAttribute(.foregroundColor, value: isQuotedNumber(inner) ? palette.number : palette.string, range: shifted)
                claimed.append(shifted)
            }
            // Keys.
            keyPattern?.enumerateMatches(in: code, options: [], range: NSRange(location: 0, length: codeNSString.length)) { match, _, _ in
                guard let match else { return }
                let keyRange = match.range(at: 1)
                guard keyRange.location != NSNotFound, !overlapsClaimed(shift(keyRange)) else { return }
                result.addAttribute(.foregroundColor, value: palette.key, range: shift(keyRange))
                claimed.append(shift(keyRange))
            }
            // true / false / null.
            boolPattern?.enumerateMatches(in: code, options: [], range: NSRange(location: 0, length: codeNSString.length)) { match, _, _ in
                guard let match else { return }
                guard !overlapsClaimed(shift(match.range)) else { return }
                result.addAttribute(.foregroundColor, value: palette.literal, range: shift(match.range))
                claimed.append(shift(match.range))
            }
            // Numbers.
            numberPattern?.enumerateMatches(in: code, options: [], range: NSRange(location: 0, length: codeNSString.length)) { match, _, _ in
                guard let match else { return }
                guard !overlapsClaimed(shift(match.range)) else { return }
                result.addAttribute(.foregroundColor, value: palette.number, range: shift(match.range))
                claimed.append(shift(match.range))
            }
            // Plain scalars after `:` / `- ` (rule, info, fake-ip…).
            scalarPattern?.enumerateMatches(in: code, options: [], range: NSRange(location: 0, length: codeNSString.length)) { match, _, _ in
                guard let match else { return }
                let valueRange = match.range(at: 1)
                guard valueRange.location != NSNotFound, !overlapsClaimed(shift(valueRange)) else { return }
                let token = codeNSString.substring(with: valueRange).trimmingCharacters(in: .whitespaces)
                guard !token.isEmpty,
                      !token.hasPrefix("[") && !token.hasPrefix("{"),
                      !token.hasPrefix("'") && !token.hasPrefix("\"") else { return }
                // Group 1 starts at the token's first character, so
                // the trimmed token starts at valueRange.location;
                // only trailing spaces (before EOL) are dropped.
                let trimmedRange = NSRange(location: valueRange.location, length: (token as NSString).length)
                result.addAttribute(.foregroundColor, value: palette.string, range: shift(trimmedRange))
                claimed.append(shift(trimmedRange))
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
/// v0.2.219: a line-number + fold gutter (upstream CodeForge,
/// editor.dart _lineNumberStyle 12pt + fold chevrons) is drawn in a
/// 52pt strip inside the text view, and foldable mapping blocks can
/// be collapsed. The text view shows the *display* text (full text
/// minus folded lines); the Coordinator maps edits, carets and
/// find/select ranges between display and full text.
struct YamlEditorView: UIViewRepresentable {
    /// Gutter width: numbers right-aligned ending ~36pt, fold
    /// chevron ~46pt, text at inset 60pt (reference shots).
    static let gutterWidth: CGFloat = 52
    @Binding var text: String
    @Binding var selectedRange: NSRange
    var controller: YamlEditorController
    /// v0.2.192 (C-35): the font size (pt) and line wrap from the
    /// ⋯ menu. Defaults are upstream's (standard 16, wrap on).
    var fontSize: CGFloat = 16
    var lineWrap: Bool = true
    /// Library editors match the compact video layout without changing
    /// the existing profile YAML editor's default geometry.
    var compactLayout: Bool = false
    var isEditable: Bool = true
    var effectiveGutterWidth: CGFloat { compactLayout ? 44 : Self.gutterWidth }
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
        textView.isEditable = isEditable
        // Upstream editor.dart: the editor sits on
        // colorScheme.surface — one surface for the whole page, no
        // grey text box. pageBackground is the same idea here.
        textView.backgroundColor = UIColor(compactLayout ? ConcordTheme.sheetBackground : ConcordTheme.pageBackground)
        // v0.2.66: bottom inset clears the floating tab bar so the last YAML lines
        // are not hidden behind it on pushed pages.
        // v0.2.219: left 60pt leaves room for the line-number +
        // fold gutter (52pt gutter + 8pt gap, like the reference
        // shots: numbers end ~36pt, chevron ~46pt, text ~60pt);
        // right 16pt is upstream's innerPadding (editor.dart:
        // _innerPadding right 16); lineFragmentPadding 0 so the
        // text starts exactly at the inset.
        textView.textContainerInset = compactLayout
            ? UIEdgeInsets(top: 4, left: 50, bottom: 8, right: 8)
            : UIEdgeInsets(top: 8, left: 60, bottom: 8 + ConcordTheme.pushedPageClearance, right: 16)
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = context.coordinator
        textView.attributedText = YamlHighlighter.highlighted(text, fontSize: fontSize, colorScheme: colorScheme)
        context.coordinator.lastAppliedText = text
        // v0.2.219: no folds yet, so the display text is the full
        // text; computeDisplay also seeds the identity lineMap.
        context.coordinator.displayText = context.coordinator.computeDisplay(fullText: text)
        context.coordinator.lastFontSize = fontSize
        context.coordinator.lastLineWrap = lineWrap
        context.coordinator.lastColorScheme = colorScheme
        context.coordinator.textView = textView
        Self.applyWrap(textView, lineWrap: lineWrap)
        // v0.2.219: the gutter lives inside the text view so it
        // scrolls with the text. Its height tracks the content
        // height (Coordinator.syncGutter).
        let gutter = YamlGutterView()
        gutter.coordinator = context.coordinator
        gutter.frame = CGRect(x: 0, y: 0, width: effectiveGutterWidth, height: textView.contentSize.height)
        textView.addSubview(gutter)
        context.coordinator.gutterView = gutter
        let gutterTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.gutterTapped(_:)))
        gutter.addGestureRecognizer(gutterTap)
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
            // v0.2.219: find jumps are in FULL-text coordinates;
            // Coordinator.select unfolds first, then selects.
            context.coordinator.select(range, in: textView)
        }
        controller.formatHandler = { [weak textView] in
            guard let textView else { return }
            context.coordinator.formatDocument(in: textView)
        }
        context.coordinator.refreshUndoState(textView)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.parent = self
        textView.isEditable = isEditable
        // Theme switch (accent / light-dark): re-apply the page
        // background so the editor keeps blending with the page.
        textView.backgroundColor = UIColor(compactLayout ? ConcordTheme.sheetBackground : ConcordTheme.pageBackground)
        // v0.2.219: a light/dark switch also re-highlights — the
        // atom-one palette is per-scheme.
        if context.coordinator.lastColorScheme != colorScheme {
            context.coordinator.lastColorScheme = colorScheme
            let caret = textView.selectedRange
            textView.attributedText = YamlHighlighter.highlighted(textView.text ?? "", fontSize: fontSize, colorScheme: colorScheme)
            textView.selectedRange = caret
            context.coordinator.syncGutter(in: textView)
        }
        // v0.2.192 (C-35): a font-size / wrap change re-highlights
        // at the new size and re-applies the wrap mode.
        if context.coordinator.lastFontSize != fontSize || context.coordinator.lastLineWrap != lineWrap {
            context.coordinator.lastFontSize = fontSize
            context.coordinator.lastLineWrap = lineWrap
            textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            Self.applyWrap(textView, lineWrap: lineWrap)
            let caret = textView.selectedRange
            textView.attributedText = YamlHighlighter.highlighted(textView.text ?? "", fontSize: fontSize, colorScheme: colorScheme)
            textView.selectedRange = caret
            context.coordinator.lastAppliedText = text
            context.coordinator.syncGutter(in: textView)
        }
        // External change (load / discard / draft restore): the
        // binding moved without a user edit, so re-highlight. The
        // whole document is new, so any folds are dropped — their
        // line numbers no longer mean anything.
        if context.coordinator.lastAppliedText != text {
            context.coordinator.foldedHeaders.removeAll()
            let fullCaret = context.coordinator.displayCaretToFull(textView.selectedRange, in: textView, fullText: context.coordinator.lastAppliedText)
            let display = context.coordinator.computeDisplay(fullText: text)
            context.coordinator.displayText = display
            textView.attributedText = YamlHighlighter.highlighted(display, fontSize: fontSize, colorScheme: colorScheme)
            textView.selectedRange = context.coordinator.fullCaretToDisplay(fullCaret, in: textView)
            context.coordinator.lastAppliedText = text
            context.coordinator.syncGutter(in: textView)
        } else {
            context.coordinator.syncGutter(in: textView)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: YamlEditorView
        var lastAppliedText = ""
        /// v0.2.192 (C-35): the font size / wrap last applied, so
        /// updateUIView only re-highlights when they change.
        var lastFontSize: CGFloat = 16
        var lastLineWrap = true
        /// v0.2.219: the colour scheme last highlighted with (the
        /// atom-one palette is per-scheme).
        var lastColorScheme: ColorScheme = .light
        /// v0.2.219 (folding): full-text line indexes of collapsed
        /// mapping headers. The text view shows the display text
        /// (full text minus folded lines); `lineMap` maps each
        /// display line to its full-text line.
        var foldedHeaders: Set<Int> = []
        var displayText = ""
        var lineMap: [Int] = []
        weak var textView: UITextView?
        // v0.2.219 fix (CI run 46682629038): YamlGutterView is a
        // private type, so this property must be fileprivate, not
        // internal — otherwise EmitSwiftModule fails with
        // "property must be declared fileprivate because its type
        // uses a private type".
        fileprivate weak var gutterView: YamlGutterView?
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
            // v0.2.219 (folding): the text view shows the DISPLAY
            // text (full text minus folded lines). Map the edit back
            // to full text with a line diff anchored on the unchanged
            // prefix/suffix lines, so folded blocks survive edits
            // made elsewhere in the document. The caret is mapped
            // BEFORE the conversion — the mapping changes with it.
            // fullText() also refreshes displayText/lineMap; when
            // the edit dropped a fold its hidden lines become
            // visible, so the display text is re-rendered below.
            let display = textView.text ?? ""
            let fullCaret = displayCaretToFull(textView.selectedRange, in: textView)
            let full = fullText(fromDisplay: display, oldDisplay: displayText)
            lastAppliedText = full
            parent.text = full
            parent.selectedRange = fullCaret
            refreshUndoState(textView)
            if displayText != display {
                isApplying = true
                textView.attributedText = YamlHighlighter.highlighted(displayText, fontSize: parent.fontSize, colorScheme: parent.colorScheme)
                textView.selectedRange = fullCaretToDisplay(fullCaret, in: textView)
                isApplying = false
            }
            // Do not re-highlight while an IME is composing (pinyin
            // etc.): replacing the attributed text would drop the
            // marked text. The next committed edit re-highlights.
            guard textView.markedTextRange == nil else { return }
            rehighlight(textView)
            syncGutter(in: textView)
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
            // v0.2.219: selectedRange is in FULL-text coordinates
            // (completion + find use parent.text); map the display
            // caret through the fold mapping.
            parent.selectedRange = displayCaretToFull(textView.selectedRange, in: textView)
        }

        private func rehighlight(_ textView: UITextView) {
            let caret = textView.selectedRange
            isApplying = true
            textView.attributedText = YamlHighlighter.highlighted(textView.text ?? "", fontSize: parent.fontSize, colorScheme: parent.colorScheme)
            textView.selectedRange = caret
            isApplying = false
        }

        func replace(range: NSRange, with replacement: String, in textView: UITextView) {
            // v0.2.219: completion + find ranges are in FULL-text
            // coordinates (parent.text); unfold first so display ==
            // full and the range lands where the caller meant.
            unfoldAll(in: textView)
            let current = textView.text ?? ""
            guard let swiftRange = Range(range, in: current) else { return }
            let removed = String(current[swiftRange])
            guard removed != replacement else { return }
            var newText = current
            newText.replaceSubrange(swiftRange, with: replacement)
            isApplying = true
            parent.text = newText
            lastAppliedText = newText
            displayText = computeDisplay(fullText: newText)
            textView.attributedText = YamlHighlighter.highlighted(newText, fontSize: parent.fontSize, colorScheme: parent.colorScheme)
            let newCaret = NSRange(location: range.location + (replacement as NSString).length, length: 0)
            textView.selectedRange = newCaret
            parent.selectedRange = newCaret
            isApplying = false
            let inverseRange = NSRange(location: range.location, length: (replacement as NSString).length)
            textView.undoManager?.registerUndo(withTarget: self) { [weak textView] coordinator in
                guard let textView else { return }
                coordinator.replace(range: inverseRange, with: removed, in: textView)
            }
            syncGutter(in: textView)
            refreshUndoState(textView)
        }

        /// v0.2.208 (auto-format): re-indent the whole document
        /// (⋯ menu → 自动排版). Only leading whitespace changes, so
        /// the line count is unchanged; the caret keeps its position
        /// relative to the line's content.
        func formatDocument(in textView: UITextView) {
            // v0.2.219: re-indenting works on the FULL text; unfold
            // first so no folded lines are lost.
            unfoldAll(in: textView)
            let current = textView.text ?? ""
            let formatted = YamlFormatter.reindent(current)
            guard formatted != current else { return }
            let caret = caretKeepingContentOffset(from: current, to: formatted, caret: textView.selectedRange.location)
            isApplying = true
            parent.text = formatted
            lastAppliedText = formatted
            displayText = formatted
            textView.attributedText = YamlHighlighter.highlighted(formatted, fontSize: parent.fontSize, colorScheme: parent.colorScheme)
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
            // v0.2.219: the re-indent works on the FULL text; unfold
            // first so no folded lines are lost.
            unfoldAll(in: textView)
            let current = textView.text ?? ""
            let formatted = YamlFormatter.reindent(current)
            guard formatted != current else { return }
            let caret = caretKeepingContentOffset(from: current, to: formatted, caret: textView.selectedRange.location)
            isApplying = true
            parent.text = formatted
            lastAppliedText = formatted
            displayText = formatted
            textView.attributedText = YamlHighlighter.highlighted(formatted, fontSize: parent.fontSize, colorScheme: parent.colorScheme)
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

        // MARK: - Folding (v0.2.219)

        /// Display text for a full text + the current folds; also
        /// refreshes `lineMap` (display line -> full line).
        func computeDisplay(fullText: String) -> String {
            let lines = fullText.components(separatedBy: "\n")
            var hidden = Set<Int>()
            for header in foldedHeaders {
                guard header < lines.count else { continue }
                let end = YamlFold.foldEnd(lines: lines, header: header)
                if end > header {
                    for i in (header + 1)...end { hidden.insert(i) }
                }
            }
            var out: [String] = []
            var map: [Int] = []
            for (i, line) in lines.enumerated() where !hidden.contains(i) {
                out.append(line)
                map.append(i)
            }
            lineMap = map
            return out.joined(separator: "\n")
        }

        /// Rebuild the display text from the current full text and
        /// apply it to the text view, keeping the caret (mapped
        /// through the fold mapping).
        func applyDisplayText(in textView: UITextView) {
            let fullCaret = displayCaretToFull(textView.selectedRange, in: textView)
            let display = computeDisplay(fullText: parent.text)
            displayText = display
            isApplying = true
            textView.attributedText = YamlHighlighter.highlighted(display, fontSize: parent.fontSize, colorScheme: parent.colorScheme)
            textView.selectedRange = fullCaretToDisplay(fullCaret, in: textView)
            parent.selectedRange = fullCaret
            isApplying = false
            syncGutter(in: textView)
        }

        /// Unfold everything and show the full text. Find, completion
        /// insert and re-indent all work in full-text coordinates, so
        /// they unfold first rather than mapping ranges.
        func unfoldAll(in textView: UITextView) {
            guard !foldedHeaders.isEmpty else { return }
            foldedHeaders.removeAll()
            applyDisplayText(in: textView)
        }

        /// Select a FULL-text range (find jumps): unfold first, then
        /// select and scroll it into view.
        func select(_ range: NSRange, in textView: UITextView) {
            unfoldAll(in: textView)
            textView.selectedRange = range
            textView.scrollRangeToVisible(range)
            refreshUndoState(textView)
        }

        /// Map an edited display text back to full text. A line diff
        /// anchored on the unchanged prefix/suffix display lines: the
        /// changed display span replaces the corresponding full span
        /// (folded lines inside the span go with it — deleting a
        /// folded header deletes its hidden block, like VS Code).
        /// Also refreshes displayText/lineMap from the new full text.
        func fullText(fromDisplay newDisplay: String, oldDisplay: String) -> String {
            let oldD = oldDisplay.components(separatedBy: "\n")
            let newD = newDisplay.components(separatedBy: "\n")
            let oldF = parent.text.components(separatedBy: "\n")
            var prefix = 0
            while prefix < min(oldD.count, newD.count) && oldD[prefix] == newD[prefix] { prefix += 1 }
            var suffix = 0
            while suffix < min(oldD.count - prefix, newD.count - prefix)
                    && oldD[oldD.count - 1 - suffix] == newD[newD.count - 1 - suffix] {
                suffix += 1
            }
            let newMiddle = Array(newD[prefix..<(newD.count - suffix)])
            let startFull: Int
            if prefix < lineMap.count {
                startFull = lineMap[prefix]
            } else {
                startFull = oldF.count
            }
            let lastReplacedDisplay = oldD.count - suffix - 1
            let endFull: Int
            if lastReplacedDisplay >= prefix && lastReplacedDisplay < lineMap.count {
                endFull = lineMap[lastReplacedDisplay] + 1
            } else {
                endFull = startFull
            }
            let clampedStart = min(max(startFull, 0), oldF.count)
            let clampedEnd = min(max(endFull, clampedStart), oldF.count)
            var newFull = oldF
            newFull.replaceSubrange(clampedStart..<clampedEnd, with: newMiddle)
            // Adjust folds: headers inside the replaced span are
            // dropped; headers after it shift by the line delta.
            let delta = newMiddle.count - (clampedEnd - clampedStart)
            var newFolds = Set<Int>()
            for header in foldedHeaders {
                if header < clampedStart {
                    newFolds.insert(header)
                } else if header >= clampedEnd {
                    newFolds.insert(header + delta)
                }
            }
            foldedHeaders = newFolds
            let joined = newFull.joined(separator: "\n")
            displayText = computeDisplay(fullText: joined)
            return joined
        }

        /// Map a display-text range to full-text coordinates
        /// (display line -> full line via lineMap, column kept).
        /// `fullText` is the full text the display was derived from
        /// (defaults to the current binding); updateUIView passes
        /// the OLD full text, since the binding already holds the
        /// new one when it runs.
        func displayCaretToFull(_ range: NSRange, in textView: UITextView, fullText: String? = nil) -> NSRange {
            let displayLines = (textView.text ?? "").components(separatedBy: "\n")
            let fullLines = (fullText ?? parent.text).components(separatedBy: "\n")
            guard !lineMap.isEmpty else { return range }
            var offset = range.location
            var dLine = 0
            while dLine < displayLines.count - 1 && offset > (displayLines[dLine] as NSString).length {
                offset -= (displayLines[dLine] as NSString).length + 1
                dLine += 1
            }
            let column = min(offset, (displayLines[dLine] as NSString).length)
            let fLine = dLine < lineMap.count ? lineMap[dLine] : fullLines.count - 1
            var fullOffset = 0
            for i in 0..<min(fLine, fullLines.count) { fullOffset += (fullLines[i] as NSString).length + 1 }
            let lineLength = fLine < fullLines.count ? (fullLines[fLine] as NSString).length : 0
            fullOffset += min(column, lineLength)
            var fullLength = 0
            if range.length > 0 {
                let end = displayCaretToFull(NSRange(location: range.location + range.length, length: 0), in: textView)
                fullLength = max(0, end.location - fullOffset)
            }
            return NSRange(location: fullOffset, length: fullLength)
        }

        /// Map a full-text range to display-text coordinates. A caret
        /// inside a folded block lands at the end of its header line.
        func fullCaretToDisplay(_ range: NSRange, in textView: UITextView) -> NSRange {
            let fullLines = parent.text.components(separatedBy: "\n")
            let displayLines = (textView.text ?? "").components(separatedBy: "\n")
            var offset = range.location
            var fLine = 0
            while fLine < fullLines.count - 1 && offset > (fullLines[fLine] as NSString).length {
                offset -= (fullLines[fLine] as NSString).length + 1
                fLine += 1
            }
            let column = min(offset, (fullLines[fLine] as NSString).length)
            if let dLine = lineMap.firstIndex(of: fLine) {
                var dOffset = 0
                for i in 0..<min(dLine, displayLines.count) { dOffset += (displayLines[i] as NSString).length + 1 }
                dOffset += min(column, (displayLines[dLine] as NSString).length)
                var dLength = 0
                if range.length > 0 {
                    let end = fullCaretToDisplay(NSRange(location: range.location + range.length, length: 0), in: textView)
                    dLength = max(0, end.location - dOffset)
                }
                return NSRange(location: dOffset, length: dLength)
            }
            if let header = foldedHeaders.filter({ $0 < fLine }).max(),
               let dLine = lineMap.firstIndex(of: header) {
                var dOffset = 0
                for i in 0..<min(dLine, displayLines.count) { dOffset += (displayLines[i] as NSString).length + 1 }
                dOffset += (displayLines[dLine] as NSString).length
                return NSRange(location: dOffset, length: 0)
            }
            return NSRange(location: (textView.text as NSString?)?.length ?? 0, length: 0)
        }

        /// Display line index of a character offset in the display text.
        private func displayLineIndex(at offset: Int, in textView: UITextView) -> Int {
            let display = textView.text ?? ""
            let ns = display as NSString
            let clamped = min(max(offset, 0), ns.length)
            var line = 0
            var idx = 0
            while idx < clamped {
                let found = ns.range(of: "\n", options: [], range: NSRange(location: idx, length: clamped - idx))
                guard found.location != NSNotFound else { break }
                line += 1
                idx = found.location + 1
            }
            return line
        }

        /// Resize the gutter to the content height and redraw it.
        func syncGutter(in textView: UITextView) {
            guard let gutter = gutterView else { return }
            var frame = gutter.frame
            frame.size.height = max(textView.contentSize.height, textView.bounds.height)
            gutter.frame = frame
            gutter.setNeedsDisplay()
        }

        /// Rows the gutter draws: (display line, first-fragment y,
        /// fragment height, foldable, folded). From the TextKit 2
        /// layout manager, so wrapped lines report their real first
        /// row. Drawing needs the whole document (the gutter is a
        /// full-height subview that scrolls); a tap only needs the
        /// visible rows.
        func gutterRows(in textView: UITextView, limitToVisible: Bool = false) -> [(line: Int, y: CGFloat, height: CGFloat, foldable: Bool, folded: Bool)] {
            guard let layoutManager = textView.textLayoutManager else { return [] }
            let docRange = layoutManager.documentRange
            var rows: [(line: Int, y: CGFloat, height: CGFloat, foldable: Bool, folded: Bool)] = []
            var seen = Set<Int>()
            let visibleBottom = limitToVisible ? textView.contentOffset.y + textView.bounds.height + 40 : .greatestFiniteMagnitude
            let topInset = textView.textContainerInset.top
            layoutManager.enumerateTextLayoutFragments(from: docRange.location, options: [.ensuresLayout, .ensuresExtraLineFragment]) { fragment in
                let y = topInset + fragment.layoutFragmentFrame.minY
                if y > visibleBottom { return false }
                let offset = layoutManager.offset(from: docRange.location, to: fragment.rangeInElement.location)
                let dLine = displayLineIndex(at: offset, in: textView)
                guard !seen.contains(dLine) else { return true }
                seen.insert(dLine)
                let fullLine = dLine < lineMap.count ? lineMap[dLine] : dLine
                rows.append((line: dLine, y: y, height: max(fragment.layoutFragmentFrame.height, 1), foldable: YamlFold.isFoldableHeader(fullLine: fullLine, in: parent.text), folded: foldedHeaders.contains(fullLine)))
                return true
            }
            if parent.compactLayout && (textView.text ?? "").isEmpty {
                // TextKit may not materialize the extra fragment until the
                // first keystroke. A new empty document still has line 1.
                return [(line: 0, y: topInset, height: textView.font?.lineHeight ?? 20, foldable: false, folded: false)]
            }
            return rows
        }

        /// Tap on the gutter: toggle the fold of the foldable header
        /// on the tapped row; taps elsewhere do nothing.
        @objc func gutterTapped(_ gesture: UITapGestureRecognizer) {
            guard let textView, let gutter = gutterView else { return }
            let point = gesture.location(in: gutter)
            let rows = gutterRows(in: textView, limitToVisible: true)
            guard let row = rows.last(where: { point.y >= $0.y - 4 }) else { return }
            let fullLine = row.line < lineMap.count ? lineMap[row.line] : row.line
            guard YamlFold.isFoldableHeader(fullLine: fullLine, in: parent.text) else { return }
            if foldedHeaders.contains(fullLine) {
                foldedHeaders.remove(fullLine)
            } else {
                foldedHeaders.insert(fullLine)
            }
            applyDisplayText(in: textView)
        }
    }
}

/// Fold helpers for the YAML editor (v0.2.219): a foldable header is
/// a `key:` line with an empty value whose block follows — either
/// deeper-indented lines, or `- ` items at the same indent (YAML
/// sequences may sit at the parent key's indent, as in `proxies:`).
/// The block runs until a non-blank line that is neither deeper nor
/// a same-indent `- ` item; trailing blank lines stay visible.
enum YamlFold {
    static func indent(of line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " { count += 1 }
            else if ch == "\t" { count += 2 }
            else { break }
        }
        return count
    }

    static func isFoldableHeader(fullLine: Int, in fullText: String) -> Bool {
        let lines = fullText.components(separatedBy: "\n")
        guard fullLine < lines.count else { return false }
        let trimmed = lines[fullLine].trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return false }
        // Strip a trailing comment, then require `key:` and nothing else.
        let withoutComment: String
        if let hash = trimmed.range(of: " #") {
            withoutComment = String(trimmed[..<hash.lowerBound])
        } else {
            withoutComment = trimmed
        }
        guard withoutComment.hasSuffix(":") else { return false }
        let key = String(withoutComment.dropLast())
        guard !key.isEmpty, key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." || $0 == "\"" || $0 == "'" }) else { return false }
        return foldEnd(lines: lines, header: fullLine) > fullLine
    }

    /// Last line index of the block under `header` (== header when
    /// there is no block).
    static func foldEnd(lines: [String], header: Int) -> Int {
        guard header < lines.count else { return header }
        let headerIndent = indent(of: lines[header])
        var end = header
        var i = header + 1
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                i += 1
                continue
            }
            let ind = indent(of: line)
            if ind > headerIndent || (ind == headerIndent && trimmed.hasPrefix("- ")) {
                end = i
                i += 1
            } else {
                break
            }
        }
        return end
    }
}

/// The line-number + fold gutter (v0.2.219). A subview of the
/// UITextView, so it scrolls with the text; 52pt wide, drawn from
/// the coordinator's fragment rows (12pt tabular numbers, upstream
/// editor.dart _lineNumberStyle; chevron on foldable lines; a thin
/// indent guide under expanded foldable blocks, as in the shots).
private final class YamlGutterView: UIView {
    weak var coordinator: YamlEditorView.Coordinator?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let coordinator, let textView = coordinator.textView else { return }
        let rows = coordinator.gutterRows(in: textView)
        let compactShift: CGFloat = coordinator.parent.compactLayout ? 8 : 0
        let numberFont = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        let numberColor = UIColor.secondaryLabel
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        let attrs: [NSAttributedString.Key: Any] = [.font: numberFont, .foregroundColor: numberColor, .paragraphStyle: paragraph]
        for row in rows {
            let number = "\(row.line + 1)" as NSString
            let numberRect = CGRect(x: 8 - compactShift, y: row.y + (row.height - 12) / 2, width: 26, height: 12)
            number.draw(in: numberRect, withAttributes: attrs)
            // Fold chevron: ⌄ expanded, > collapsed.
            if row.foldable {
                let center = CGPoint(x: 45 - compactShift, y: row.y + row.height / 2)
                let path = UIBezierPath()
                if row.folded {
                    path.move(to: CGPoint(x: center.x - 3, y: center.y - 5))
                    path.addLine(to: CGPoint(x: center.x + 3, y: center.y))
                    path.addLine(to: CGPoint(x: center.x - 3, y: center.y + 5))
                } else {
                    path.move(to: CGPoint(x: center.x - 5, y: center.y - 3))
                    path.addLine(to: CGPoint(x: center.x, y: center.y + 3))
                    path.addLine(to: CGPoint(x: center.x + 5, y: center.y - 3))
                }
                numberColor.setStroke()
                path.lineWidth = 2
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.stroke()
            }
        }
        // Indent guides under expanded foldable blocks.
        let guidePath = UIBezierPath()
        guidePath.lineWidth = 1 / UIScreen.main.scale
        UIColor.tertiaryLabel.setStroke()
        let fullLines = coordinator.parent.text.components(separatedBy: "\n")
        for row in rows where row.foldable && !row.folded {
            let fullLine = row.line < coordinator.lineMap.count ? coordinator.lineMap[row.line] : row.line
            let end = YamlFold.foldEnd(lines: fullLines, header: fullLine)
            var lastY: CGFloat?
            for other in rows where other.line < coordinator.lineMap.count && coordinator.lineMap[other.line] <= end && coordinator.lineMap[other.line] > fullLine {
                lastY = other.y + other.height / 2
            }
            guard let lastY else { continue }
            guidePath.move(to: CGPoint(x: 51 - compactShift, y: row.y + row.height))
            guidePath.addLine(to: CGPoint(x: 51 - compactShift, y: lastY))
        }
        guidePath.stroke()
    }
}
