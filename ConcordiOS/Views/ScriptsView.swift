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
// a sync is in flight). The row menu is long-press only (B-98,
// upstream scripts.dart), with upstream's exact items: 编辑 /
// URL / 同步 (remote only) / 删除. The store also keeps a content-hash copy of each script
// in the core's resources directory so MITM modules that already
// reference a standalone script keep working; that copy is
// plumbing, not page UI, and this page no longer advertises it.

struct ScriptsView: View {
    @StateObject private var scriptStore = MitmScriptStore()
    /// v0.2.233: the active profile, for clearing/re-applying a
    /// deleted or edited script's references (see
    /// deleteScriptAndClearReferences / refreshReferencesAfterSave).
    @EnvironmentObject private var profileStore: ProfileStore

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
    /// Empty-state entry animation phase (v0.2.233): the list loads
    /// synchronously, so the upstream sequence is a pure effect —
    /// three-shape loading indicator, then cross-fade + scale into
    /// the empty state with its decorations entering one by one.
    @State private var emptyPhase: ScriptsEmptyPhase = .loading
    /// v0.2.234 (#8): import / sync / URL-edit failures surface
    /// in an error dialog. Upstream shows a sync failure via
    /// safeRun's error banner; this codebase's equivalent for the
    /// same failure class is MitmModulesView's error alert
    /// (title + message, "确定" to dismiss). The deleted inline
    /// status area is NOT restored.
    @State private var scriptErrorTitle = "提示"
    @State private var scriptErrorMessage = ""
    @State private var showScriptErrorAlert = false

    var body: some View {
        Group {
            if scriptStore.scripts.isEmpty {
                emptyStateView
            } else {
                scriptsListView
            }
        }
        .background(ConcordTheme.pageBackground)
        .environment(\.editMode, .constant(isSorting ? .active : .inactive))
        .upstreamNavBar(title: "脚本")
        .toolbar {
            toolbarContent
        }
        // Entry animation: while the list is empty, show the
        // loading indicator briefly, then the empty state. The id
        // re-runs the sequence when the list becomes empty (e.g.
        // the last script was just deleted).
        .task(id: scriptStore.scripts.isEmpty) {
            guard scriptStore.scripts.isEmpty else { return }
            emptyPhase = .loading
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard scriptStore.scripts.isEmpty else { return }
            emptyPhase = .content
        }
        // Upstream scripts.dart:259: editing a script pushes
        // EditorPage — a full page push, not a sheet.
        .navigationDestination(item: $editingScript) { script in
            ScriptEditorView(script: script)
                .environmentObject(scriptStore)
        }
        // Upstream scripts.dart:259: a new script is the same
        // EditorPage push.
        .navigationDestination(isPresented: $showNewEditor) {
            ScriptEditorView(script: nil)
                .environmentObject(scriptStore)
        }
        // Upstream scripts.dart:293: URL import is an input
        // dialog (dialogs.showUrlInput), not a sheet.
        .alert("通过URL导入", isPresented: $showImportURLDialog) {
            TextField("脚本链接（https://…/*.js）", text: $importURLText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) { UpstreamHaptics.tap() }
            Button("导入") {
                UpstreamHaptics.tap()
                Task { await importScriptFromURL() }
            }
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
            Button("取消", role: .cancel) { UpstreamHaptics.tap(); editURLScript = nil }
            Button("保存") {
                UpstreamHaptics.tap()
                let url = editURLText
                editURLScript = nil
                Task {
                    await scriptStore.setURL(script, url: url)
                    presentStoreError(title: script.label)
                }
            }
        }
        // v0.2.186: the script file is picked through
        // FileImportPresenter (v0.2.177) — SwiftUI's .fileImporter
        // orphans its coordinator here, so the pick never fires.
        // importFile is unchanged, see below.
        .alert("提示", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) { UpstreamHaptics.tap(); deleteScript = nil }
            Button("删除", role: .destructive) {
                UpstreamHaptics.tap()
                if let script = deleteScript {
                    deleteScript = nil
                    Task { await deleteScriptAndClearReferences(script) }
                }
            }
        } message: {
            Text("确定删除当前脚本吗？")
        }
        .alert(scriptErrorTitle, isPresented: $showScriptErrorAlert) {
            Button("确定", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text(scriptErrorMessage)
        }
    }

