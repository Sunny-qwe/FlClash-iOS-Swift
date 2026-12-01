import SwiftUI

// MARK: - Scripts (FlClash: lib/views/config/scripts.dart)
//
// Upstream's standalone script library, reached from Advanced
// config -> 脚本 (and from profile 扩展 -> 前往配置脚本): list,
// URL update, reorder, editor, import from scratch / URL / file.
// Each script is a row (id, label, optional source URL,
// last-update time) plus a `<id>.js` content file in the App
// Group (MitmScriptStore: registry scripts.json + files, the
// same split as upstream's database row + `<id>.js` file in
// <home>/scripts). A script is a `main(config)` transform: it
// runs against the parsed config and returns the new config
// object (ExtendConfigView script mode evaluates it with
// JavaScriptCore — the iOS equivalent of upstream's Rust
// evaluateScript).
//
// Row layout follows upstream: title (1 line, ellipsis) +
// 远程/本地 subtitle, trailing last-update time (a spinner while
// a sync is in flight). The row menu is an ellipsis button —
// the iOS idiom for upstream's long-press context menu — with
// upstream's exact items: 编辑 / 链接 / 同步 (remote only) /
// 删除. The store also keeps a content-hash copy of each script
// in the core's resources directory so MITM modules that already
// reference a standalone script keep working; that copy is
// plumbing, not page UI, and this page no longer advertises it.

struct ScriptsView: View {
    @StateObject private var scriptStore = MitmScriptStore()

    @State private var editingScript: MitmScript?
    @State private var showNewEditor = false
    @State private var showImportURLDialog = false
    @State private var importURLText = ""
    @State private var editURLScript: MitmScript?
    @State private var editURLText = ""
    @State private var deleteScript: MitmScript?
    @State private var showDeleteConfirm = false
    /// Sort mode (B-96, upstream scripts.dart canSort): the drag
    /// handles show only while sorting — no EditButton, no
    /// always-on edit mode.
    @State private var isSorting = false

    var body: some View {
        List {
            statusSection
            scriptsSection
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .contentMargins(.top, 16)
        .scrollContentBackground(.hidden)
        .listStyle(.insetGrouped)
        .background(ConcordTheme.pageBackground)
        .environment(\.editMode, .constant(isSorting ? .active : .inactive))
        .upstreamNavBar(title: "脚本")
        .toolbar {
            toolbarContent
        }
        // Upstream scripts.dart:259: editing a script pushes
        // EditorPage — a full page push, not a sheet.
        .navigationDestination(item: $editingScript) { script in
            ScriptEditorView(script: script, pushed: true)
                .environmentObject(scriptStore)
        }
        // Upstream scripts.dart:259: a new script is the same
        // EditorPage push.
        .navigationDestination(isPresented: $showNewEditor) {
            ScriptEditorView(script: nil, pushed: true)
                .environmentObject(scriptStore)
        }
        // Upstream scripts.dart:293: URL import is an input
        // dialog (dialogs.showUrlInput), not a sheet.
        .alert("通过URL导入", isPresented: $showImportURLDialog) {
            TextField("脚本链接（https://…/*.js）", text: $importURLText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) {}
            Button("导入") {
                Task { await importScriptFromURL() }
            }
        } message: {
            Text("下载后以链接的文件名命名；之后点「同步」可重新下载。")
        }
        // Upstream scripts.dart:160-175: editing a remote
        // script's URL is an input dialog; saving a new URL
        // syncs from it at once (MitmScriptStore.setURL).
        .alert("链接", isPresented: Binding(
            get: { editURLScript != nil },
            set: { if !$0 { editURLScript = nil } }
        ), presenting: editURLScript) { script in
            TextField("脚本链接（https://…/*.js）", text: $editURLText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) { editURLScript = nil }
            Button("保存") {
                let url = editURLText
                editURLScript = nil
                Task { await scriptStore.setURL(script, url: url) }
            }
        } message: { _ in
            Text("改链接后会立即从新链接重新下载。清空则只清除链接，不再同步。")
        }
        // v0.2.186: the script file is picked through
        // FileImportPresenter (v0.2.177) — SwiftUI's .fileImporter
        // orphans its coordinator here, so the pick never fires.
        // importFile is unchanged, see below.
        .alert("删除脚本", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) { deleteScript = nil }
            Button("删除", role: .destructive) {
                if let script = deleteScript {
                    deleteScript = nil
                    scriptStore.delete(script)
                }
            }
        } message: {
            Text("删除“\(deleteScript?.label ?? "")”？它的文件和核心资源副本都会删掉，已引用它的模块行会失效。")
        }
    }

    /// Operation feedback (save / sync / delete results and
    /// errors), shown inline — the store's established pattern.
    @ViewBuilder
    private var statusSection: some View {
        if scriptStore.statusMessage != nil || scriptStore.lastError != nil {
            Section {
                if let message = scriptStore.statusMessage {
                    Text(message).font(.caption2).foregroundStyle(.green)
                }
                if let error = scriptStore.lastError {
                    Text(error).font(.caption2).foregroundStyle(.red)
                }
            }
        }
    }

    /// The list, split out so the type-checker solves it on its
    /// own: the whole body as one expression timed out (v0.2.85
    /// CI runs #238–239).
    private var scriptsSection: some View {
        Section {
            ForEach(scriptStore.scripts) { script in
                ScriptRow(
                    script: script,
                    isUpdating: scriptStore.updatingIds.contains(script.id),
                    onEdit: { editingScript = script },
                    onUpdate: { Task { await scriptStore.update(script) } },
                    onEditURL: {
                        editURLText = script.url ?? ""
                        editURLScript = script
                    },
                    onDelete: {
                        deleteScript = script
                        showDeleteConfirm = true
                    }
                )
            }
            .onMove { source, destination in
                scriptStore.move(from: source, to: destination)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            // v0.2.198: tonal pill via tonal: true (painted
            // inside the label — a background on the Menu
            // container does not render in a toolbar).
            // User request, IMG_1509.
            UpstreamBarButtonMenu(systemName: "plus", label: "添加脚本", tonal: true) {
                Button {
                    showNewEditor = true
                } label: {
                    Label("从零开始", systemImage: "square.and.pencil")
                }
                Button {
                    importURLText = ""
                    showImportURLDialog = true
                } label: {
                    Label("通过URL导入", systemImage: "cloud.download")
                }
                Button {
                    FileImportPresenter.shared.present { url in
                        importFile(.success([url]))
                    }
                } label: {
                    Label("通过文件导入", systemImage: "doc.badge.plus")
                }
            }
        }
        // B-96: >1 script → sort glyph (upstream canSort,
        // scripts.dart:370-400); no EditButton text button. The +
        // menu is a Menu, so it cannot share the tonal capsule
        // (UpstreamBarButtonGroup takes plain actions only) — the +
        // menu takes its OWN tonal pill (v0.2.196) and the sort
        // button stays bare, as upstream's add IconButton does.
        if scriptStore.scripts.count > 1 {
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButton(systemName: "line.3.horizontal.decrease", label: "排序") {
                    isSorting.toggle()
                }
            }
        }
    }

    /// Imports one script from a URL (the URL-import dialog's
    /// action). Upstream scripts.dart:293-314: the label is the
    /// URL's file stem, made unique.
    private func importScriptFromURL() async {
        let urlString = importURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: urlString),
              url.scheme?.lowercased() == "https" || url.scheme?.lowercased() == "http" else {
            scriptStore.lastError = "不是有效的 http(s) 链接"
            return
        }
        do {
            let data = try await mitmDownloadValidated(from: url)
            guard let content = String(data: data, encoding: .utf8) else {
                scriptStore.lastError = "下载的内容不是 UTF-8 文本"
                return
            }
            let stem = url.lastPathComponent.isEmpty
                ? "脚本" : url.deletingPathExtension().lastPathComponent
            await scriptStore.create(
                label: scriptStore.uniqueLabel(stem),
                url: urlString, content: content)
        } catch {
            scriptStore.lastError = "下载失败：\(error.localizedDescription)"
        }
    }

    private func importFile(_ result: Result<[URL], Error>) {
        guard let url = try? result.get().first else {
            scriptStore.lastError = "未选择文件"
            return
        }
        guard url.startAccessingSecurityScopedResource() else {
            scriptStore.lastError = "无法读取该文件"
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }
        guard let data = try? Data(contentsOf: url),
              let content = String(data: data, encoding: .utf8) else {
            scriptStore.lastError = "文件不是 UTF-8 文本"
            return
        }
        let label = scriptStore.uniqueLabel(url.deletingPathExtension().lastPathComponent)
        Task { await scriptStore.create(label: label, url: nil, content: content) }
    }
}

// MARK: - One script row