    /// Empty state with the upstream entry animation (v0.2.233):
    /// three-shape loading indicator first, then cross-fade +
    /// scale 0.92→1.0 into the illustration + label, slightly
    /// above centre (Align(0, −0.2)). No description text, no
    /// add button — adding is only via the top-bar +.
    private var emptyStateView: some View {
        ZStack {
            if emptyPhase == .loading {
                ScriptsLoadingIndicator()
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            } else {
                scriptsEmptyContent
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .animation(.easeOut(duration: 0.25), value: emptyPhase)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var scriptsEmptyContent: some View {
        GeometryReader { geo in
            VStack(spacing: 24) {
                ScriptsEmptyIllustration(appeared: emptyPhase == .content)
                Text("暂无脚本")
                    .font(.headline)
                    .offset(y: emptyPhase == .content ? 0 : 12)
                    .opacity(emptyPhase == .content ? 1 : 0)
                    .animation(.easeOut(duration: 0.3).delay(0.1), value: emptyPhase)
            }
            .position(x: geo.size.width / 2, y: geo.size.height * 0.4)
        }
    }

    /// The list, split out so the type-checker solves it on its
    /// own: the whole body as one expression timed out (v0.2.85
    /// CI runs #238–239).
    /// v0.2.233: one continuous 24-radius card (first row top
    /// radius, last row bottom radius, 1pt dividers trailing
    /// indent 14) instead of insetGrouped (~10 radius).
    private var scriptsListView: some View {
        List {
            ForEach(Array(scriptStore.scripts.enumerated()), id: \.element.id) { index, script in
                ScriptRow(
                    script: script,
                    isFirst: index == 0,
                    isLast: index == scriptStore.scripts.count - 1,
                    isUpdating: scriptStore.updatingIds.contains(script.id),
                    onEdit: { editingScript = script },
                    onUpdate: {
                        Task {
                            await scriptStore.update(script)
                            presentStoreError(title: script.label)
                        }
                    },
                    onEditURL: {
                        editURLText = script.url ?? ""
                        editURLScript = script
                    },
                    onDelete: {
                        deleteScript = script
                        showDeleteConfirm = true
                    }
                )
                .listRowBackground(rowBackground(isFirst: index == 0, isLast: index == scriptStore.scripts.count - 1))
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
            .onMove { source, destination in
                scriptStore.move(from: source, to: destination)
            }
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .contentMargins(.top, 16)
        .scrollContentBackground(.hidden)
        .listStyle(.plain)
        .padding(.horizontal, 16)
    }

    /// The continuous-card row background: 24pt radius on the
    /// outer corners only (first row top, last row bottom).
    private func rowBackground(isFirst: Bool, isLast: Bool) -> some View {
        UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? 24 : 0,
            bottomLeadingRadius: isLast ? 24 : 0,
            bottomTrailingRadius: isLast ? 24 : 0,
            topTrailingRadius: isFirst ? 24 : 0,
            style: .continuous
        )
        .fill(ConcordTheme.cardBackground)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            // v0.2.198: tonal pill via tonal: true (painted
            // inside the label — a background on the Menu
            // container does not render in a toolbar).
            // User request, IMG_1509.
            UpstreamBarButtonMenu(systemName: "plus.circle", label: "添加脚本", whiteCircle: true) {
                Button {
                    UpstreamHaptics.tap()
                    showNewEditor = true
                } label: {
                    Label("从零开始", systemImage: "square.and.pencil")
                }
                Button {
                    UpstreamHaptics.tap()
                    importURLText = ""
                    showImportURLDialog = true
                } label: {
                    Label("通过URL导入", systemImage: "cloud.download")
                }
                Button {
                    UpstreamHaptics.tap()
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
    /// Presents the store's lastError (if any) in the error
    /// dialog and clears it, so a stale error cannot trip a later
    /// save's lastError == nil guard.
    private func presentStoreError(title: String) {
        guard let error = scriptStore.lastError else { return }
        scriptErrorTitle = title
        scriptErrorMessage = error
        scriptStore.lastError = nil
        showScriptErrorAlert = true
    }

    private func importScriptFromURL() async {
        let urlString = importURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: urlString),
              url.scheme?.lowercased() == "https" || url.scheme?.lowercased() == "http" else {
            scriptStore.lastError = "不是有效的 http(s) 链接"
            presentStoreError(title: "提示")
            return
        }
        do {
            let data = try await mitmDownloadValidated(from: url)
            guard let content = String(data: data, encoding: .utf8) else {
                scriptStore.lastError = "下载的内容不是 UTF-8 文本"
                presentStoreError(title: "提示")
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
        presentStoreError(title: "提示")
    }

    private func importFile(_ result: Result<[URL], Error>) {
        guard let url = try? result.get().first else {
            scriptStore.lastError = "未选择文件"
            presentStoreError(title: "提示")
            return
        }
        guard url.startAccessingSecurityScopedResource() else {
            scriptStore.lastError = "无法读取该文件"
            presentStoreError(title: "提示")
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }
        guard let data = try? Data(contentsOf: url),
              let content = String(data: data, encoding: .utf8) else {
            scriptStore.lastError = "文件不是 UTF-8 文本"
            presentStoreError(title: "提示")
            return
        }
        let label = scriptStore.uniqueLabel(url.deletingPathExtension().lastPathComponent)
        Task {
            await scriptStore.create(label: label, url: nil, content: content)
            presentStoreError(title: "提示")
        }
    }

    /// Profiles that reference one library script (v0.2.233):
    /// ExtendConfigStore keeps the reference per profile
    /// (settings.scriptId).
    private func referencingProfiles(scriptID: String) -> [UUID] {
        scriptReferencingProfiles(scriptID: scriptID)
    }

    /// v0.2.233: deleting a script also clears every profile's
    /// reference to it (upstream ScriptsAction.deleteScript);
    /// when the active profile referenced it, re-apply the
    /// config. The previously baked transform stays in the
    /// profile file until it is re-run — clearing only stops
    /// future applies from re-running the deleted script.
    private func deleteScriptAndClearReferences(_ script: MitmScript) async {
        scriptStore.delete(script)
        let extendStore = ExtendConfigStore()
        var touchedActive = false
        for profileID in referencingProfiles(scriptID: script.id) {
            var updated = extendStore.settings(for: profileID)
            updated.scriptId = nil
            updated.scriptText = ""
            updated.scriptEnabled = false
            extendStore.update(updated, for: profileID)
            if profileID == profileStore.activeProfile?.id { touchedActive = true }
        }
        if touchedActive {
            _ = await profileStore.reapplyActive()
        }
    }

    /// v0.2.233: after saving a script, the profiles that
    /// reference it get the new text (their stored copy is stale
    /// otherwise); when the active profile references it, re-run
    /// the script so the live config picks the edit up (upstream
    /// _applyIfInUse).
    private func refreshReferencesAfterSave(scriptID: String, content: String) async {
        let extendStore = ExtendConfigStore()
        var touchedActive = false
        for profileID in referencingProfiles(scriptID: scriptID) {
            var updated = extendStore.settings(for: profileID)
            updated.scriptText = content
            extendStore.update(updated, for: profileID)
            if profileID == profileStore.activeProfile?.id { touchedActive = true }
        }
        if touchedActive {
            _ = await extendStore.runScript(profileStore: profileStore)
        }
    }
}

/// Profiles referencing one library script (v0.2.233): the lookup
/// is shared by ScriptsView (delete) and ScriptEditorView (save).
/// Collected first — updating the store while iterating its
/// dictionary would trap.
private func scriptReferencingProfiles(scriptID: String) -> [UUID] {
    let extendStore = ExtendConfigStore()
    return extendStore.settingsByProfile.compactMap { key, settings in
        guard settings.scriptId == scriptID, let id = UUID(uuidString: key) else { return nil }
        return id
    }
}

/// Empty-state entry animation phase (v0.2.233).
private enum ScriptsEmptyPhase {
    case loading
    case content
}

/// The three-shape loading indicator (v0.2.233, upstream
/// ActivityIndicator.page): circle / gear / rounded square, each
/// jumping 30pt on a 1200ms loop, staggered 1/6, with a 44×6 bar
/// under each (primary 40%). The whole indicator scales in over
/// 240ms.
private struct ScriptsLoadingIndicator: View {
    @State private var bounce = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 18) {
            ForEach(0..<3) { index in
                VStack(spacing: 8) {
                    shape(for: index)
                        .offset(y: bounce ? -14 : 0)
                        .animation(
                            .timingCurve(0.3, 0, 0.3, 1, duration: 1.2).repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.2),
                            value: bounce
                        )
                    RoundedRectangle(cornerRadius: 2)
                        .fill(ConcordTheme.accent.opacity(0.4))
                        .frame(width: 26, height: 4)
                }
            }
        }
        .frame(width: 132, height: 76)
        .scaleEffect(bounce ? 1 : 0.82)
        .animation(.timingCurve(0.3, 0, 0.3, 1, duration: 0.24), value: bounce)
        .onAppear { bounce = true }
    }

    @ViewBuilder
    private func shape(for index: Int) -> some View {
        switch index {
        case 0:
            Circle()
                .fill(ConcordTheme.accent)
                .frame(width: 27, height: 27)
        case 1:
            Cookie12Shape()
                .fill(ConcordTheme.accent)
                .frame(width: 30, height: 30)
        default:
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(ConcordTheme.accent)
                .frame(width: 27, height: 27)
        }
    }
}

/// The empty-state illustration: a soft-blue irregular blob with a
/// blue code glyph and four small decorations around it.
private struct ScriptsEmptyIllustration: View {
    var appeared: Bool

    var body: some View {
        ZStack {
            ScriptsEmptyBlob()
                .fill(ConcordTheme.accent.opacity(0.16))
                .frame(width: 124, height: 124)
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(ConcordTheme.accent)
            decoration(
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(ConcordTheme.accent.opacity(0.48))
                    .frame(width: 5, height: 17)
                    .rotationEffect(.degrees(-10)),
                offset: CGPoint(x: -76, y: -34), delay: 0.15)
            decoration(
                Circle().stroke(ConcordTheme.accent, lineWidth: 4).frame(width: 18, height: 18),
                offset: CGPoint(x: -61, y: 64), delay: 0.3)
            decoration(
                Circle().fill(ConcordTheme.accent).frame(width: 10, height: 10),
                offset: CGPoint(x: 68, y: -58), delay: 0.45)
            decoration(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(ConcordTheme.accent.opacity(0.48))
                    .frame(width: 11, height: 11)
                    .rotationEffect(.degrees(18)),
                offset: CGPoint(x: 79, y: -20), delay: 0.6)
        }
        .frame(width: 190, height: 190)
    }

    private func decoration<V: View>(_ content: V, offset: CGPoint, delay: Double) -> some View {
        content
            .foregroundStyle(ConcordTheme.accent)
            .offset(x: offset.x, y: offset.y)
            .opacity(appeared ? 1 : 0)
            .scaleEffect(appeared ? 1 : 0.5)
            .animation(.easeOut(duration: 0.3).delay(delay), value: appeared)
    }
}

/// A subtly asymmetric, softly rounded blue blob instead of a card or square.
private struct ScriptsEmptyBlob: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: w * 0.48, y: h * 0.01))
        path.addCurve(to: CGPoint(x: w * 0.82, y: h * 0.13), control1: CGPoint(x: w * 0.67, y: -h * 0.02), control2: CGPoint(x: w * 0.79, y: h * 0.04))
        path.addCurve(to: CGPoint(x: w * 0.99, y: h * 0.48), control1: CGPoint(x: w * 0.91, y: h * 0.20), control2: CGPoint(x: w * 1.02, y: h * 0.34))
        path.addCurve(to: CGPoint(x: w * 0.83, y: h * 0.84), control1: CGPoint(x: w * 0.98, y: h * 0.67), control2: CGPoint(x: w * 0.94, y: h * 0.78))
        path.addCurve(to: CGPoint(x: w * 0.48, y: h * 0.99), control1: CGPoint(x: w * 0.72, y: h * 0.94), control2: CGPoint(x: w * 0.62, y: h * 1.02))
        path.addCurve(to: CGPoint(x: w * 0.14, y: h * 0.84), control1: CGPoint(x: w * 0.33, y: h * 0.98), control2: CGPoint(x: w * 0.22, y: h * 0.94))
        path.addCurve(to: CGPoint(x: w * 0.01, y: h * 0.49), control1: CGPoint(x: w * 0.05, y: h * 0.74), control2: CGPoint(x: -w * 0.01, y: h * 0.61))
        path.addCurve(to: CGPoint(x: w * 0.16, y: h * 0.15), control1: CGPoint(x: w * 0.02, y: h * 0.35), control2: CGPoint(x: w * 0.07, y: h * 0.22))
        path.addCurve(to: CGPoint(x: w * 0.48, y: h * 0.01), control1: CGPoint(x: w * 0.29, y: h * 0.05), control2: CGPoint(x: w * 0.39, y: h * 0.01))
        path.closeSubpath()
        return path
    }
}

// MARK: - One script row

private struct ScriptRow: View {
    let script: MitmScript
    /// v0.2.233: position in the continuous card (first row top
    /// radius, last row bottom radius + no divider after it).
    let isFirst: Bool
    let isLast: Bool
    let isUpdating: Bool
    let onEdit: () -> Void
    let onUpdate: () -> Void
    let onEditURL: () -> Void
    let onDelete: () -> Void