private struct ScriptRow: View {
    let script: MitmScript
    let isUpdating: Bool
    let onEdit: () -> Void
    let onUpdate: () -> Void
    let onEditURL: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack {
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(script.label)
                        .font(.body)
                        .foregroundStyle(Color(.label))
                        .lineLimit(1)
                    Text(script.isRemote ? "远程" : "本地")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(UpstreamInkButtonStyle())
            Spacer()
            if isUpdating {
                ProgressView()
            } else {
                Text(ConcordRelativeTime.string(since: script.lastUpdateTime))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        // B-98: no visible ⋯ button — the row menu is long-press
        // only (upstream scripts.dart), with the same items.
        .contextMenu {
            Button {
                onEdit()
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }
            if script.isRemote {
                Button {
                    onEditURL()
                } label: {
                    Label("链接", systemImage: "link")
                }
                Button {
                    onUpdate()
                } label: {
                    Label("同步", systemImage: "arrow.clockwise")
                }
            }
            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }
}

// MARK: - Editor (new blank / edit existing)

private struct ScriptEditorView: View {
    let script: MitmScript?
    /// Upstream pushes EditorPage: when true the editor renders
    /// as a pushed page in the caller's stack (no own
    /// NavigationStack, no 取消 button); when false it is the old
    /// sheet with its own stack and 取消 button.
    let pushed: Bool

    @EnvironmentObject private var scriptStore: MitmScriptStore
    @Environment(\.dismiss) private var dismiss
    @State private var label: String
    @State private var text: String
    /// Values at load time, for the unsaved-changes guard
    /// (upstream scripts.dart _handleEditorPop).
    @State private var originalLabel = ""
    @State private var originalText = ""
    /// Empty-title save prompts for a name (upstream
    /// scripts.dart _showNameDialog).
    @State private var showNameDialog = false
    @State private var nameDialogText = ""
    @State private var nameDialogError: String?
    @State private var showUnsavedConfirm = false
    /// EditorPage top bar (B-101, upstream editor.dart:376-440):
    /// the plain-text editor's controller (undo/redo/find) plus
    /// the find bar, font size and wrap state for the ⋯ menu.
    @StateObject private var editorController = ScriptEditorController()
    @State private var showFind = false
    @State private var findText = ""
    @State private var findIndex = 0
    /// Shared press for the find prev/next pair (v0.2.218 P2-6):
    /// upstream puts both chevrons in one TonalButtonGroup, so
    /// the pair swells as one unit (UpstreamSharedPressButtonStyle).
    @State private var findBarPressed = false
    @State private var editorFontSize: CGFloat = 14
    @State private var editorWraps = true

    init(script: MitmScript?, pushed: Bool = false) {
        self.script = script
        self.pushed = pushed
        _label = State(initialValue: script?.label ?? "")
        _text = State(initialValue: "")
    }

    private var isDirty: Bool {
        label != originalLabel || text != originalText
    }

    var body: some View {
        if pushed {
            editorContent
        } else {
            NavigationStack {
                editorContent
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("取消") { dismiss() }
                                // v0.2.216: upstream's editor page
                                // (pages/editor.dart:376) has no
                                // Cancel text button — it closes via
                                // back navigation. A text action in
                                // the bar is a Scaffold `actions:`
                                // widget, which rs.1 wraps in
                                // ElasticPress (scaffold.dart:653)
                                // on top of the button's own tint,
                                // so this sheet-only Cancel gets the
                                // merged swell+tint.
                                .buttonStyle(UpstreamSwellTintButtonStyle())
                        }
                    }
            }
        }
    }