    var body: some View {
        // v0.2.233: while a sync is in flight the long-press menu
        // is disabled (upstream scripts.dart:141-144 — the menu is
        // null while updating).
        Group {
            if isUpdating {
                rowContent
            } else {
                rowContent.contextMenu {
                    Button {
                        UpstreamHaptics.tap()
                        onEdit()
                    } label: {
                        Label("编辑", systemImage: "square.and.pencil")
                    }
                    if script.isRemote {
                        Button {
                            UpstreamHaptics.tap()
                            onEditURL()
                        } label: {
                            // v0.2.233: "链接" → "URL" (upstream
                            // menu item name).
                            Label("URL", systemImage: "link")
                        }
                        Button {
                            UpstreamHaptics.tap()
                            onUpdate()
                        } label: {
                            Label("同步", systemImage: "arrow.clockwise")
                        }
                    }
                    Button(role: .destructive) {
                        UpstreamHaptics.tap()
                        onDelete()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
            }
        }
    }

    private var rowContent: some View {
        VStack(spacing: 0) {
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
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 62)
            // B-98: no visible ⋯ button — the row menu is long-press
            // only (upstream scripts.dart), with the same items.
            if !isLast {
                UpstreamDivider(leading: 16, trailing: 14)
            }
        }
    }
}

// MARK: - Editor (new blank / edit existing)

private struct ScriptEditorView: View {
    let script: MitmScript?

    @EnvironmentObject private var scriptStore: MitmScriptStore
    @EnvironmentObject private var profileStore: ProfileStore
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
    /// v0.2.234 (#8): a failed save keeps the editor open AND shows
    /// the failure in a dialog (upstream _handleEditorSave shows
    /// an alert for a duplicate name; other save failures surface
    /// the same way).
    @State private var saveErrorMessage = ""
    @State private var showSaveErrorAlert = false
    @State private var nameDialogText = ""
    @State private var nameDialogError: String?
    @State private var showUnsavedConfirm = false
    /// EditorPage top bar (B-101, upstream editor.dart:376-440):
    /// the plain-text editor's controller (undo/redo/find) plus
    /// the find bar, font size and wrap state for the ⋯ menu.
    @StateObject private var editorController = ScriptEditorController()
    @State private var showFind = false
    @FocusState private var findFieldFocused: Bool
    @State private var findText = ""
    @State private var findIndex = 0
    /// Find options (v0.2.233): case-sensitive, regex, replace
    /// mode + replace text — upstream editor.dart FindPanel.
    @State private var matchCase = false
    @State private var useRegex = false
    @State private var replaceMode = false
    @State private var replaceText = ""
    /// Shared press for the find prev/next pair (v0.2.218 P2-6):
    /// upstream puts both chevrons in one TonalButtonGroup, so
    /// the pair swells as one unit (UpstreamSharedPressButtonStyle).
    @State private var findBarPressed = false
    /// Editor font size + line wrap (v0.2.233): the GLOBAL
    /// persisted editor settings, shared with the YAML editor
    /// (ConfigEditorView — same AppStorage keys, same
    /// EditorFontSize 16/18/20). Was per-editor @State
    /// (14/17/20), lost on every open.
    @AppStorage("ConcordiOS.editorFontSize") private var fontSizeRaw = "standard"
    @AppStorage("ConcordiOS.editorLineWrap") private var editorWraps = true

    private var editorFontSize: EditorFontSize {
        EditorFontSize(rawValue: fontSizeRaw) ?? .standard
    }

    init(script: MitmScript?) {
        self.script = script
        _label = State(initialValue: script?.label ?? "")
        _text = State(initialValue: "")
    }

    private var canSave: Bool {
        isDirty && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !scriptStore.isBusy
    }

    private var isDirty: Bool {
        label != originalLabel || text != originalText
    }

    var body: some View {
        editorContent
    }

    /// The editor page itself (pushed; the sheet form was deleted
    /// in v0.2.233 — no callers passed pushed: false).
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
            ScriptPlainEditorView(text: $text, fontSize: editorFontSize.value, wraps: editorWraps, controller: editorController)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(ConcordTheme.sheetBackground)
                .layoutPriority(1)
        }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .background(ConcordTheme.pageBackground.ignoresSafeArea())
            .toolbarBackground(ConcordTheme.pageBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 12) {
                        UpstreamBarButton(systemName: "arrow.left", label: "返回", whiteCircle: true) {
                            if isDirty {
                                showUnsavedConfirm = true
                            } else {
                                dismiss()
                            }
                        }
                        TextField("未命名", text: $label)
                            .font(.headline)
                            .foregroundStyle(Color(.label))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .multilineTextAlignment(.leading)
                            .frame(width: 104, alignment: .leading)
                            .onChange(of: label) { _, newValue in
                                if newValue.count > 64 {
                                    label = String(newValue.prefix(64))
                                }
                            }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 0) {
                        Button {
                            showFind = true
                            DispatchQueue.main.async { findFieldFocused = true }
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 19))
                                .foregroundStyle(Color(.label))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                                .accessibilityLabel("查找")
                        }
                        .buttonStyle(UpstreamSwellTintButtonStyle())
                        Button(action: saveAndDismiss) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(canSave ? Color(.label) : Color(.secondaryLabel))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                                .accessibilityLabel("保存")
                        }
                        .buttonStyle(UpstreamSwellTintButtonStyle())
                        .disabled(!canSave)
                    }
                    .padding(.horizontal, 3)
                    .background(ConcordTheme.cardBackground, in: Capsule())
                }
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamBarButtonMenu(systemName: "ellipsis", label: "更多", whiteCircle: true, glyphRotation: 90) {
                        Button { UpstreamHaptics.tap(); editorController.undo() } label: {
                            Label("撤销", systemImage: "arrow.uturn.backward")
                        }
                        .disabled(!editorController.canUndo)
                        Button { UpstreamHaptics.tap(); editorController.redo() } label: {
                            Label("重做", systemImage: "arrow.uturn.forward")
                        }
                        .disabled(!editorController.canRedo)
                        Menu {
                            ForEach(EditorFontSize.allCases, id: \.self) { size in
                                Button {
                                    UpstreamHaptics.tap()
                                    fontSizeRaw = size.rawValue
                                } label: {
                                    HStack {
                                        Text(size.label)
                                        if editorFontSize == size {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            Label("大小", systemImage: "textformat.size")
                        }
                        Toggle(isOn: $editorWraps) {
                            Label("自动换行", systemImage: "text.alignleft")
                        }
                        .toggleStyle(UpstreamToggleStyle())
                    }
                }
            }
            .confirmationDialog("提示", isPresented: $showUnsavedConfirm) {
                Button("保存") {
                    UpstreamHaptics.tap()
                    Task {
                        if await save() { dismiss() } else { presentSaveError() }
                    }
                }
                Button("不保存", role: .destructive) { UpstreamHaptics.tap(); dismiss() }
                Button("取消", role: .cancel) { UpstreamHaptics.tap() }
            } message: {
                Text("是否保存更改？")
            }
            .alert("提示", isPresented: $showSaveErrorAlert) {
                Button("确定", role: .cancel) { UpstreamHaptics.tap() }
            } message: {
                Text(saveErrorMessage)
            }
            .alert("保存", isPresented: $showNameDialog) {
                TextField("请输入脚本名称", text: $nameDialogText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("取消", role: .cancel) { UpstreamHaptics.tap() }
                Button("保存") {
                    UpstreamHaptics.tap()
                    confirmNameDialog()
                }
            } message: {
                if let nameDialogError {
                    Text(nameDialogError)
                }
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

    /// All matches of the find text (v0.2.233, upstream
    /// editor.dart FindPanel): literal by default, case-sensitive
    /// when Aa is on, NSRegularExpression when .* is on (an
    /// invalid pattern matches nothing).    /// All matches of the find text (v0.2.233, upstream
    /// editor.dart FindPanel): literal by default, case-sensitive
    /// when Aa is on, NSRegularExpression when .* is on (an
    /// invalid pattern matches nothing).
    private var findMatches: [NSRange] {
        guard !findText.isEmpty else { return [] }
        if useRegex {
            guard let regex = try? NSRegularExpression(pattern: findText, options: matchCase ? [] : .caseInsensitive) else { return [] }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            return regex.matches(in: text, options: [], range: range).map { $0.range }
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

    private var findBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(.secondary)
                    TextField("搜索", text: $findText)
                        .font(.body)
                        .focused($findFieldFocused)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                        .onSubmit { jumpToFindMatch() }
                        .onChange(of: findText) { _, _ in findIndex = 0; jumpToFindMatch() }
                    if !findText.isEmpty {
                        Text(findMatches.isEmpty ? "无" : "\(findIndex + 1)/\(findMatches.count)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    findToggle("Aa", isOn: $matchCase)
                    findToggle(".*", isOn: $useRegex)
                }
                .padding(.horizontal, 18)
                .frame(height: 48)
                .background(ConcordTheme.cardBackground, in: Capsule())
            }

            HStack(spacing: 10) {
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
                .frame(height: 44)
                .padding(.horizontal, 4)
                .background(ConcordTheme.cardBackground, in: Capsule())

                Button {
                    replaceMode.toggle()
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(replaceMode ? ConcordTheme.accent : Color(.label))
                        .frame(width: 44, height: 44)
                        .background(ConcordTheme.cardBackground, in: Circle())
                        .accessibilityLabel("替换")
                }
                .buttonStyle(UpstreamInkButtonStyle())

                Spacer(minLength: 0)

                Button {
                    findFieldFocused = false
                    showFind = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Color(.label))
                        .frame(width: 44, height: 44)
                        .background(ConcordTheme.cardBackground, in: Circle())
                        .accessibilityLabel("关闭查找")
                }
                .buttonStyle(UpstreamInkButtonStyle())
            }

            if replaceMode {
                HStack(spacing: 10) {
                    TextField("替换为", text: $replaceText)
                        .font(.body)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("替换") { replaceCurrent() }
                        .buttonStyle(UpstreamTintButtonStyle())
                        .disabled(findMatches.isEmpty)
                    Button("全部") { replaceAll() }
                        .buttonStyle(UpstreamTintButtonStyle())
                        .disabled(findMatches.isEmpty)
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .background(ConcordTheme.cardBackground, in: Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(ConcordTheme.pageBackground)
    }

    /// Compact, keyboard-operable case and regular-expression toggles.
    private func findToggle(_ label: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
            findIndex = 0
            jumpToFindMatch()
        } label: {
            Text(label)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isOn.wrappedValue ? ConcordTheme.accent : Color(.secondaryLabel))
                .frame(minWidth: 24, minHeight: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(UpstreamInkButtonStyle())
    }

    private func jumpToFindMatch() {
        guard !findMatches.isEmpty, findIndex < findMatches.count else { return }
        // A match inside a folded block must unfold first, or the
        // selection would land on hidden text (v0.2.233).
        editorController.unfold()
        editorController.select(findMatches[findIndex])
    }

    private func stepFind(by delta: Int) {
        guard !findMatches.isEmpty else { return }
        findIndex = (findIndex + delta + findMatches.count) % findMatches.count
        jumpToFindMatch()
    }

    /// Replace the match at findIndex with replaceText, then jump
    /// to the next match (the index stays put — after the edit the
    /// following match slides into it). The new text goes through
    /// the controller so the text view already shows it when the
    /// jump lands (a bare binding write would leave the view one
    /// render behind); the binding is assigned too, so the text
    /// still updates if the view is not wired yet.
    private func replaceCurrent() {
        guard !findMatches.isEmpty, findIndex < findMatches.count else { return }
        let match = findMatches[findIndex]
        guard let range = Range(match, in: text) else { return }
        let newText = text.replacingCharacters(in: range, with: replaceText)
        editorController.setText(newText)
        text = newText
        editorController.unfold()
        guard !findMatches.isEmpty else { return }
        if findIndex >= findMatches.count { findIndex = 0 }
        jumpToFindMatch()
    }

    /// Replace every match (literal loop honouring case; regex via
    /// NSRegularExpression with the replacement template escaped
    /// so `$` in the text stays literal).
    private func replaceAll() {
        guard !findText.isEmpty else { return }
        let newText: String
        if useRegex {
            guard let regex = try? NSRegularExpression(pattern: findText, options: matchCase ? [] : .caseInsensitive) else { return }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            newText = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: NSRegularExpression.escapedTemplate(for: replaceText))
        } else {
            var result = text
            var searchFrom = result.startIndex
            let options: String.CompareOptions = matchCase ? [] : [.caseInsensitive]
            while searchFrom < result.endIndex,
                  let range = result.range(of: findText, options: options, range: searchFrom..<result.endIndex) {
                result.replaceSubrange(range, with: replaceText)
                // Continue after the inserted text, so a
                // replacement containing the search text does not
                // re-match itself.
                searchFrom = result.index(range.lowerBound, offsetBy: replaceText.count)
            }
            newText = result
        }
        editorController.setText(newText)
        text = newText
        editorController.unfold()
        findIndex = 0
    }

    /// Presents the store's lastError (if any) in the save-error
    /// dialog and clears it, so a stale error cannot trip a later
    /// save's lastError == nil guard.
    private func presentSaveError() {
        guard let error = scriptStore.lastError else { return }
        saveErrorMessage = error
        scriptStore.lastError = nil
        showSaveErrorAlert = true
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
            if await save() { dismiss() } else { presentSaveError() }
        }
    }

    /// The name dialog's 保存: validate like upstream
    /// _validateName (non-empty, unique) and re-prompt on
    /// failure; on success adopt the name and save.
    private func confirmNameDialog() {
        let name = nameDialogText.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            nameDialogError = "名称不能为空"
            DispatchQueue.main.async { showNameDialog = true }
            return
        }
        if scriptStore.hasLabel(name, except: script) {
            nameDialogError = "名称当前已存在"
            DispatchQueue.main.async { showNameDialog = true }
            return
        }
        label = name
        Task {
            if await save() { dismiss() } else { presentSaveError() }
        }
    }

    /// Persist the editor state. For an existing script the
    /// rename goes first, then the renamed row is saved: saving
    /// the old row would undo the rename. Returns false when
    /// the store reports an error (page stays). On success the
    /// profiles referencing this script get the new text, and
    /// the active profile re-runs it (v0.2.233).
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
            guard scriptStore.lastError == nil else { return false }
            await refreshReferencesAfterSave(scriptID: script.id, content: text)
        } else {
            await scriptStore.create(label: name, url: nil, content: text)
        }
        return scriptStore.lastError == nil
    }

    /// v0.2.233: after saving a script, the profiles that
    /// reference it get the new text (their stored copy is stale
    /// otherwise); when the active profile references it, re-run
    /// the script so the live config picks the edit up (upstream
    /// _applyIfInUse).
    private func refreshReferencesAfterSave(scriptID: String, content: String) async {
        let extendStore = ExtendConfigStore()
        var touchedActive = false
        for profileID in scriptReferencingProfiles(scriptID: scriptID) {
            var updated = extendStore.settings(for: profileID)
            updated.scriptText = content
            extendStore.update(updated, for: profileID)
            if profileID == profileStore.activeProfile?.id { touchedActive = true }
        }
        if touchedActive {
            _ = await extendStore.runScript(profileStore: profileStore)
        }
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
    /// v0.2.233: unfold all folds (find jumps and replace unfold
    /// first so the range lands on visible text) and replace the
    /// whole document (find-replace applies the new text to the
    /// text view at once, so the following find jump lands on the
    /// new text — a binding round-trip would leave the text view
    /// one render behind the jump).
    var unfoldHandler: (() -> Void)?
    var setTextHandler: ((String) -> Void)?
    @Published var canUndo = false
    @Published var canRedo = false

    func undo() { undoHandler?() }
    func redo() { redoHandler?() }

    /// Select a range in the text view (find jumps) and scroll it
    /// into view.
    func select(_ range: NSRange) { selectHandler?(range) }

    func unfold() { unfoldHandler?() }

    func setText(_ text: String) { setTextHandler?(text) }
}

/// JS syntax highlighting (v0.2.233): a per-line scanner in the
/// atom-one palettes (the same palettes YamlHighlighter uses —
/// upstream editor.dart renders with highlight.js `atom-one`).
/// Line state carries across lines for `/* */` block comments and
/// `` ` `` template literals; `//` comments end at the line.
/// `` ` `` interpolation (`${...}`) is coloured as string — the
/// same simplification highlight.js makes at this scope.
private enum JsHighlighter {
    private struct Palette {
        let root: UIColor
        let keyword: UIColor
        let string: UIColor
        let number: UIColor
        let comment: UIColor
        let identifier: UIColor
    }

    private static func palette(dark: Bool) -> Palette {
        if dark {
            return Palette(
                root: UIColor(red: 0xab / 255, green: 0xb2 / 255, blue: 0xbf / 255, alpha: 1),
                keyword: UIColor(red: 0xc6 / 255, green: 0x78 / 255, blue: 0xdd / 255, alpha: 1),
                string: UIColor(red: 0x98 / 255, green: 0xc3 / 255, blue: 0x79 / 255, alpha: 1),
                number: UIColor(red: 0xd1 / 255, green: 0x9a / 255, blue: 0x66 / 255, alpha: 1),
                comment: UIColor(red: 0x5c / 255, green: 0x63 / 255, blue: 0x70 / 255, alpha: 1),
                identifier: UIColor(red: 0x61 / 255, green: 0xaf / 255, blue: 0xef / 255, alpha: 1)
            )
        }
        return Palette(
            root: UIColor(red: 0x38 / 255, green: 0x3a / 255, blue: 0x42 / 255, alpha: 1),
            keyword: UIColor(red: 0xa6 / 255, green: 0x26 / 255, blue: 0xa4 / 255, alpha: 1),
            string: UIColor(red: 0x50 / 255, green: 0xa1 / 255, blue: 0x4f / 255, alpha: 1),
            number: UIColor(red: 0xb7 / 255, green: 0x6b / 255, blue: 0x01 / 255, alpha: 1),
            comment: UIColor(red: 0xa0 / 255, green: 0xa1 / 255, blue: 0xa7 / 255, alpha: 1),
            identifier: UIColor(red: 0x40 / 255, green: 0x78 / 255, blue: 0xf2 / 255, alpha: 1)
        )
    }

    private static let keywords: Set<String> = [
        "const", "let", "var", "function", "return", "if", "else",
        "for", "while", "do", "switch", "case", "default", "break",
        "continue", "try", "catch", "finally", "throw", "new",
        "delete", "typeof", "instanceof", "in", "of", "class",
        "extends", "super", "this", "import", "export", "from",
        "async", "await", "yield", "void", "static", "get", "set"
    ]

    private static func isDigit(_ c: unichar) -> Bool { c >= 0x30 && c <= 0x39 }
    private static func isHexDigit(_ c: unichar) -> Bool {
        isDigit(c) || (c >= 0x61 && c <= 0x66) || (c >= 0x41 && c <= 0x46)
    }
    private static func isIdentifierStart(_ c: unichar) -> Bool {
        (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a) || c == 0x5f || c == 0x24
    }
    private static func isIdentifierPart(_ c: unichar) -> Bool {
        isIdentifierStart(c) || isDigit(c)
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
        var inBlockComment = false
        var inTemplate = false
        nsText.enumerateSubstrings(in: full, options: [.byLines]) { _, lineRange, _, _ in
            let line = nsText.substring(with: lineRange)
            let nsLine = line as NSString
            let len = nsLine.length
            func shift(_ range: NSRange) -> NSRange {
                NSRange(location: lineRange.location + range.location, length: range.length)
            }
            func paint(_ range: NSRange, color: UIColor, italic: Bool = false) {
                guard range.length > 0 else { return }
                let shifted = shift(range)
                result.addAttribute(.foregroundColor, value: color, range: shifted)
                if italic {
                    result.addAttribute(.font, value: italicFont, range: shifted)
                }
            }
            var i = 0
            while i < len {
                if inBlockComment {
                    let found = nsLine.range(of: "*/", options: [], range: NSRange(location: i, length: len - i))
                    if found.location == NSNotFound {
                        paint(NSRange(location: i, length: len - i), color: palette.comment, italic: true)
                        i = len
                    } else {
                        paint(NSRange(location: i, length: found.location + found.length - i), color: palette.comment, italic: true)
                        inBlockComment = false
                        i = found.location + found.length
                    }
                    continue
                }
                if inTemplate {
                    var j = i
                    var closed = false
                    while j < len {
                        let c = nsLine.character(at: j)
                        if c == 0x5c { j += 2; continue }
                        if c == 0x60 { j += 1; closed = true; break }
                        j += 1
                    }
                    paint(NSRange(location: i, length: min(j, len) - i), color: palette.string)
                    if closed { inTemplate = false }
                    i = min(j, len)
                    continue
                }
                let c = nsLine.character(at: i)
                // `//` comment: rest of the line.
                if c == 0x2f, i + 1 < len, nsLine.character(at: i + 1) == 0x2f {
                    paint(NSRange(location: i, length: len - i), color: palette.comment, italic: true)
                    break
                }
                // `/*` comment: to `*/` on this line, or the rest of
                // the line with the state carried over.
                if c == 0x2f, i + 1 < len, nsLine.character(at: i + 1) == 0x2a {
                    let found = nsLine.range(of: "*/", options: [], range: NSRange(location: i + 2, length: len - (i + 2)))
                    if found.location == NSNotFound {
                        paint(NSRange(location: i, length: len - i), color: palette.comment, italic: true)
                        inBlockComment = true
                        i = len
                    } else {
                        paint(NSRange(location: i, length: found.location + found.length - i), color: palette.comment, italic: true)
                        i = found.location + found.length
                    }
                    continue
                }
                // Quoted string / template literal, `\` escapes
                // honoured; an unterminated backtick carries over.
                if c == 0x27 || c == 0x22 || c == 0x60 {
                    var j = i + 1
                    var closed = false
                    while j < len {
                        let ch = nsLine.character(at: j)
                        if ch == 0x5c { j += 2; continue }
                        if ch == c { j += 1; closed = true; break }
                        j += 1
                    }
                    paint(NSRange(location: i, length: min(j, len) - i), color: palette.string)
                    if c == 0x60, !closed { inTemplate = true }
                    i = min(j, len)
                    continue
                }
                // Number: 0x hex, decimal with optional fraction
                // and exponent.
                if isDigit(c) {
                    var j = i
                    if c == 0x30, j + 1 < len, (nsLine.character(at: j + 1) == 0x78 || nsLine.character(at: j + 1) == 0x58) {
                        j += 2
                        while j < len, isHexDigit(nsLine.character(at: j)) { j += 1 }
                    } else {
                        while j < len, isDigit(nsLine.character(at: j)) { j += 1 }
                        if j < len, nsLine.character(at: j) == 0x2e, j + 1 < len, isDigit(nsLine.character(at: j + 1)) {
                            j += 1
                            while j < len, isDigit(nsLine.character(at: j)) { j += 1 }
                        }
                        if j < len, (nsLine.character(at: j) == 0x65 || nsLine.character(at: j) == 0x45) {
                            var k = j + 1
                            if k < len, (nsLine.character(at: k) == 0x2b || nsLine.character(at: k) == 0x2d) { k += 1 }
                            if k < len, isDigit(nsLine.character(at: k)) {
                                j = k
                                while j < len, isDigit(nsLine.character(at: j)) { j += 1 }
                            }
                        }
                    }
                    paint(NSRange(location: i, length: j - i), color: palette.number)
                    i = j
                    continue
                }
                // Identifier: keyword purple, true/false/null/
                // undefined orange (atom-one `literal`), the rest
                // blue.
                if isIdentifierStart(c) {
                    var j = i
                    while j < len, isIdentifierPart(nsLine.character(at: j)) { j += 1 }
                    let word = nsLine.substring(with: NSRange(location: i, length: j - i))
                    let color: UIColor
                    if keywords.contains(word) {
                        color = palette.keyword
                    } else if word == "true" || word == "false" || word == "null" || word == "undefined" {
                        color = palette.number
                    } else {
                        color = palette.identifier
                    }
                    paint(NSRange(location: i, length: j - i), color: color)
                    i = j
                    continue
                }
                i += 1
            }
        }
        return result
    }
}

/// Fold helpers for the JS editor (v0.2.233): a foldable header is
/// a line whose brace depth stays open past the line — an opening
/// `{` with its matching `}` on a later line. Braces inside
/// strings, template literals and comments are ignored (the same
/// scanner JsHighlighter uses, reduced to a depth count). One-line
/// `{ ... }` blocks are not foldable. Hidden lines are header+1...
/// end inclusive (the YAML convention).
private enum JsFold {
    /// Net brace depth change of one line: +1 per `{`, −1 per `}`,
    /// ignoring braces inside strings, template literals and
    /// comments (`//` ends the line, `/* */` may span lines).
    /// Template `${...}` braces are skipped with the template.
    static func braceDelta(of line: String, inBlockComment: inout Bool, inTemplate: inout Bool) -> Int {
        let ns = line as NSString
        var delta = 0
        var i = 0
        while i < ns.length {
            if inBlockComment {
                let found = ns.range(of: "*/", options: [], range: NSRange(location: i, length: ns.length - i))
                if found.location == NSNotFound { return delta }
                inBlockComment = false
                i = found.location + found.length
                continue
            }
            if inTemplate {
                let c = ns.character(at: i)
                if c == 0x5c { i += 2; continue }
                if c == 0x60 { inTemplate = false }
                i += 1
                continue
            }
            let c = ns.character(at: i)
            if c == 0x2f, i + 1 < ns.length, ns.character(at: i + 1) == 0x2f {
                return delta
            }
            if c == 0x2f, i + 1 < ns.length, ns.character(at: i + 1) == 0x2a {
                let found = ns.range(of: "*/", options: [], range: NSRange(location: i + 2, length: ns.length - (i + 2)))
                if found.location == NSNotFound {
                    inBlockComment = true
                    return delta
                }
                i = found.location + found.length
                continue
            }
            if c == 0x27 || c == 0x22 {
                i = skipString(ns, from: i, quote: c)
                continue
            }
            if c == 0x60 {
                inTemplate = true
                i += 1
                continue
            }
            if c == 0x7b { delta += 1 }
            else if c == 0x7d { delta -= 1 }
            i += 1
        }
        return delta
    }

    /// Index just past a quoted string starting at `i` (escapes
    /// honoured; unterminated runs to the line end).
    private static func skipString(_ ns: NSString, from i: Int, quote: unichar) -> Int {
        var j = i + 1
        while j < ns.length {
            let c = ns.character(at: j)
            if c == 0x5c { j += 2; continue }
            if c == quote { return j + 1 }
            j += 1
        }
        return ns.length
    }

    static func isFoldableHeader(fullLine: Int, in fullText: String) -> Bool {
        let lines = fullText.components(separatedBy: "\n")
        guard fullLine < lines.count else { return false }
        guard !lines[fullLine].trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return foldEnd(lines: lines, header: fullLine) > fullLine
    }

    /// Last line index of the block under `header` (== header when
    /// there is no block — the header's braces close on the same
    /// line or the file is unbalanced).
    static func foldEnd(lines: [String], header: Int) -> Int {
        guard header < lines.count else { return header }
        var inBlockComment = false
        var inTemplate = false
        // Replay the comment/template state up to the header, so
        // the header's braces are read in the right context.
        for i in 0..<header {
            _ = braceDelta(of: lines[i], inBlockComment: &inBlockComment, inTemplate: &inTemplate)
        }
        var depth = braceDelta(of: lines[header], inBlockComment: &inBlockComment, inTemplate: &inTemplate)
        guard depth > 0 else { return header }
        var i = header + 1
        while i < lines.count {
            depth += braceDelta(of: lines[i], inBlockComment: &inBlockComment, inTemplate: &inTemplate)
            if depth <= 0 { return i }
            i += 1
        }
        return header
    }
}

/// The line-number + fold gutter (v0.2.233, ported from
/// YamlGutterView): a subview of the UITextView, so it scrolls
/// with the text; 52pt wide, 12pt tabular numbers, fold chevron
/// on foldable lines. No indent guides — JS blocks nest by
/// braces, not indentation.
private final class ScriptGutterView: UIView {
    // ScriptPlainEditorView is private, so its nested Coordinator
    // type is private too — this property must be fileprivate, not
    // internal (same EmitSwiftModule trap as the YAML gutter's
    // coordinator property, v0.2.219).
    fileprivate weak var coordinator: ScriptPlainEditorView.Coordinator?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let coordinator, let textView = coordinator.textView else { return }
        let rows = coordinator.gutterRows(in: textView)
        let numberFont = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        let numberColor = UIColor.secondaryLabel
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        let attrs: [NSAttributedString.Key: Any] = [.font: numberFont, .foregroundColor: numberColor, .paragraphStyle: paragraph]
        for row in rows {
            let number = "\(row.line + 1)" as NSString
            let numberRect = CGRect(x: 4, y: row.y + (row.height - 12) / 2, width: 23, height: 12)
            number.draw(in: numberRect, withAttributes: attrs)
            // Fold chevron: ⌄ expanded, > collapsed.
            if row.foldable {
                let center = CGPoint(x: 45, y: row.y + row.height / 2)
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
    }
}

/// A monospace UITextView for JS (v0.2.233): line numbers + fold
/// gutter, atom-one syntax highlighting and brace folding — the
/// same machinery as YamlEditorView, with a JS scanner (JsFold /
/// JsHighlighter) instead of the YAML one. Font size and auto-wrap
/// are the GLOBAL editor settings (the ⋯ menu drives them).
private struct ScriptPlainEditorView: UIViewRepresentable {
    /// Gutter width: numbers right-aligned ending ~36pt, fold
    /// chevron ~46pt, text at inset 60pt (same as YamlEditorView).
    static let gutterWidth: CGFloat = 44
    @Binding var text: String
    var fontSize: CGFloat
    var wraps: Bool
    var controller: ScriptEditorController
    @Environment(\.colorScheme) private var colorScheme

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
        textView.backgroundColor = UIColor(ConcordTheme.sheetBackground)
        textView.isOpaque = true
        textView.isScrollEnabled = true
        textView.contentInsetAdjustmentBehavior = .never
        // Keep the gutter within 44pt; line numbers end at ~26pt and the
        // fold chevron stays at ~37pt, leaving the code close to the gutter.
        textView.textContainerInset = UIEdgeInsets(top: 4, left: 50, bottom: 8, right: 8)
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = context.coordinator
        textView.attributedText = JsHighlighter.highlighted(text, fontSize: fontSize, colorScheme: colorScheme)
        context.coordinator.lastAppliedText = text
        // No folds yet, so the display text is the full text;
        // computeDisplay also seeds the identity lineMap.
        context.coordinator.displayText = context.coordinator.computeDisplay(fullText: text)
        context.coordinator.lastFontSize = fontSize
        context.coordinator.lastLineWrap = wraps
        context.coordinator.lastColorScheme = colorScheme
        context.coordinator.textView = textView
        applyWrap(textView)
        // The gutter lives inside the text view so it scrolls with
        // the text. Its height tracks the content height
        // (Coordinator.syncGutter).
        let gutter = ScriptGutterView()
        gutter.coordinator = context.coordinator
        gutter.frame = CGRect(x: 0, y: 0, width: Self.gutterWidth, height: textView.contentSize.height)
        textView.addSubview(gutter)
        context.coordinator.gutterView = gutter
        let gutterTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.gutterTapped(_:)))
        gutter.addGestureRecognizer(gutterTap)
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
            // Find jumps are in FULL-text coordinates;
            // Coordinator.select unfolds first, then selects.
            context.coordinator.select(range, in: textView)
        }
        controller.unfoldHandler = { [weak textView] in
            guard let textView else { return }
            context.coordinator.unfoldAll(in: textView)
        }
        controller.setTextHandler = { [weak textView] newText in
            guard let textView else { return }
            context.coordinator.setText(newText, in: textView)
        }
        context.coordinator.refreshUndoState(textView)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        textView.backgroundColor = UIColor(ConcordTheme.sheetBackground)
        // A light/dark switch re-highlights — the atom-one palette
        // is per-scheme.
        if context.coordinator.lastColorScheme != colorScheme {
            context.coordinator.lastColorScheme = colorScheme
            let caret = textView.selectedRange
            textView.attributedText = JsHighlighter.highlighted(textView.text ?? "", fontSize: fontSize, colorScheme: colorScheme)
            textView.selectedRange = caret
            context.coordinator.syncGutter(in: textView)
        }
        // A font-size / wrap change re-highlights at the new size
        // and re-applies the wrap mode.
        if context.coordinator.lastFontSize != fontSize || context.coordinator.lastLineWrap != wraps {
            context.coordinator.lastFontSize = fontSize
            context.coordinator.lastLineWrap = wraps
            textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            applyWrap(textView)
            let caret = textView.selectedRange
            textView.attributedText = JsHighlighter.highlighted(textView.text ?? "", fontSize: fontSize, colorScheme: colorScheme)
            textView.selectedRange = caret
            context.coordinator.syncGutter(in: textView)
        }
        // External change (load / find-replace): the binding moved
        // without a user edit, so replace the text and keep the
        // caret. Folds are dropped — the text may have changed
        // anywhere, so the old fold lines no longer apply.
        if context.coordinator.lastAppliedText != text {
            let caret = textView.selectedRange
            context.coordinator.foldedHeaders.removeAll()
            context.coordinator.displayText = context.coordinator.computeDisplay(fullText: text)
            textView.attributedText = JsHighlighter.highlighted(context.coordinator.displayText, fontSize: fontSize, colorScheme: colorScheme)
            textView.selectedRange = caret
            context.coordinator.lastAppliedText = text
            context.coordinator.syncGutter(in: textView)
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
        /// The font size / wrap last applied, so updateUIView only
        /// re-highlights when they change.
        var lastFontSize: CGFloat = 16
        var lastLineWrap = true
        /// The colour scheme last highlighted with (the atom-one
        /// palette is per-scheme).
        var lastColorScheme: ColorScheme = .light
        /// Folding: full-text line indexes of collapsed brace
        /// headers. The text view shows the display text (full
        /// text minus folded lines); `lineMap` maps each display
        /// line to its full-text line.
        var foldedHeaders: Set<Int> = []
        var displayText = ""
        var lineMap: [Int] = []
        weak var textView: UITextView?
        // v0.2.219 fix (CI run 46682629038): ScriptGutterView is a
        // private type, so this property must be fileprivate, not
        // internal — otherwise EmitSwiftModule fails with
        // "property must be declared fileprivate because its type
        // uses a private type".
        fileprivate weak var gutterView: ScriptGutterView?
        private var isApplying = false

        init(_ parent: ScriptPlainEditorView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isApplying else { return }
            // The text view shows the DISPLAY text (full text minus
            // folded lines). Map the edit back to full text with a
            // line diff anchored on the unchanged prefix/suffix
            // lines, so folded blocks survive edits made elsewhere
            // in the document. The caret is mapped BEFORE the
            // conversion — the mapping changes with it.
            // fullText() also refreshes displayText/lineMap; when
            // the edit dropped a fold its hidden lines become
            // visible, so the display text is re-rendered below.
            let display = textView.text ?? ""
            let fullCaret = displayCaretToFull(textView.selectedRange, in: textView)
            let full = fullText(fromDisplay: display, oldDisplay: displayText)
            lastAppliedText = full
            parent.text = full
            refreshUndoState(textView)
            if displayText != display {
                isApplying = true
                textView.attributedText = JsHighlighter.highlighted(displayText, fontSize: parent.fontSize, colorScheme: parent.colorScheme)
                textView.selectedRange = fullCaretToDisplay(fullCaret, in: textView)
                isApplying = false
            }
            // Do not re-highlight while an IME is composing (pinyin
            // etc.): replacing the attributed text would drop the
            // marked text. The next committed edit re-highlights.
            guard textView.markedTextRange == nil else { return }
            rehighlight(textView)
            syncGutter(in: textView)
        }

        func refreshUndoState(_ textView: UITextView) {
            parent.controller.canUndo = textView.undoManager?.canUndo ?? false
            parent.controller.canRedo = textView.undoManager?.canRedo ?? false
        }

        private func rehighlight(_ textView: UITextView) {
            let caret = textView.selectedRange
            isApplying = true
            textView.attributedText = JsHighlighter.highlighted(textView.text ?? "", fontSize: parent.fontSize, colorScheme: parent.colorScheme)
            textView.selectedRange = caret
            isApplying = false
        }

        func computeDisplay(fullText: String) -> String {
            let lines = fullText.components(separatedBy: "\n")
            var hidden = Set<Int>()
            for header in foldedHeaders {
                guard header < lines.count else { continue }
                let end = JsFold.foldEnd(lines: lines, header: header)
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
            textView.attributedText = JsHighlighter.highlighted(display, fontSize: parent.fontSize, colorScheme: parent.colorScheme)
            textView.selectedRange = fullCaretToDisplay(fullCaret, in: textView)
            isApplying = false
            syncGutter(in: textView)
        }

        /// Unfold everything and show the full text. Find, replace
        /// and select all work in full-text coordinates, so they
        /// unfold first rather than mapping ranges.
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

        /// Replace the whole document (find-replace): drop folds,
        /// show the new text highlighted, keep the caret where it
        /// was.
        func setText(_ newText: String, in textView: UITextView) {
            foldedHeaders.removeAll()
            lastAppliedText = newText
            parent.text = newText
            displayText = computeDisplay(fullText: newText)
            let caret = textView.selectedRange
            isApplying = true
            textView.attributedText = JsHighlighter.highlighted(displayText, fontSize: parent.fontSize, colorScheme: parent.colorScheme)
            textView.selectedRange = caret
            isApplying = false
            refreshUndoState(textView)
            syncGutter(in: textView)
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
        func displayCaretToFull(_ range: NSRange, in textView: UITextView) -> NSRange {
            let displayLines = (textView.text ?? "").components(separatedBy: "\n")
            let fullLines = parent.text.components(separatedBy: "\n")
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
                rows.append((line: dLine, y: y, height: max(fragment.layoutFragmentFrame.height, 1), foldable: JsFold.isFoldableHeader(fullLine: fullLine, in: parent.text), folded: foldedHeaders.contains(fullLine)))
                return true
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
            guard JsFold.isFoldableHeader(fullLine: fullLine, in: parent.text) else { return }
            if foldedHeaders.contains(fullLine) {
                foldedHeaders.remove(fullLine)
            } else {
                foldedHeaders.insert(fullLine)
            }
            applyDisplayText(in: textView)
        }
    }
}