    /// The editor page itself, shared by the sheet and pushed forms.
    /// B-101 (EditorPage, editor.dart:376-440): the title is an
    /// editable field in the top bar, with a search button, a ✓
    /// save (dirty only) and a ⋯ menu (undo / redo / font size /
    /// auto-wrap). The in-body name field and save button are gone;
    /// the save logic (saveAndDismiss / save) is unchanged.
    private var editorContent: some View {
        VStack(spacing: 0) {
            if showFind {
                findBar
            }
            List {
                Section {
                    ScriptPlainEditorView(text: $text, fontSize: editorFontSize, wraps: editorWraps, controller: editorController)
                        .frame(minHeight: 420)
                    Text("脚本以 main(config) 的形式运行，返回改写后的配置。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let error = scriptStore.lastError {
                        Text(error).font(.caption2).foregroundStyle(.red)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, pushed ? 40 : 0)
            .background(ConcordTheme.pageBackground)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .background(ConcordTheme.pageBackground)
        .toolbar {
            if pushed {
                // v0.2.159: the upstream circular icon-only back
                // button (same custom-drawn "<" on a 44pt card
                // circle as UpstreamBackButton, no shadow), but
                // with this editor's unsaved-changes guard:
                // upstream _handleEditorPop asks before
                // discarding, so the plain dismiss in
                // UpstreamBackButton would lose the guard — the
                // button is restyled, not removed.
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        if isDirty {
                            showUnsavedConfirm = true
                        } else {
                            dismiss()
                        }
                    } label: {
                        // Same custom-drawn "<" as
                        // UpstreamBackButton (no shadow), with
                        // this editor's unsaved-changes guard.
                        Path { path in
                            path.move(to: CGPoint(x: 8, y: 0))
                            path.addLine(to: CGPoint(x: 0, y: 7.5))
                            path.addLine(to: CGPoint(x: 8, y: 15))
                        }
                        .stroke(Color(.label), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                        .frame(width: 8, height: 15)
                        .frame(width: 44, height: 44)
                        .background(ConcordTheme.cardBackground, in: Circle())
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                }
            }
            ToolbarItem(placement: .principal) {
                TextField("脚本名", text: $label)
                    .font(.headline)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 200)
            }
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButton(systemName: "magnifyingglass", label: "查找") {
                    showFind.toggle()
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButton(systemName: "checkmark", label: "保存") {
                    saveAndDismiss()
                }
                .disabled(!isDirty || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || scriptStore.isBusy)
            }
            ToolbarItem(placement: .topBarTrailing) {
                editorMoreMenu
            }
        }
        .confirmationDialog("保存更改？", isPresented: $showUnsavedConfirm) {
            Button("保存") {
                Task {
                    if await save() { dismiss() }
                }
            }
            Button("放弃更改", role: .destructive) { dismiss() }
            Button("取消", role: .cancel) {}
        }
        .alert("保存脚本", isPresented: $showNameDialog) {
            TextField("请输入脚本名称", text: $nameDialogText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) {}
            Button("保存") {
                confirmNameDialog()
            }
        } message: {
            Text(nameDialogError ?? "给这个脚本起个名字。")
        }
        .task {
            if let script {
                text = scriptStore.content(of: script) ?? ""
            } else {
                text = MitmScriptStore.template
            }
            originalLabel = label
            originalText = text
        }
    }

    /// The ⋯ menu (upstream editor.dart:376-440): undo / redo /
    /// font size (标准·大·特大) / auto-wrap.
    private var editorMoreMenu: some View {
        // v0.2.219 (P4 F): the raw Menu label had no press
        // feedback — UpstreamBarButtonMenu wraps it in
        // UpstreamPressEffect (swell+tint), like every other
        // top-bar ⋯ menu.
        UpstreamBarButtonMenu(systemName: "ellipsis", label: "更多") {
            Button { editorController.undo() } label: {
                Label("撤销", systemImage: "arrow.uturn.backward")
            }
            .disabled(!editorController.canUndo)
            Button { editorController.redo() } label: {
                Label("重做", systemImage: "arrow.uturn.forward")
            }
            .disabled(!editorController.canRedo)
            Menu("字号") {
                ForEach([("标准", CGFloat(14)), ("大", CGFloat(17)), ("特大", CGFloat(20))], id: \.0) { name, size in
                    Button {
                        editorFontSize = size
                    } label: {
                        HStack {
                            Text(name)
                            if editorFontSize == size {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
            Toggle("自动换行", isOn: $editorWraps)
            .toggleStyle(UpstreamToggleStyle())
        }
    }

    /// All matches of the find text (case-insensitive, literal) —
    /// the same computation as ConfigEditorView's find bar.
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
            // v0.2.218 P2-6: upstream TonalButtonGroup — the pair
            // is one press unit (SharedPress): either chevron held
            // swells + tints the pair together. The TextField and
            // the count stay outside the group, so they never scale.
            MergedPressEffect(isPressed: findBarPressed, longestSide: 44) {
                HStack(spacing: 0) {
                    Button { stepFind(by: -1) } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $findBarPressed))
                    .disabled(findMatches.isEmpty)
                    Button { stepFind(by: 1) } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $findBarPressed))
                    .disabled(findMatches.isEmpty)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func jumpToFindMatch() {
        guard !findMatches.isEmpty else { return }
        editorController.select(findMatches[findIndex])
    }

    private func stepFind(by delta: Int) {
        guard !findMatches.isEmpty else { return }
        findIndex = (findIndex + delta + findMatches.count) % findMatches.count
        jumpToFindMatch()
    }

    /// Save entry point for the 保存 button: an empty title
    /// prompts for a name first (upstream _showNameDialog);
    /// otherwise save and pop on success.
    private func saveAndDismiss() {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            nameDialogText = ""
            nameDialogError = nil
            showNameDialog = true
            return
        }
        Task {
            if await save() { dismiss() }
        }
    }

    /// The name dialog's 保存: validate like upstream
    /// _validateName (non-empty, unique) and re-prompt on
    /// failure; on success adopt the name and save.
    private func confirmNameDialog() {
        let name = nameDialogText.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            nameDialogError = "名字不能为空"
            DispatchQueue.main.async { showNameDialog = true }
            return
        }
        if scriptStore.hasLabel(name, except: script) {
            nameDialogError = "已存在同名脚本"
            DispatchQueue.main.async { showNameDialog = true }
            return
        }
        label = name
        Task {
            if await save() { dismiss() }
        }
    }

    /// Persist the editor state. For an existing script the
    /// rename goes first, then the renamed row is saved: saving
    /// the old row would undo the rename. Returns false when
    /// the store reports an error (shown inline, page stays).
    private func save() async -> Bool {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        if let script {
            if name != script.label {
                scriptStore.rename(script, label: name)
                guard scriptStore.lastError == nil,
                      let updated = scriptStore.scripts.first(where: { $0.id == script.id }) else { return false }
                await scriptStore.save(updated, content: text)
            } else {
                await scriptStore.save(script, content: text)
            }
        } else {
            await scriptStore.create(label: name, url: nil, content: text)
        }
        return scriptStore.lastError == nil
    }
}

// MARK: - Plain-text editor (EditorPage, editor.dart:376-440)

/// Carries undo/redo + find-jump for ScriptPlainEditorView through
/// the text view's own undoManager (the same shape as
/// YamlEditorController in ConfigEditorView).
private final class ScriptEditorController: ObservableObject {
    var undoHandler: (() -> Void)?
    var redoHandler: (() -> Void)?
    var selectHandler: ((NSRange) -> Void)?
    @Published var canUndo = false
    @Published var canRedo = false

    func undo() { undoHandler?() }
    func redo() { redoHandler?() }

    /// Select a range in the text view (find jumps) and scroll it
    /// into view.
    func select(_ range: NSRange) { selectHandler?(range) }
}

/// A monospace UITextView for plain text (scripts are JS, not YAML:
/// YamlEditorView's highlighting is wrong here and its font is a
/// fixed 14pt, so this file owns a plain variant). Font size and
/// auto-wrap are parameters — the ⋯ menu drives them.
private struct ScriptPlainEditorView: UIViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat
    var wraps: Bool
    var controller: ScriptEditorController

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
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
        textView.backgroundColor = UIColor(ConcordTheme.pageBackground)
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        textView.delegate = context.coordinator
        textView.text = text
        context.coordinator.lastAppliedText = text
        applyWrap(textView)
        context.coordinator.lastAppliedWraps = wraps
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
        }
        context.coordinator.refreshUndoState(textView)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        textView.backgroundColor = UIColor(ConcordTheme.pageBackground)
        if textView.font?.pointSize != fontSize {
            textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
        if context.coordinator.lastAppliedWraps != wraps {
            applyWrap(textView)
            context.coordinator.lastAppliedWraps = wraps
        }
        // External change (load): the binding moved without a user
        // edit, so replace the text and keep the caret.
        if context.coordinator.lastAppliedText != text {
            let caret = textView.selectedRange
            textView.text = text
            textView.selectedRange = caret
            context.coordinator.lastAppliedText = text
        }
    }

    private func applyWrap(_ textView: UITextView) {
        if wraps {
            textView.textContainer.widthTracksTextView = true
        } else {
            textView.textContainer.widthTracksTextView = false
            textView.textContainer.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ScriptPlainEditorView
        var lastAppliedText = ""
        var lastAppliedWraps: Bool?

        init(_ parent: ScriptPlainEditorView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            let plain = textView.text ?? ""
            lastAppliedText = plain
            parent.text = plain
            refreshUndoState(textView)
        }

        func refreshUndoState(_ textView: UITextView) {
            parent.controller.canUndo = textView.undoManager?.canUndo ?? false
            parent.controller.canRedo = textView.undoManager?.canRedo ?? false
        }
    }
}
