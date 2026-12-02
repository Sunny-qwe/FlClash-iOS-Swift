import SwiftUI

/// A script run's output as dialog text (upstream _runOutput +
/// _resultText in mitm_modules.dart): the error, the result and
/// the logs, joined with newlines — or mitmScriptNoOutput when
/// there is nothing.
private func mitmRunOutputText(_ output: MitmScriptOutput) -> String {
    var parts: [String] = []
    if let error = output.error, !error.isEmpty {
        parts.append(error)
    }
    if let result = mitmRunResultText(output.result) {
        parts.append(result)
    }
    parts.append(contentsOf: output.logs)
    return parts.isEmpty ? "脚本已运行完毕，没有输出" : parts.joined(separator: "\n")
}

/// Upstream _resultText: a JSON string is itself; a {"title",
/// "content"} object is "title\ncontent"; an empty object is
/// nothing; anything else is the raw text.
private func mitmRunResultText(_ result: String?) -> String? {
    guard let result, !result.isEmpty else { return nil }
    guard let data = result.data(using: .utf8),
          let value = try? JSONSerialization.jsonObject(with: data) else {
        return result
    }
    switch value {
    case let text as String:
        return text
    case let map as [String: Any]:
        if map.isEmpty { return nil }
        if let title = map["title"] {
            let lines = [String(describing: title), map["content"].map(String.init(describing:)) ?? ""]
                .filter { !$0.isEmpty }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        }
        return result
    default:
        return result
    }
}

/// Validates a module URL: http/https/ftp with a non-empty host.
/// (Declaration restored 2026-12-02: the 234 rewrite had dropped it,
/// leaving only the body at file scope.)
private func isMitmModuleURL(_ text: String) -> Bool {
    guard let url = URL(string: text),
          let scheme = url.scheme?.lowercased(),
          ["http", "https", "ftp"].contains(scheme),
          let host = url.host, !host.isEmpty else { return false }
    return true
}

// MARK: - MITM modules (FlClash: MITM modules page)
// Surge .sgmodule / Loon .plugin / Quantumult X / Stash override
// modules, parsed by MitmModuleParser and merged into the config
// the core receives (see MitmModuleStore + PacketTunnelProvider's
// mergedMitmOverlay). The user's own hostnames always come first;
// each enabled module's content follows in list order.
//
// Scripts are code the core runs: a module that declares scripts
// starts disabled and asks before it is turned on; an update that
// brings new scripts turns it off again.

struct MitmModulesView: View {
    @EnvironmentObject private var moduleStore: MitmModuleStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var tunnelManager: TunnelManager

    @State private var urlText = ""
    /// v0.2.85 (upstream mitm_modules.dart:160,189): no import
    /// sheet — URL import is an input dialog, file import is the
    /// system file picker; blank module is a page push (EditorPage).
    /// v0.2.137: the paste-import sheet is gone too (upstream has
    /// URL / file / editor only).
    @State private var showImportURLDialog = false
    @State private var showBlankEditorPage = false
    @State private var consentModule: MitmModule?
    @State private var showConsentAlert = false
    @State private var deleteModule: MitmModule?
    @State private var showDeleteConfirm = false
    /// Detail page target: a row tap pushes the detail page
    /// (upstream mitm_modules.dart:280-320), so detail navigation
    /// is programmatic instead of a NavigationLink inside the row.
    @State private var detailModule: MitmModule?
    /// Sort mode (B-63, upstream canSort): the drag handles show
    /// only while sorting — no ↑↓ buttons in the row any more.
    @State private var isSorting = false
    /// MuYu's restart tip (showMitmRestartTip): a module was
    /// switched while the VPN runs with MITM on — the change is
    /// re-applied live, but restarting the tunnel is the sure path.
    /// Dismissed with ×, or by restarting.
    @State private var showRestartTip = false
    @State private var isRestartingVpn = false
    /// The confirm dialog for a module operation that failed
    /// (upstream safeRun silence:false): title = module name,
    /// content = the failure. The core-down case is the core tip
    /// sentence ("核心未运行，请在核心启动后重试"); anything else is
    /// the store's lastError. Ticked by the store's
    /// coreUnavailableCount, so add/edit/update failures from the
    /// editor sheet — which has no list display slot —
    /// still surface here.
    @State private var listErrorTitle = ""
    @State private var listErrorMessage = ""
    @State private var showListErrorAlert = false
    /// The row menu's URL editor (upstream _editModuleUrl): the
    /// module being moved and its new URL text.
    @State private var urlEditModule: MitmModule?
    @State private var urlEditText = ""
    @State private var urlEditError: String?
    @State private var showUrlEditDialog = false
    /// The row menu's 编辑 target for a local module (upstream
    /// openMitmModuleEditor): a different type from MitmModule so
    /// its navigationDestination(item:) does not clash with the
    /// detail page's (two destinations for the same type conflict).
    @State private var editTarget: EditTarget?
    /// Empty-state entry animation phase (v0.2.234): the list loads
    /// synchronously, so the upstream sequence is a pure effect —
    /// three-shape loading indicator, then cross-fade + scale into
    /// the empty state with its decorations entering one by one
    /// (same pattern as Scripts in 233).
    @State private var emptyPhase: MitmModulesEmptyPhase = .loading
    /// Transient top banner (upstream dialogs.showBanner — e.g. the
    /// duplicate-import "模块当前已存在") — auto-dismissed.
    @State private var bannerMessage: String?
    /// The URL-import dialog's inline validation error.
    @State private var importUrlError: String?

    /// A row-menu "编辑" target (see editTarget).
    private struct EditTarget: Identifiable, Hashable {
        let module: MitmModule
        var id: String { module.id }
    }

    var body: some View {
        Group {
            if moduleStore.modules.isEmpty {
                modulesEmptyStateView
            } else {
                modulesListView
            }
        }
        .background(ConcordTheme.pageBackground)
        .environment(\.editMode, .constant(isSorting ? .active : .inactive))
        .upstreamNavBar(title: "模块")
        .concordNavBarBackground()
        .toolbar {
            modulesToolbar
        }
        // Entry animation: while the list is empty, show the
        // loading indicator briefly, then the empty state. The id
        // re-runs the sequence when the list becomes empty (e.g.
        // the last module was just deleted).
        .task(id: moduleStore.modules.isEmpty) {
            guard moduleStore.modules.isEmpty else { return }
            emptyPhase = .loading
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard moduleStore.modules.isEmpty else { return }
            emptyPhase = .content
        }
        .navigationDestination(item: $detailModule) { module in
            MitmModuleDetailView(moduleId: module.id)
        }
        // Upstream openMitmModuleEditor pushes EditorPage
        // (module_editor.dart:48) — the row menu's 编辑 for a local
        // module, a full page push, not a sheet. The text file can
        // be missing: that renders an error page, never a blank
        // sheet (see the detail page's editor destination).
        .navigationDestination(item: $editTarget) { target in
            if let text = moduleStore.text(of: target.module) {
                MitmModuleTextEditorView(
                    module: target.module,
                    initialText: text,
                    onSaved: { saved in offerConsent(saved) },
                    pushed: true
                )
            } else {
                List {
                    Section {
                        Text("模块文本丢失，请重新导入。")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .contentMargins(.top, 40)
                .scrollContentBackground(.hidden)
                .background(ConcordTheme.pageBackground)
                .upstreamNavBar(title: target.module.name)
                .concordNavBarBackground()
            }
        }
        // Upstream mitm_modules.dart:160: URL import is an input
        // dialog (dialogs.showUrlInput), not a sheet — a centred
        // dialog here (MitmUrlInputDialog), not a native alert.
        .overlay {
            if showImportURLDialog {
                MitmUrlInputDialog(
                    title: "通过URL导入",
                    text: $urlText,
                    error: importUrlError,
                    onCancel: {
                        showImportURLDialog = false
                        importUrlError = nil
                    },
                    onSubmit: submitImportURLs
                )
            }
        }
        // Upstream _editModuleUrl (mitm_modules.dart:147): the
        // module's subscription URL is edited in a URL-input dialog
        // (dialogs.showUrlInput, title "URL") — a centred dialog
        // here (MitmUrlInputDialog), not a native alert.
        .overlay {
            if showUrlEditDialog {
                MitmUrlInputDialog(
                    title: "URL",
                    text: $urlEditText,
                    error: urlEditError,
                    onCancel: {
                        showUrlEditDialog = false
                        urlEditModule = nil
                        urlEditError = nil
                    },
                    onSubmit: { Task { await saveUrlEdit() } }
                )
            }
        }
        // Upstream openMitmModuleEditor(module: null) pushes
        // EditorPage (module_editor.dart:48) — a full page push,
        // not a sheet.
        .navigationDestination(isPresented: $showBlankEditorPage) {
            MitmModuleTextEditorView(
                module: nil,
                initialText: MitmModuleStore.blankTemplate(name: "模块"),
                onSaved: { saved in offerConsent(saved) },
                pushed: true
            )
        }
        // The consent prompt (fork `answerMitmModule`): what turning
        // the module on asks about — unreadable file, scripts,
        // skipped verification, limited clients. Cancelling records
        // the decline, so the module stops awaiting consent.
        .alert(listConsentTitle, isPresented: $showConsentAlert) {
            Button("取消", role: .cancel) {
                UpstreamHaptics.tap()
                if let module = consentModule {
                    consentModule = nil
                    Task { await moduleStore.answerConsent(module, agreed: false) }
                }
            }
            Button("开启") {
                UpstreamHaptics.tap()
                if let module = consentModule {
                    consentModule = nil
                    Task { await moduleStore.answerConsent(module, agreed: true) }
                }
            }
        } message: {
            Text(listConsentMessage)
        }
        // Upstream _MitmModuleRow._delete (mitm_modules.dart):
        // title = tip, body = deleteTip(mitmModule).
        .alert("提示", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {
                UpstreamHaptics.tap()
                deleteModule = nil
            }
            Button("删除", role: .destructive) {
                UpstreamHaptics.tap()
                if let module = deleteModule {
                    deleteModule = nil
                    Task { await moduleStore.delete(module) }
                }
            }
        } message: {
            Text("确定删除当前模块吗？")
        }
        // The confirm dialog for a failed module operation (item 7).
        .alert(listErrorTitle, isPresented: $showListErrorAlert) {
            Button("确定", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text(listErrorMessage)
        }
        .onChange(of: moduleStore.coreUnavailableCount) { _, _ in
            // A pushed detail page shows the dialog itself (its own
            // onChange); this one only fires for list-level
            // failures — imports, the row menu, the blank editor and
            // the paste sheet.
            guard detailModule == nil else { return }
            listErrorTitle = moduleStore.coreUnavailableName
            listErrorMessage = "核心未运行，请在核心启动后重试"
            showListErrorAlert = true
        }
        // The restart tip (MuYu showMitmRestartTip) is a floating
        // warning banner (upstream dialogs.showBanner), the whole
        // banner tappable → restart — not an in-list section with
        // a 重启 VPN button + ×. The transient banner (e.g. the
        // duplicate-import "模块当前已存在") shares the slot.
        .overlay(alignment: .top) {
            if showRestartTip {
                MitmFloatingBanner(
                    message: "VPN 相关配置已改动，点击重启",
                    isWarning: true,
                    isBusy: isRestartingVpn
                ) {
                    Task { await restartVpn() }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            } else if let bannerMessage {
                MitmFloatingBanner(message: bannerMessage)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
        }
    }

    /// Empty state with the upstream entry animation (v0.2.234,
    /// same pattern as Scripts in 233): three-shape loading
    /// indicator first, then cross-fade + scale 0.92→1.0 into the
    /// illustration + label, slightly above centre
    /// (Align(0, −0.2)). No description text — adding is only via
    /// the top-bar +.
    private var modulesEmptyStateView: some View {
        ZStack {
            if emptyPhase == .loading {
                MitmModulesLoadingIndicator()
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            } else {
                modulesEmptyContent
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .animation(.easeOut(duration: 0.25), value: emptyPhase)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var modulesEmptyContent: some View {
        GeometryReader { geo in
            VStack(spacing: 24) {
                MitmModulesEmptyIllustration(appeared: emptyPhase == .content)
                Text("暂无模块")
                    .font(.headline)
                    .offset(y: emptyPhase == .content ? 0 : 12)
                    .opacity(emptyPhase == .content ? 1 : 0)
                    .animation(.easeOut(duration: 0.3).delay(0.1), value: emptyPhase)
            }
            .position(x: geo.size.width / 2, y: geo.size.height * 0.4)
        }
    }

    /// The list, split out so the type-checker solves it on its
    /// own (v0.2.234, same shape as Scripts in 233): one
    /// continuous 24-radius card (first row top radius, last row
    /// bottom radius, 1pt dividers trailing indent 14) instead of
    /// insetGrouped (~10 radius).
    private var modulesListView: some View {
        List {
            ForEach(Array(moduleStore.modules.enumerated()), id: \.element.id) { index, module in
                MitmModuleRow(
                    module: module,
                    isFirst: index == 0,
                    isLast: index == moduleStore.modules.count - 1,
                    isUpdating: moduleStore.updatingIds.contains(module.id),
                    onToggle: { on in toggle(module, on: on) },
                    onDelete: {
                        deleteModule = module
                        showDeleteConfirm = true
                    },
                    onShowDetail: { detailModule = module },
                    onUpdate: { Task { await updateModule(module) } },
                    onEditUrl: {
                        urlEditModule = module
                        urlEditText = module.url ?? ""
                        urlEditError = nil
                        showUrlEditDialog = true
                    },
                    onEdit: { editTarget = EditTarget(module: module) }
                )
                .listRowBackground(rowBackground(isFirst: index == 0, isLast: index == moduleStore.modules.count - 1))
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
            .onMove { from, to in
                moveModule(from: from, to: to)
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

    /// Shows a transient top banner (upstream dialogs.showBanner)
    /// for ~2.5s, then clears it.
    private func showTransientBanner(_ message: String) {
        bannerMessage = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            if bannerMessage == message { bannerMessage = nil }
        }
    }

    /// Drag reorder (B-63): the store only exposes moveUp/moveDown
    /// (one step each), so a drag walks the module to its target
    /// one step at a time. `to` is the post-removal insertion
    /// index — the module's final index — so the loop just compares
    /// the module's current index with it.
    private func moveModule(from source: IndexSet, to destination: Int) {
        guard let from = source.first, source.count == 1,
              moduleStore.modules.indices.contains(from) else { return }
        let module = moduleStore.modules[from]
        let target = min(max(destination, 0), moduleStore.modules.count - 1)
        Task {
            while let current = moduleStore.modules.firstIndex(where: { $0.id == module.id }), current != target {
                if current < target {
                    await moduleStore.moveDown(module)
                } else {
                    await moduleStore.moveUp(module)
                }
            }
        }
    }

    /// The row menu's 更新 (upstream _updateModule): re-downloads
    /// the module, then offers the consent prompt when it awaits
    /// it. A download failure surfaces in the error dialog; the
    /// core-down case fires from the store's coreUnavailableCount
    /// onChange too — same title and message.
    private func updateModule(_ module: MitmModule) async {
        if let updated = await moduleStore.update(module) {
            offerConsent(updated)
        } else if let error = moduleStore.lastError {
            listErrorTitle = module.name
            listErrorMessage = error
            showListErrorAlert = true
        }
    }

    /// Saves the URL-edit dialog (upstream _editModuleUrl):
    /// validates like showUrlInput (empty → "值不能为空", not a URL
    /// → "值必须为URL"), returns silently when unchanged, then
    /// moves the module with changeUrl and offers the consent prompt
    /// when it awaits it. A validation failure keeps the centred
    /// dialog open with the error inline under the field; a
    /// duplicate closes it and shows the "模块当前已存在" banner
    /// (upstream _editModuleUrl shows the banner and returns); the
    /// core-down case is the store event's confirm dialog instead,
    /// so the dialog just closes.
    private func saveUrlEdit() async {
        guard let module = urlEditModule else { return }
        let url = urlEditText.trimmingCharacters(in: .whitespacesAndNewlines)
        if url.isEmpty {
            urlEditError = "值不能为空"
            return
        }
        if !isMitmModuleURL(url) {
            urlEditError = "值必须为URL"
            return
        }
        if url == module.url {
            showUrlEditDialog = false
            urlEditModule = nil
            urlEditError = nil
            return
        }
        if let updated = await moduleStore.changeUrl(module, url: url) {
            showUrlEditDialog = false
            urlEditModule = nil
            urlEditError = nil
            offerConsent(updated)
        } else if let error = moduleStore.lastError {
            if error == "核心未运行，请在核心启动后重试" {
                showUrlEditDialog = false
                urlEditModule = nil
                urlEditError = nil
            } else if error == "模块当前已存在" {
                showUrlEditDialog = false
                urlEditModule = nil
                urlEditError = nil
                showTransientBanner("模块当前已存在")
            } else {
                // Download failure: the dialog stays open with the
                // error inline under the field.
                urlEditError = error
            }
        }
    }

    @ToolbarContentBuilder
    private var modulesToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            // B-62: the + menu's 3 items carry icons (upstream
            // mitm_modules.dart:246-274 — compose / cloudDownload /
            // importFile); the white circle is gone with the shared
            // component. B-63: >1 module → sort glyph (canSort);
            // the + menu is a Menu, so it cannot share the tonal
            // capsule (UpstreamBarButtonGroup takes plain actions
            // only) — both stay bare icons.
            // v0.2.198: the + menu takes its OWN tonal pill via
            // tonal: true (painted inside the label — a background
            // on the Menu container does not render in a toolbar).
            // User request, IMG_1509; the sort button stays bare.
            UpstreamBarButtonMenu(systemName: "plus", label: "导入模块", tonal: true) {
                Button {
                    UpstreamHaptics.tap()
                    showBlankEditorPage = true
                } label: {
                    Label("新建模块", systemImage: "square.and.pencil")
                }
                Button {
                    UpstreamHaptics.tap()
                    urlText = ""
                    importUrlError = nil
                    showImportURLDialog = true
                } label: {
                    Label("通过URL导入", systemImage: "cloud.download")
                }
                Button {
                    UpstreamHaptics.tap()
                    FileImportPresenter.shared.present { url in
                        handleModulePickedFile(.success(url))
                    }
                } label: {
                    Label("通过文件导入", systemImage: "doc.badge.plus")
                }
            }
        }
        if moduleStore.modules.count > 1 {
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButton(systemName: "line.3.horizontal.decrease", label: "排序") {
                    isSorting.toggle()
                }
            }
        }
    }

    /// The prompt for the module the consent alert is asking about.
    private var listConsentTitle: String {
        consentModule.flatMap { moduleStore.consentPrompt(for: $0)?.title } ?? "启用此模块？"
    }

    private var listConsentMessage: String {
        consentModule.flatMap { moduleStore.consentPrompt(for: $0)?.message } ?? ""
    }

    /// Offers the consent prompt for a module that awaits it (fork
    /// `offerMitmModule`): fresh imports, editor saves and updates
    /// land here; anything else is asked when the module is enabled
    /// via its toggle.
    private func offerConsent(_ module: MitmModule?) {
        guard let module, moduleStore.awaitsConsent(module) else { return }
        consentModule = module
        showConsentAlert = true
    }

    private func toggle(_ module: MitmModule, on: Bool) {
        if on, moduleStore.consentPrompt(for: module) != nil {
            // Asks about something — a script it declares, skipped
            // verification, limited clients, or a file that cannot
            // be read (7140e37): ask first instead of enabling
            // blindly.
            consentModule = module
            showConsentAlert = true
            return
        }
        Task {
            await moduleStore.setEnabled(module, on: on)
            showRestartTipIfNeeded()
        }
    }

    /// MuYu showMitmRestartTip's gate, on iOS: only when the VPN
    /// is running and MITM is on (the tip's tap restarts it).
    private func showRestartTipIfNeeded() {
        if tunnelManager.isRunning && settingsStore.mitmEnabled {
            showRestartTip = true
        }
    }

    /// Restarts the tunnel (stop, then start) and clears the tip.
    private func restartVpn() async {
        isRestartingVpn = true
        defer { isRestartingVpn = false }
        await tunnelManager.stop()
        do {
            try await tunnelManager.start()
            showRestartTip = false
        } catch {
            moduleStore.lastError = "重启 VPN 失败：\(error.localizedDescription)"
        }
    }

    /// The URL-import dialog's 提交 (upstream _importFromUrl):
    /// validates like showUrlInput (empty → "值不能为空", no URL
    /// in the text → "值必须为URL") with the error inline under
    /// the field, then imports. The dialog closes on submit — a
    /// duplicate-only import shows the "模块当前已存在" banner
    /// (upstream _importFromUrl), a download failure the error
    /// dialog.
    private func submitImportURLs() {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            importUrlError = "值不能为空"
            return
        }
        if mitmModuleUrls(trimmed).isEmpty {
            importUrlError = "值必须为URL"
            return
        }
        showImportURLDialog = false
        importUrlError = nil
        Task { await importURLs() }
    }

    /// Imports every URL on its own line, skipping ones already
    /// installed (FlClash mitm_modules.dart:174-205), then offers
    /// script consent for any newly imported module that awaits it
    /// (FlClash :206 — consent right after import, not only when
    /// the module is later enabled).
    private func importURLs() async {
        let lines = urlText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return }
        urlText = ""
        let beforeIDs = Set(moduleStore.modules.map(\.id))
        // Audit B41: dedup on the URL the link names, not the raw
        // line — an install link (surge://…) never equals the
        // http(s) URL the import stores, so it imported twice.
        let existingURLs = Set(moduleStore.modules.compactMap(\.url))
        var imported = 0
        var duplicates = 0
        for line in lines {
            let extracted = mitmModuleUrls(line).first ?? line
            if existingURLs.contains(extracted) {
                duplicates += 1
                continue
            }
            await moduleStore.addFromURL(line)
            if moduleStore.lastError == nil { imported += 1 }
        }
        if imported == 0 {
            if duplicates == lines.count {
                showTransientBanner("模块当前已存在")
            } else if let error = moduleStore.lastError {
                listErrorTitle = "通过URL导入"
                listErrorMessage = error
                showListErrorAlert = true
            }
        }
        offerConsentForNewModules(beforeIDs: beforeIDs)
    }

    /// Module file import (v0.2.186): the old .fileImporter
    /// handler, unchanged — only the delivery changed (see the
    /// FileImportPresenter call at the "通过文件导入" button).
    private func handleModulePickedFile(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                moduleStore.lastError = "读取模块文件失败：不是 UTF-8 文本"
                return
            }
            Task { await importFile(text: text, fileName: url.lastPathComponent) }
        case .failure(let error):
            moduleStore.lastError = "选择文件失败：\(error.localizedDescription)"
        }
    }

    private func importFile(text: String, fileName: String) async {
        let beforeIDs = Set(moduleStore.modules.map(\.id))
        await moduleStore.addFromText(text, fileName: fileName)
        offerConsentForNewModules(beforeIDs: beforeIDs)
    }

    /// FlClash offerMitmScripts: a freshly imported module that
    /// awaits consent asks for it immediately.
    private func offerConsentForNewModules(beforeIDs: Set<String>) {
        let fresh = moduleStore.modules.filter { !beforeIDs.contains($0.id) }
        if let awaiting = fresh.first(where: { moduleStore.awaitsConsent($0) }) {
            consentModule = awaiting
            showConsentAlert = true
        }
    }
}

/// Empty-state entry animation phase (v0.2.234, same as Scripts
/// in 233).
private enum MitmModulesEmptyPhase {
    case loading
    case content
}

/// The three-shape loading indicator (v0.2.234, upstream
/// ActivityIndicator.page — same as Scripts in 233): circle /
/// gear / rounded square, each jumping 30pt on a 1200ms loop,
/// staggered 1/6, with a 44×6 bar under each (primary 40%). The
/// whole indicator scales in over 240ms.
private struct MitmModulesLoadingIndicator: View {
    @State private var bounce = false

    var body: some View {
        HStack(alignment: .top, spacing: 52) {
            ForEach(0..<3) { index in
                VStack(spacing: 12) {
                    shape(for: index)
                        .offset(y: bounce ? -30 : 0)
                        .animation(
                            .timingCurve(0.3, 0, 0.3, 1, duration: 1.2).repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.2),
                            value: bounce
                        )
                    RoundedRectangle(cornerRadius: 3)
                        .fill(ConcordTheme.accent.opacity(0.4))
                        .frame(width: 44, height: 6)
                }
            }
        }
        .frame(width: 160, height: 160)
        .scaleEffect(bounce ? 1 : 0.6)
        .animation(.timingCurve(0.3, 0, 0.3, 1, duration: 0.24), value: bounce)
        .onAppear { bounce = true }
    }

    @ViewBuilder
    private func shape(for index: Int) -> some View {
        switch index {
        case 0:
            Circle()
                .fill(ConcordTheme.accent)
                .frame(width: 40, height: 40)
        case 1:
            Cookie12Shape()
                .fill(ConcordTheme.accent)
                .frame(width: 40, height: 40)
        default:
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(ConcordTheme.accent)
                .frame(width: 40, height: 40)
        }
    }
}

/// The empty-state illustration (v0.2.234, upstream
/// EmptyIllustration — same pattern as Scripts in 233, but the
/// blob is the blue scalloped Cookie12Shape the video shows):
/// 160pt scalloped blob, primary 15% fill, blue `</>` glyph, 4
/// blue decorations (dot, dot, dash, ×) entering one by one over
/// ~900ms once `appeared` flips.
private struct MitmModulesEmptyIllustration: View {
    var appeared: Bool

    var body: some View {
        ZStack {
            Cookie12Shape()
                .fill(ConcordTheme.accent.opacity(0.15))
                .frame(width: 160, height: 160)
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(ConcordTheme.accent)
            decoration(Circle().fill(ConcordTheme.accent).frame(width: 14, height: 14), offset: CGPoint(x: -88, y: -92), delay: 0.15)
            decoration(Circle().fill(ConcordTheme.accent).frame(width: 8, height: 8), offset: CGPoint(x: -108, y: -32), delay: 0.3)
            decoration(RoundedRectangle(cornerRadius: 2).fill(ConcordTheme.accent).frame(width: 18, height: 4).rotationEffect(.degrees(-30)), offset: CGPoint(x: 84, y: -88), delay: 0.45)
            decoration(Text("×").font(.system(size: 22, weight: .bold)), offset: CGPoint(x: 92, y: 64), delay: 0.6)
        }
        .frame(width: 220, height: 220)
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

/// The centred URL-input dialog (upstream dialogs.showUrlInput →
/// showCommonDialog InputDialog): title, a grey-filled field with
/// placeholder "URL", a red inline error under the field, and
/// 取消 (grey pill) / 提交 (blue pill) buttons. The field stays
/// multi-line: URL import takes one link per line (surge:// /
/// loon:// install links included).
private struct MitmUrlInputDialog: View {
    let title: String
    @Binding var text: String
    var error: String?
    var onCancel: () -> Void
    var onSubmit: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture { onCancel() }
            VStack(alignment: .leading, spacing: 16) {
                Text(title)
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .center)
                TextField("URL", text: $text, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                if let error {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                HStack(spacing: 12) {
                    Button("取消") {
                        onCancel()
                    }
                    .font(.headline)
                    .foregroundStyle(Color(.label))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color(.systemGray5), in: Capsule())
                    .buttonStyle(UpstreamTintButtonStyle())
                    Button("提交") {
                        onSubmit()
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(ConcordTheme.accent, in: Capsule())
                    .buttonStyle(UpstreamTintButtonStyle())
                }
            }
            .padding(20)
            .frame(maxWidth: 320)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(radius: 16)
            .padding(.horizontal, 32)
        }
    }
}

/// A floating top banner (upstream dialogs.showBanner via
/// BannerHost): a card on the page surface, whole-banner tappable
/// when it has an action (the restart tip restarts the VPN; the
/// transient duplicate banner has none). No press effect of its
/// own (showBanner); the tap still fires a light haptic.
private struct MitmFloatingBanner: View {
    let message: String
    var isWarning: Bool = false
    var isBusy: Bool = false
    var onTap: (() -> Void)? = nil

    var body: some View {
        Group {
            if let onTap {
                Button {
                    UpstreamHaptics.tap()
                    onTap()
                } label: {
                    bannerContent
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
            } else {
                bannerContent
            }
        }
    }

    private var bannerContent: some View {
        HStack(spacing: 8) {
            if isWarning {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Text(message)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isWarning ? .orange : Color(.label))
                .multilineTextAlignment(.leading)
            Spacer()
            if isBusy {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 2)
    }
}

// MARK: - One module row

private struct MitmModuleRow: View {
    let module: MitmModule
    /// v0.2.234: position in the continuous card (first row top
    /// radius, last row bottom radius + no divider after it).
    let isFirst: Bool
    let isLast: Bool
    /// v0.2.234: while an update is in flight the trailing toggle
    /// is a 24pt spinner and the long-press menu is disabled
    /// (upstream _MitmModuleRow isUpdating).
    let isUpdating: Bool
    let onToggle: (Bool) -> Void
    let onDelete: () -> Void
    /// Opens the module detail page (B-64: a row tap pushes the
    /// detail page, upstream mitm_modules.dart:280-320 — the
    /// in-place expansion is gone).
    let onShowDetail: () -> Void
    /// The long-press menu's 更新: re-downloads the module.
    let onUpdate: () -> Void
    /// The long-press menu's URL: edits the subscription URL.
    let onEditUrl: () -> Void
    /// The long-press menu's 编辑: opens the text editor.
    let onEdit: () -> Void

    var body: some View {
        // v0.2.234: while an update is in flight the long-press
        // menu is disabled (upstream _MitmModuleRow — the menu is
        // null while updating).
        Group {
            if isUpdating {
                rowContent
            } else {
                rowContent.contextMenu {
                    rowContextMenu
                }
            }
        }
    }

    private var rowContent: some View {
        VStack(spacing: 0) {
            // v0.2.68 (MuYu): collapsed row = name + "远程"/"本地"
            // subtitle + toggle on the RIGHT.
            HStack(spacing: 10) {
                Button(action: onShowDetail) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(module.name)
                            .font(.body)
                            .foregroundStyle(Color(.label))
                            .lineLimit(1)
                        Text(module.url != nil ? "远程" : "本地")
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    }
                }
                .buttonStyle(UpstreamInkButtonStyle(revealDelay: .milliseconds(150)))
                Spacer()
                if isUpdating {
                    ProgressView()
                        .frame(width: 24, height: 24)
                } else {
                    Toggle("", isOn: Binding(
                        get: { module.enabled },
                        set: { onToggle($0) }
                    ))
                    .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    .labelsHidden()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 62)
            // B-65: no swipe-to-delete — deletion lives in the
            // long-press menu only.
            if !isLast {
                UpstreamDivider(leading: 16, trailing: 14)
            }
        }
    }

    /// The long-press menu (upstream _MitmModuleRow
    /// ContextMenuRegion): remote modules 更新 / URL / 删除, local
    /// modules 编辑 / 删除 — with icons (B-66).
    @ViewBuilder
    private var rowContextMenu: some View {
        if module.url != nil {
            Button {
                UpstreamHaptics.tap()
                onUpdate()
            } label: {
                Label("更新", systemImage: "arrow.clockwise")
            }
            Button {
                UpstreamHaptics.tap()
                onEditUrl()
            } label: {
                Label("URL", systemImage: "link")
            }
        } else {
            Button {
                UpstreamHaptics.tap()
                onEdit()
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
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

// MARK: - Detail view

struct MitmModuleDetailView: View {
    let moduleId: String

    @EnvironmentObject private var moduleStore: MitmModuleStore
    @EnvironmentObject private var client: ConcordClient
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var tunnelManager: TunnelManager

    @State private var showEditorPage = false
    @State private var showConsent = false
    /// A script run's output (upstream _runScript shows it in a
    /// dialog titled with the script name, not an in-page
    /// section).
    @State private var runOutputTitle = ""
    @State private var runOutputMessage = ""
    @State private var showRunOutputAlert = false
    @State private var runningScript: String?
    /// Transient top banner (upstream dialogs.showBanner — e.g. the
    /// duplicate-URL "模块当前已存在") — auto-dismissed.
    @State private var bannerMessage: String?
    /// The core's live status for this module (mitm.moduleStatus,
    /// B-71 resources section) — fetched with the core parse.
    @State private var moduleStatus: ConcordMitmModuleStatus?
    /// The 来源区 update row's spinner (B-73).
    @State private var isUpdatingModule = false
    @State private var coreContent: MitmModuleContent?
    /// MuYu's restart tip (see the list view): shown after the
    /// module is switched while the VPN runs with MITM on.
    @State private var showRestartTip = false
    @State private var isRestartingVpn = false
    /// Attachments (local modules only): file import + detach
    /// confirm state.
    @State private var detachAttachment: String?
    @State private var showDetachConfirm = false
    /// The confirm dialog for a module operation that failed
    /// (upstream safeRun silence:false): title = module name,
    /// content = the failure — the core tip sentence when the core
    /// is down, the store's lastError otherwise. Ticked by the
    /// store's coreUnavailableCount, so edit (editor page),
    /// setArguments and update failures all surface here.
    @State private var detailErrorTitle = ""
    @State private var detailErrorMessage = ""
    @State private var showDetailErrorAlert = false
    /// The 来源 row's URL editor (upstream _editModuleUrl): the
    /// module being moved and its new URL text.
    @State private var urlEditModule: MitmModule?
    @State private var urlEditText = ""
    @State private var urlEditError: String?
    @State private var showUrlEditDialog = false

    private var module: MitmModule? {
        moduleStore.modules.first { $0.id == moduleId }
    }

    private var content: MitmModuleContent? {
        module.flatMap { moduleStore.parsedContent(for: $0) }
    }

    /// The content shown: the core's parse when the tunnel is
    /// running (mitm.readModule), the Swift parser's otherwise.
    private var shownContent: MitmModuleContent? {
        coreContent ?? content
    }

    var body: some View {
        List {
            detailInfoSection
            localAttachmentsSection
            parsedContentSection
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .contentMargins(.top, 40)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        .listStyle(.insetGrouped)
        .upstreamNavBar(title: module?.name ?? "模块")
        .concordNavBarBackground()
        .task(id: moduleId) {
            coreContent = nil
            moduleStatus = nil
            if let module, client.mode == .live, tunnelManager.isRunning {
                coreContent = await moduleStore.coreParsedContent(for: module)
                // B-71: the resources section reads the core's
                // per-resource state; gated like every mitm.*
                // call (live + VPN up + MITM on).
                if settingsStore.mitmEnabled {
                    if let list = try? await client.mitmModuleStatus() {
                        moduleStatus = list.modules.first { $0.name == module.name }
                    }
                }
            }
        }
        // Upstream openMitmModuleEditor pushes EditorPage
        // (module_editor.dart:83) — a full page push, not a sheet.
        // The text file can be missing (text(of:) returns nil):
        // that renders an error page, never a blank sheet — the
        // old .sheet(isPresented:) body had no else, so a missing
        // text file showed an empty sheet with no way out.
        .navigationDestination(isPresented: $showEditorPage) {
            if let module, let text = moduleStore.text(of: module) {
                MitmModuleTextEditorView(
                    module: module,
                    initialText: text,
                    onSaved: { saved in
                        if let saved, moduleStore.awaitsConsent(saved) {
                            showConsent = true
                        }
                    },
                    pushed: true
                )
            } else {
                List {
                    Section {
                        Text("模块文本丢失，请重新导入。")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .contentMargins(.top, 40)
                .scrollContentBackground(.hidden)
                .background(ConcordTheme.pageBackground)
                .upstreamNavBar(title: module?.name ?? "模块")
                .concordNavBarBackground()
            }
        }
        // v0.2.186: the attachment file is picked through
        // FileImportPresenter (v0.2.177) — SwiftUI's .fileImporter
        // orphans its coordinator here, so the pick never fires.
        // handleAttachmentPickedFile is unchanged, see below.
        .alert("移除附件", isPresented: $showDetachConfirm) {
            Button("取消", role: .cancel) {
                UpstreamHaptics.tap()
                detachAttachment = nil
            }
            Button("移除", role: .destructive) {
                UpstreamHaptics.tap()
                if let module, let name = detachAttachment {
                    detachAttachment = nil
                    Task { await moduleStore.detachAttachment(module, name: name) }
                }
            }
        } message: {
            Text("移除附件“\(detachAttachment ?? "")”？引用它的 Map Local 行会失效。")
        }
        // Same consent prompt as the list (fork `answerMitmModule`).
        // Cancelling records the decline, so the module stops
        // awaiting consent.
        .alert(detailConsentTitle, isPresented: $showConsent) {
            Button("取消", role: .cancel) {
                UpstreamHaptics.tap()
                if let module {
                    Task { await moduleStore.answerConsent(module, agreed: false, content: shownContent) }
                }
            }
            Button("开启") {
                UpstreamHaptics.tap()
                if let module {
                    Task { await moduleStore.answerConsent(module, agreed: true, content: shownContent) }
                }
            }
        } message: {
            Text(detailConsentMessage)
        }
        // The confirm dialog for a failed module operation (item 7).
        .alert(detailErrorTitle, isPresented: $showDetailErrorAlert) {
            Button("确定", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text(detailErrorMessage)
        }
        // A script run's output (upstream _runScript): a dialog
        // titled with the script name.
        .alert(runOutputTitle, isPresented: $showRunOutputAlert) {
            Button("确定", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text(runOutputMessage)
        }
        .onChange(of: moduleStore.coreUnavailableCount) { _, _ in
            detailErrorTitle = moduleStore.coreUnavailableName
            detailErrorMessage = "核心未运行，请在核心启动后重试"
            showDetailErrorAlert = true
        }
        // Upstream _editModuleUrl (mitm_modules.dart:147): the
        // module's subscription URL is edited in a URL-input dialog
        // (dialogs.showUrlInput, title "URL") — a centred dialog
        // here (MitmUrlInputDialog), not a native alert.
        .overlay {
            if showUrlEditDialog {
                MitmUrlInputDialog(
                    title: "URL",
                    text: $urlEditText,
                    error: urlEditError,
                    onCancel: {
                        showUrlEditDialog = false
                        urlEditModule = nil
                        urlEditError = nil
                    },
                    onSubmit: { Task { await saveUrlEdit() } }
                )
            }
        }
        // The restart tip (MuYu showMitmRestartTip) is a floating
        // warning banner (upstream dialogs.showBanner), the whole
        // banner tappable → restart — not an in-list section with
        // a 重启 VPN button + ×. The transient banner (e.g. the
        // duplicate-URL "模块当前已存在") shares the slot.
        .overlay(alignment: .top) {
            if showRestartTip {
                MitmFloatingBanner(
                    message: "VPN 相关配置已改动，点击重启",
                    isWarning: true,
                    isBusy: isRestartingVpn
                ) {
                    Task { await restartVpn() }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            } else if let bannerMessage {
                MitmFloatingBanner(message: bannerMessage)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
        }
    }

    /// Shows a transient top banner (upstream dialogs.showBanner)
    /// for ~2.5s, then clears it.
    private func showTransientBanner(_ message: String) {
        bannerMessage = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            if bannerMessage == message { bannerMessage = nil }
        }
    }

    /// The info section (enabled toggle, description, source, last
    /// update), as its own section so the detail body stays small
    /// enough to type-check (v0.2.86: the ~180-line detail body was
    /// already over the 150-line risk limit before Batch 2 added
    /// to it).
    @ViewBuilder
    private var detailInfoSection: some View {
        if let module {
            // FlClash mitm_modules.dart detail build: the
            // enabled toggle is the first section, its footer
            // the about text (description + system tip).
            // Upstream toggle title is `enabled` = 已开启.
            Section {
                Toggle("已开启", isOn: Binding(
                    get: { module.enabled },
                    set: { on in toggleDetail(module, on: on) }
                ))
                .toggleStyle(UpstreamToggleStyle())
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if !module.description.isEmpty {
                        Text(module.description)
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    }
                    if let tip = module.systemTip {
                        Text(tip)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    if let message = moduleStore.applyMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    }
                }
            }
            Section("来源") {
                if let url = module.url {
                    // Upstream _sourceItems: the 来源 row opens the
                    // URL editor when the module is remote.
                    Button(action: {
                        urlEditModule = module
                        urlEditText = url
                        urlEditError = nil
                        showUrlEditDialog = true
                    }) {
                        LabeledContent("来源", value: url)
                    }
                    .buttonStyle(UpstreamInkButtonStyle(revealDelay: .milliseconds(150)))
                    // B-73: the remote module's 更新 lives in the
                    // 来源区 (upstream mitm_modules.dart:526-537),
                    // with a trailing spinner while updating.
                    Button {
                        Task { await updateDetailModule() }
                    } label: {
                        HStack {
                            Text("更新")
                                .foregroundStyle(Color(.label))
                            Spacer()
                            if isUpdatingModule {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                    }
                    .buttonStyle(UpstreamInkButtonStyle(revealDelay: .milliseconds(150)))
                    .disabled(moduleStore.isBusy)
                } else {
                    LabeledContent("来源", value: "本地")
                    // B-69: the edit row exists for local modules
                    // only (upstream mitm_modules.dart:515-524) —
                    // a remote module has no "编辑原文" entry.
                    Button("编辑原文") { showEditorPage = true }
                        .foregroundStyle(Color(.label))
                        // v0.2.218 P2-6: ListItem ink row — Ink.
                        .buttonStyle(UpstreamInkButtonStyle(revealDelay: .milliseconds(150)))
                }
                LabeledContent("上次更新", value: ConcordRelativeTime.string(since: module.lastUpdateTime))
            }
        }
    }

    /// Local-file attachments (FlClash mitm_modules.dart:629-633,
    /// local modules only), as its own section so the detail body
    /// stays small enough to type-check (v0.2.85 CI run #241).
    @ViewBuilder
    private var localAttachmentsSection: some View {
        if let module, module.url == nil {
            Section {
                let attachments = moduleStore.attachments(of: module)
                ForEach(attachments, id: \.self) { name in
                    HStack {
                        Text(name)
                            .font(.system(.caption, design: .monospaced))
                        Spacer()
                    }
                    // B-74: attachment deletion is a long-press menu
                    // — no visible red trash button per row.
                    .contextMenu {
                        Button(role: .destructive) {
                            UpstreamHaptics.tap()
                            detachAttachment = name
                            showDetachConfirm = true
                        } label: {
                            Label("移除附件", systemImage: "trash")
                        }
                    }
                }
                Button("添加本地文件") {
                    // v0.2.186: picked through FileImportPresenter
                    // (v0.2.177) — SwiftUI's .fileImporter orphans
                    // its coordinator here, so the pick never fires.
                    FileImportPresenter.shared.present { url in
                        handleAttachmentPickedFile(.success(url))
                    }
                }
                    .foregroundStyle(Color(.label))
                    // v0.2.218 P2-6: List section row — Ink.
                    .buttonStyle(UpstreamInkButtonStyle(revealDelay: .milliseconds(150)))
            } header: {
                Text("附件")
            } footer: {
                // Upstream mitmAttachmentsDesc.
                Text("行内按文件名引用附件，如 script-path=a.js。")
                    .font(.footnote)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
        }
    }

    /// The parsed content, arguments and per-line script runner, as
    /// its own section so the detail body stays small enough to
    /// type-check (v0.2.85 CI run #241). The nested `if let module`
    /// keeps the "text lost" else branch firing only when a module
    /// exists but its content is nil — exactly as before.
    @ViewBuilder
    private var parsedContentSection: some View {
        if let module {
            if let content = shownContent {
                // Upstream MitmModuleView order (mitm_modules.dart):
                // 参数 / 资源 / 网络设置 / 规则 — arguments and
                // network come before the rules lists.
                if !content.arguments.isEmpty {
                    MitmModuleArgumentsSection(
                        module: module,
                        arguments: content.arguments,
                        onAwaitingConsent: { showConsent = true },
                        onSaveError: { error in
                            detailErrorTitle = module.name
                            detailErrorMessage = error
                            showDetailErrorAlert = true
                        }
                    )
                }

                moduleResourcesSection(content: content)

                // FlClash mitm_modules.dart:803: the network
                // changes this module asks for (from its parsed
                // content), with the upstream risk footer. A later
                // ENABLED module that replaces a change is named
                // (upstream MitmNetworkChange.replacedBy,
                // providers/mitm.dart:492 — the LAST replacer).
                if !content.network.isEmpty {
                    Section {
                        ForEach(Array(networkChanges(of: content.network).enumerated()), id: \.offset) { _, change in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(change.title)
                                    .font(.body)
                                Text(change.subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            }
                        }
                    } header: {
                        Text("网络设置")
                    } footer: {
                        Text("启用时会覆盖下列网络设置。")
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    }
                }

                Section {
                    linesRow(title: "主机名", key: "hostname", section: "mitm", lines: content.insertedHostname + content.hostname, content: content)
                    linesRow(title: "URL 重写", key: "url-rewrite", section: "url rewrite", lines: content.urlRewrite, content: content)
                    linesRow(title: "Header 重写", key: "header-rewrite", section: "header rewrite", lines: content.headerRewrite, content: content)
                    linesRow(title: "Body 重写", key: "body-rewrite", section: "body rewrite", lines: content.bodyRewrite, content: content)
                    linesRow(title: "本地映射", key: "map-local", section: "map local", lines: content.mapLocal, content: content)
                    linesRow(title: "请求体替换", key: "request-body-mock", section: "request body mock", lines: content.requestBodyMock, content: content)
                    linesRow(title: "不校验证书的主机", key: nil, section: "mitm", lines: content.skipVerifyHostname, content: content)
                    // Upstream _linesItem: the client-address list
                    // carries the TUN note (mitmClientSourceTunTip).
                    linesRow(title: "客户端地址", key: nil, section: "mitm", lines: content.clientSourceAddress, content: content, note: "开启 TUN 时，需包含 TUN 地址才能解密本机应用。")
                    linesRow(title: "脚本", key: "script", section: "script", lines: content.script, content: content)
                    linesRow(title: "分流规则", key: "rules", section: "rule", lines: content.rules, content: content, note: extendedMatchingNote(for: content))
                    if !content.skipped.isEmpty {
                        NavigationLink {
                            MitmModuleSkippedView(skipped: content.skipped).concordNavBarBackground().modifier(FullScreenDragBack())
                        } label: {
                            HStack {
                                Text("忽略的行")
                                Spacer()
                                Text("\(content.skipped.count) 项")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            }
                        }
                        // v0.2.234: no buttonStyle today, only the
                        // system List highlight — pure Ink like the
                        // lines rows (revealDelay 150ms, radius 24).
                        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
                    }
                } header: {
                    Text("规则")
                }
            } else {
                Section {
                    Text("模块文本丢失，请重新导入。")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    /// Upstream mitmModuleNetworkChanges (providers/mitm.dart:492)
    /// + mitmNetworkChangeTitle / mitmNetworkChangeValue
    /// (module_editor.dart:19-55): the module's network changes as
    /// title / subtitle rows. A change is "replaced" by the LAST
    /// later ENABLED module whose network replaces it
    /// (MitmNetworkChange.replacedBy, mitm_network.dart:237).
    /// `overridesYours` is NOT computed: it needs the profile's DNS
    /// overrides mapped onto these keys, which is too risky for
    /// this batch — the footer warning covers it.
    private func networkChanges(of network: MitmModuleNetwork) -> [(title: String, subtitle: String)] {
        var rows: [(title: String, subtitle: String)] = []
        // The later ENABLED modules, in list order, with their
        // parsed networks (Swift parse — the core parse exists only
        // for the shown module).
        var later: [(name: String, network: MitmModuleNetwork)] = []
        if let module {
            var pastSelf = false
            for other in moduleStore.modules {
                if other.id == module.id { pastSelf = true; continue }
                guard pastSelf, other.enabled else { continue }
                guard let parsed = moduleStore.parsedContent(for: other), !parsed.network.isEmpty else { continue }
                later.append((name: other.name, network: parsed.network))
            }
        }
        func replacedBy(key: String, domain: String? = nil) -> String? {
            var found: String?
            for other in later {
                let replaces: Bool
                if let domain {
                    let entries = key == "nameserver-policy" ? other.network.nameserverPolicy : other.network.hosts
                    replaces = entries.contains(where: { $0.domain == domain })
                } else {
                    replaces = other.network.editOf(key)?.replace == true
                }
                if replaces { found = other.name }
            }
            return found
        }
        func subtitle(value: String, key: String, domain: String? = nil) -> String {
            if let name = replacedBy(key: key, domain: domain) {
                return "\(value)\n已被模块 \(name) 覆盖"
            }
            return value
        }
        func editValue(_ edit: MitmListEdit) -> String {
            if edit.replace {
                return "替换为 \(edit.values.joined(separator: ", "))"
            }
            var parts: [String] = []
            if !edit.before.isEmpty {
                parts.append("在前面添加 \(edit.before.joined(separator: ", "))")
            }
            if !edit.after.isEmpty {
                parts.append("添加 \(edit.after.joined(separator: ", "))")
            }
            return parts.joined(separator: "\n")
        }
        func addEdit(title: String, key: String, edit: MitmListEdit?) {
            guard let edit else { return }
            rows.append((title: title, subtitle: subtitle(value: editValue(edit), key: key)))
        }
        addEdit(title: "Nameserver", key: "dns-server", edit: network.nameserver)
        addEdit(title: "Default Nameserver", key: "default-nameserver", edit: network.defaultNameserver)
        addEdit(title: "Fake-IP过滤", key: "fake-ip-filter", edit: network.fakeIpFilter)
        for entry in network.nameserverPolicy {
            let value = "\(entry.domain) → \(entry.values.joined(separator: ", "))"
            rows.append((title: "Nameserver Policy", subtitle: subtitle(value: value, key: "nameserver-policy", domain: entry.domain)))
        }
        for entry in network.hosts {
            let value = "\(entry.domain) → \(entry.values.joined(separator: ", "))"
            rows.append((title: "Hosts", subtitle: subtitle(value: value, key: "hosts", domain: entry.domain)))
        }
        if !network.routeAddress.isEmpty {
            let value = "添加 \(network.routeAddress.joined(separator: ", "))"
            rows.append((title: "路由地址", subtitle: subtitle(value: value, key: "route-address")))
        }
        addEdit(title: "排除路由地址", key: "route-exclude-address", edit: network.routeExcludeAddress)
        addEdit(title: "排除域名", key: "bypass-domain", edit: network.bypassDomain)
        return rows
    }

    /// The resources section (B-71, upstream
    /// mitm_modules.dart:672-712): one row per remote resource —
    /// kind + state + URL (+ file / fetch error) from the core's
    /// module status when the VPN is up, plain URL rows from the
    /// parsed content otherwise. There is no "获取资源" row: the
    /// store has no resources-only fetch (update() re-downloads
    /// the whole module text), so it is skipped, not faked.
    @ViewBuilder
    private func moduleResourcesSection(content: MitmModuleContent) -> some View {
        let urls = content.resourceUrls.sorted()
        let live = moduleStatus?.resources ?? []
        if !urls.isEmpty || !live.isEmpty {
            Section("远程文件") {
                if !live.isEmpty {
                    ForEach(Array(live.enumerated()), id: \.offset) { _, resource in
                        resourceStatusRow(resource)
                    }
                } else {
                    ForEach(urls, id: \.self) { url in
                        Text(url)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    }
                }
            }
        }
    }

    private func resourceStatusRow(_ resource: ConcordMitmModuleResourceStatus) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(resourceKindLabel(resource.kind))
                    .font(.footnote).fontWeight(.semibold)
                Text(resourceStateLabel(resource.state))
                    .font(.footnote)
                    .foregroundStyle(resourceStateColor(resource.state))
                if !resource.lines.isEmpty {
                    Text("行 \(resource.lines.map(String.init).joined(separator: "、"))")
                        .font(.footnote).foregroundStyle(ConcordTheme.onSurfaceVariant)
                }
            }
            Text(resource.url)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                .lineLimit(2)
            if let file = resource.file, !file.isEmpty {
                Text("已存为 \(file)")
                    .font(.footnote).foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
            if let error = resource.error {
                Text("拉取失败（\(error.reason)\(error.status.map { " \($0)" } ?? "")）：\(error.detail)")
                    .font(.footnote).foregroundStyle(.orange)
            }
        }
    }

    private func resourceKindLabel(_ kind: String) -> String {
        switch kind {
        case "script": return "脚本"
        case "map-local": return "本地映射"
        case "jq": return "jq"
        default: return kind
        }
    }

    private func resourceStateLabel(_ state: String) -> String {
        switch state {
        case "ok": return "已就绪"
        case "fetching": return "拉取中…"
        case "failed": return "失败"
        case "missing": return "缺失"
        default: return state
        }
    }

    private func resourceStateColor(_ state: String) -> Color {
        switch state {
        case "ok": return Color.green
        case "failed", "missing": return Color.orange
        default: return Color.secondary
        }
    }

    /// The 来源区 update action (B-73, upstream
    /// mitm_modules.dart:224): re-downloads the module, then offers
    /// the consent prompt when it awaits it. A download failure
    /// surfaces in the error dialog; the core-down case fires from
    /// the store's coreUnavailableCount onChange too — same title
    /// and message, so the double set is harmless.
    private func updateDetailModule() async {
        guard let module else { return }
        isUpdatingModule = true
        defer { isUpdatingModule = false }
        if let updated = await moduleStore.update(module) {
            if moduleStore.awaitsConsent(updated) {
                showConsent = true
            }
        } else if let error = moduleStore.lastError {
            detailErrorTitle = module.name
            detailErrorMessage = error
            showDetailErrorAlert = true
        }
    }

    /// The prompt for this module (title / message), like the
    /// list's — but from the core's parse when the tunnel is
    /// running, so the declared-script count is the core's (audit
    /// B42; the list keeps the Swift parser's).
    private var detailConsentTitle: String {
        module.flatMap { moduleStore.consentPrompt(for: $0, content: shownContent)?.title } ?? "启用此模块？"
    }

    private var detailConsentMessage: String {
        module.flatMap { moduleStore.consentPrompt(for: $0, content: shownContent)?.message } ?? ""
    }

    /// Attachment file import (v0.2.186): the old .fileImporter
    /// handler, unchanged — only the delivery changed (see the
    /// FileImportPresenter call at the "添加本地文件" button).
    private func handleAttachmentPickedFile(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard let module, let data = try? Data(contentsOf: url) else {
                moduleStore.lastError = "读取附件失败：不是可读文件"
                return
            }
            Task { await moduleStore.attachFile(module, fileName: url.lastPathComponent, data: data) }
        case .failure(let error):
            moduleStore.lastError = "选择文件失败：\(error.localizedDescription)"
        }
    }

    /// The detail page's own enable toggle, with the same consent
    /// gate as the list row.
    private func toggleDetail(_ module: MitmModule, on: Bool) {
        if on, moduleStore.consentPrompt(for: module, content: shownContent) != nil {
            showConsent = true
            return
        }
        Task {
            await moduleStore.setEnabled(module, on: on)
            showRestartTipIfNeeded()
        }
    }

    /// Saves the URL-edit dialog (upstream _editModuleUrl) — the
    /// list's saveUrlEdit, but the consent prompt here is the
    /// detail's own showConsent flag.
    private func saveUrlEdit() async {
        guard let module = urlEditModule else { return }
        let url = urlEditText.trimmingCharacters(in: .whitespacesAndNewlines)
        if url.isEmpty {
            urlEditError = "值不能为空"
            return
        }
        if !isMitmModuleURL(url) {
            urlEditError = "值必须为URL"
            return
        }
        if url == module.url {
            showUrlEditDialog = false
            urlEditModule = nil
            urlEditError = nil
            return
        }
        if let updated = await moduleStore.changeUrl(module, url: url) {
            showUrlEditDialog = false
            urlEditModule = nil
            urlEditError = nil
            if moduleStore.awaitsConsent(updated) {
                showConsent = true
            }
        } else if let error = moduleStore.lastError {
            if error == "核心未运行，请在核心启动后重试" {
                showUrlEditDialog = false
                urlEditModule = nil
                urlEditError = nil
            } else if error == "模块当前已存在" {
                showUrlEditDialog = false
                urlEditModule = nil
                urlEditError = nil
                showTransientBanner("模块当前已存在")
            } else {
                // Download failure: the dialog stays open with the
                // error inline under the field.
                urlEditError = error
            }
        }
    }

    /// MuYu showMitmRestartTip's gate, on iOS: only when the VPN
    /// is running and MITM is on (the tip's tap restarts it).
    private func showRestartTipIfNeeded() {
        if tunnelManager.isRunning && settingsStore.mitmEnabled {
            showRestartTip = true
        }
    }

    /// Restarts the tunnel (stop, then start) and clears the tip.
    private func restartVpn() async {
        isRestartingVpn = true
        defer { isRestartingVpn = false }
        await tunnelManager.stop()
        do {
            try await tunnelManager.start()
            showRestartTip = false
        } catch {
            moduleStore.lastError = "重启 VPN 失败：\(error.localizedDescription)"
        }
    }

    /// Upstream MitmModuleView: the "路由规则" item's note, shown
    /// only when the count is > 0 (0 => null). The count comes from
    /// the core's rules (parseWithCore) — the Swift parser never
    /// sets it, so offline there is no note, exactly as upstream
    /// shows no rules section at all without the core.
    private func extendedMatchingNote(for content: MitmModuleContent) -> String? {
        content.coreExtendedMatchingCount == 0 ? nil : "其中 \(content.coreExtendedMatchingCount) 条使用扩展匹配"
    }

    /// One MITM list as an openable row (upstream _linesItem):
    /// the count, or how many lines are flagged invalid out of the
    /// count, opening the list's lines. Empty lists are not shown
    /// at all (upstream renders a _linesItem only when the list is
    /// non-empty — no "0" rows). The script list's lines get a run
    /// button, like upstream's per-line run menu.
    @ViewBuilder
    private func linesRow(title: String, key: String?, section: String, lines: [String], content: MitmModuleContent, note: String? = nil) -> some View {
        if !lines.isEmpty {
            let issues = lineIssues(for: key, section: section, lines: lines, content: content)
            let invalid = lines.filter { issues[$0] != nil }.count
            NavigationLink {
                MitmModuleLinesView(
                    title: title,
                    lines: lines,
                    issues: issues,
                    onRun: key == "script" ? { line in Task { await runScriptLine(line) } } : nil,
                    runningScript: runningScript,
                    canRun: module?.enabled == true && settingsStore.mitmEnabled
                )
                .concordNavBarBackground()
            } label: {
                HStack {
                    Text(title)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        // Upstream itemsCount / invalidOfCount:
                        // "N 项", or "N 条中 M 条无效".
                        Text(invalid == 0 ? "\(lines.count) 项" : "\(lines.count) 条中 \(invalid) 条无效")
                        if let note {
                            Text(note)
                        }
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                }
            }
            // v0.2.234: pure Ink (revealDelay 150ms, cornerRadius
            // 24) — the RowOpenMorph scale + opacity stacked with
            // the system List highlight (Ink + system grey + scale
            // triple overlap).
            .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
        }
    }

    /// Per-line issue flags for one list (upstream _linesItem
    /// `issues`, keyed by line text, each value the issue lines in
    /// display order): the core's issues for this list, matched to
    /// lines by the raw module line they name (an issue's `index`
    /// is the module line), plus the Swift parser's skipped lines
    /// in this section, by line text, plus — for the `hostname`
    /// list — one "<host>: <reason>" line per item the core could
    /// not read (core 78ee46f, additive: the aggregated line
    /// message stays first when it matches at all). A rendered
    /// line that differs from its raw line (a map-local line whose
    /// file resolved to a content-hash name, a script line whose
    /// path resolved) matches neither — the flag then stays on the
    /// core note / validate output instead.
    private func lineIssues(for key: String?, section: String, lines: [String], content: MitmModuleContent) -> [String: [String]] {
        var out: [String: [String]] = [:]
        if let key,
           let rawText = module.flatMap({ moduleStore.text(of: $0) }),
           let issues = content.coreIssuesByList[key] {
            let rawLines = rawText.components(separatedBy: .newlines)
            for issue in issues {
                guard rawLines.indices.contains(issue.index) else { continue }
                let raw = rawLines[issue.index].trimmingCharacters(in: .whitespaces)
                for line in lines where line.trimmingCharacters(in: .whitespaces) == raw {
                    out[line, default: []].append(issue.message)
                }
            }
        }
        if !section.isEmpty {
            for skip in content.skipped where skip.section.lowercased() == section.lowercased() {
                let raw = skip.line.trimmingCharacters(in: .whitespaces)
                for line in lines where line.trimmingCharacters(in: .whitespaces) == raw {
                    out[line, default: []].append("\(skip.section) · \(skip.reason.label)")
                }
            }
        }
        for (line, reasons) in lineHostReasons(for: key, lines: lines, content: content) {
            out[line, default: []].append(contentsOf: reasons)
        }
        return out
    }

    /// Per-item hostname reasons (core 78ee46f): "<host>: <reason>"
    /// for each hostname the core could not read, matched to the
    /// displayed hostname line. The displayed lines are the Swift
    /// parser's individual entries (a `hostname = …` line is split
    /// on commas), while the core's `host` is the item as written
    /// minus a leading '-', with the port split out — so an entry
    /// matches its displayed line as `host`, `-host`, `host:port`
    /// or `-host:port`. Note this is also the first visible signal
    /// for a bad hostname in this list: the aggregated line message
    /// above never matches here, because the raw line is
    /// `hostname = …` while the displayed line is one entry.
    private func lineHostReasons(for key: String?, lines: [String], content: MitmModuleContent) -> [String: [String]] {
        guard key == "hostname" else { return [:] }
        var out: [String: [String]] = [:]
        for entries in content.coreHostnameEntriesByLine.values {
            for entry in entries {
                guard let reason = entry.reason, !reason.isEmpty else { continue }
                var candidates = [entry.host, "-\(entry.host)"]
                if let port = entry.port {
                    candidates.append("\(entry.host):\(port)")
                    candidates.append("-\(entry.host):\(port)")
                }
                for line in lines where candidates.contains(line.trimmingCharacters(in: .whitespaces)) {
                    out[line, default: []].append("\(entry.host): \(reason)")
                }
            }
        }
        return out
    }

    /// A script line's label: the name before the first "=".
    static func scriptName(of line: String) -> String {
        line.split(separator: "=", maxSplits: 1).first?
            .trimmingCharacters(in: .whitespaces) ?? line
    }

    /// Runs one module script line by name (mitm.runScript).
    /// Upstream _runScript shows the output in a dialog titled
    /// with the script name (dialogs.showAlert).
    private func runScriptLine(_ line: String) async {
        let name = Self.scriptName(of: line)
        guard !name.isEmpty else {
            runOutputTitle = "运行脚本"
            runOutputMessage = "这行没有脚本名，无法运行"
            showRunOutputAlert = true
            return
        }
        runningScript = name
        defer { runningScript = nil }
        do {
            let output = try await client.mitmRunScript(name: name).result
            runOutputTitle = name
            runOutputMessage = mitmRunOutputText(output)
            showRunOutputAlert = true
        } catch {
            runOutputTitle = name
            runOutputMessage = "运行失败：\(error.localizedDescription)"
            showRunOutputAlert = true
        }
    }
}

// MARK: - Arguments editor

private struct MitmModuleArgumentsSection: View {
    let module: MitmModule
    let arguments: [MitmModuleArgument]
    /// Called when saving the values turned the module off for
    /// something it never agreed to (fork `setArguments` offers
    /// the consent prompt right after); the detail view shows it.
    var onAwaitingConsent: () -> Void = {}
    /// Called with a save failure (upstream safeRun shows the
    /// error dialog); the detail view shows it.
    var onSaveError: (String) -> Void = { _ in }

    @EnvironmentObject private var moduleStore: MitmModuleStore
    @State private var values: [String: String] = [:]
    @State private var suppressNextSave = false

    /// Upstream _argumentsFooter (mitm_modules.dart): the
    /// arguments' descriptions, one "label: description" line
    /// each — the module carries no meta argumentsDesc, so the
    /// footer is only these lines (nil when none has one).
    private var argumentsFooter: String? {
        let lines = arguments.compactMap { argument -> String? in
            guard let description = argument.description, !description.isEmpty else { return nil }
            return "\(argument.title): \(description)"
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    var body: some View {
        Section {
            ForEach(arguments, id: \.name) { argument in
                VStack(alignment: .leading, spacing: 4) {
                    Text(argument.title)
                        .font(.body)
                    if let description = argument.description, !description.isEmpty {
                        Text(description).font(.subheadline).foregroundStyle(ConcordTheme.onSurfaceVariant)
                    }
                    switch argument.type {
                    case .input:
                        TextField("默认：\(argument.defaultValue)", text: binding(for: argument))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { saveArguments() }
                    case .select:
                        Picker(argument.title, selection: binding(for: argument)) {
                            ForEach(argument.options, id: \.self) { option in
                                Text(option).tag(option)
                            }
                        }
                        .pickerStyle(.menu)
                    case .toggle:
                        Toggle(argument.title, isOn: Binding(
                            get: { (values[argument.name] ?? argument.defaultValue) == "true" },
                            set: { values[argument.name] = $0 ? "true" : "false" }
                        ))
                        .labelsHidden()
                        .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                }
            }
            // FlClash mitm_modules.dart:570-595: arguments save on
            // each change — no Save button. Discrete controls
            // (toggle / select) save immediately; text input saves
            // on submit, so typing does not re-parse per keystroke.
        } header: {
            Text("参数")
        } footer: {
            if let argumentsFooter {
                Text(argumentsFooter)
                    .font(.footnote)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
        }
        .onAppear {
            var initial: [String: String] = [:]
            for argument in arguments {
                initial[argument.name] = module.arguments[argument.name] ?? argument.defaultValue
            }
            suppressNextSave = true
            values = initial
        }
        .onChange(of: values) { _, _ in
            if suppressNextSave {
                suppressNextSave = false
                return
            }
            saveArguments()
        }
    }

    private func saveArguments() {
        Task {
            await moduleStore.setArguments(module, values: values)
            if let error = moduleStore.lastError {
                onSaveError(error)
                return
            }
            if let fresh = moduleStore.modules.first(where: { $0.id == module.id }),
               moduleStore.awaitsConsent(fresh) {
                onAwaitingConsent()
            }
        }
    }

    private func binding(for argument: MitmModuleArgument) -> Binding<String> {
        Binding(
            get: { values[argument.name] ?? argument.defaultValue },
            set: { values[argument.name] = $0 }
        )
    }
}

// MARK: - One MITM list's lines

/// One MITM list's lines, each with why the core or the parser
/// flags it, and a long-press "立即运行" item on script lines
/// (upstream _MitmModuleLinesView + _linesItem: `issues` keyed by
/// line text, each value the issue lines in display order (the
/// aggregated line message first, then per-item hostname reasons),
/// `MitmTaskRunning` spinner on the line being run).
struct MitmModuleLinesView: View {
    let title: String
    let lines: [String]
    /// line text → issue lines, in display order.
    let issues: [String: [String]]
    /// Script lists only: runs one line (the module must be
    /// enabled and MITM on — `canRun`); `runningScript` is the
    /// name of the line currently running, if any.
    var onRun: ((String) -> Void)? = nil
    var runningScript: String? = nil
    var canRun: Bool = false

    var body: some View {
        List {
            if lines.isEmpty {
                Text("没有内容")
                    .font(.footnote)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(line)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer()
                        // B-76: no visible 运行 button — running is
                        // a long-press menu item (upstream
                        // mitm_modules.dart:50-76); a running line
                        // shows a spinner (MitmTaskRunning).
                        if let onRun, canRun, runningScript == MitmModuleDetailView.scriptName(of: line) {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    if let issueLines = issues[line] {
                        ForEach(issueLines, id: \.self) { issue in
                            Text(issue)
                                .font(.subheadline)
                                .foregroundStyle(.red)
                        }
                    }
                }
                .contextMenu {
                    if let onRun, canRun {
                        Button {
                            UpstreamHaptics.tap()
                            onRun(line)
                        } label: {
                            Label("立即运行", systemImage: "play.fill")
                        }
                        .disabled(runningScript != nil)
                    }
                }
            }
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .contentMargins(.top, 40)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        .listStyle(.insetGrouped)
        .upstreamNavBar(title: title)
        .concordNavBarBackground()
    }
}

// MARK: - Skipped lines

struct MitmModuleSkippedView: View {
    let skipped: [MitmModuleSkip]

    var body: some View {
        List {
            ForEach(Array(skipped.enumerated()), id: \.offset) { _, skip in
                VStack(alignment: .leading, spacing: 4) {
                    Text(skip.line)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                    Text("\(skip.section) · \(skip.reason.label)")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .contentMargins(.top, 40)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        .listStyle(.insetGrouped)
        .upstreamNavBar(title: "忽略的行")
        .concordNavBarBackground()
    }
}

// MARK: - Paste import

// MARK: - Text editor (new blank / edit existing)
//
// Not private: the exchange detail page (MitmView) opens it with
// a REJECT / map-local line already added (upstream
// openMitmModuleEditor with `edit`).

struct MitmModuleTextEditorView: View {
    let module: MitmModule?
    let initialText: String
    /// Called with the saved module after a successful save, so the
    /// caller can offer the consent prompt when it awaits it.
    var onSaved: ((MitmModule?) -> Void)? = nil
    /// Upstream openMitmModuleEditor pushes EditorPage — the
    /// editor always renders as a pushed page in the caller's
    /// stack (no own NavigationStack, no 取消 button — the back
    /// chevron dismisses). The `pushed` parameter is legacy (the
    /// sheet form was deleted in v0.2.234); it stays so MitmView's
    /// call site keeps compiling.
    let pushed: Bool

    @EnvironmentObject private var moduleStore: MitmModuleStore
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    /// EditorPage top bar (B-77, upstream editor.dart:376-440 +
    /// module_editor.dart:185): the title stays in the top bar
    /// (not editable), with a search button, a ✓ save (dirty
    /// only) and a ⋯ menu (undo / redo / font size / auto-wrap).
    /// The in-body save button is gone; the save logic is unchanged.
    @StateObject private var editorController = MitmEditorController()
    @State private var showFind = false
    @State private var findText = ""
    @State private var findIndex = 0
    /// Find options (v0.2.234): case-sensitive, regex, replace
    /// mode + replace text — upstream editor.dart FindPanel, the
    /// same as Scripts in 233.
    @State private var matchCase = false
    @State private var useRegex = false
    @State private var replaceMode = false
    @State private var replaceText = ""
    /// Shared press for the find prev/next pair (v0.2.218 P2-6):
    /// upstream puts both chevrons in one TonalButtonGroup, so
    /// the pair swells as one unit (UpstreamSharedPressButtonStyle).
    @State private var findBarPressed = false
    /// Editor font size + line wrap (v0.2.234): the GLOBAL
    /// persisted editor settings, shared with the YAML/Scripts
    /// editors (same AppStorage keys, same EditorFontSize
    /// 16/18/20). Was per-editor @State (14/17/20), lost on every
    /// open.
    @AppStorage("ConcordiOS.editorFontSize") private var fontSizeRaw = "standard"
    @AppStorage("ConcordiOS.editorLineWrap") private var editorWraps = true
    /// The unsaved-changes guard (upstream _handleEditorPop):
    /// backing out with unsaved changes asks first.
    @State private var showUnsavedConfirm = false
    /// A save failure (upstream safeRun silence:false): the editor
    /// stays open and the error shows in a dialog.
    @State private var saveErrorMessage: String?
    @State private var showSaveErrorAlert = false

    private var editorFontSize: EditorFontSize {
        EditorFontSize(rawValue: fontSizeRaw) ?? .standard
    }

    private var isDirty: Bool { text != initialText }

    init(module: MitmModule?, initialText: String, onSaved: ((MitmModule?) -> Void)? = nil, pushed: Bool = false) {
        self.module = module
        self.initialText = initialText
        self.onSaved = onSaved
        self.pushed = pushed
        _text = State(initialValue: initialText)
    }

    var body: some View {
        editorContent
            .contentMargins(.top, 40)
            .navigationBarBackButtonHidden(true)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(ConcordTheme.pageBackground, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 16) {
                        // The circular icon-only back button, but
                        // with this editor's unsaved-changes guard
                        // (upstream _handleEditorPop): leaving with
                        // unsaved changes asks first — the plain
                        // dismiss in UpstreamBackButton would lose
                        // the guard.
                        UpstreamBackButton {
                            if isDirty {
                                showUnsavedConfirm = true
                            } else {
                                dismiss()
                            }
                        }
                        Text(module?.name ?? "新建模块")
                            .font(.headline)
                            .foregroundStyle(Color(.label))
                    }
                }
            }
            .confirmationDialog("提示", isPresented: $showUnsavedConfirm) {
                Button("保存") {
                    UpstreamHaptics.tap()
                    saveAndDismiss()
                }
                Button("不保存", role: .destructive) {
                    UpstreamHaptics.tap()
                    dismiss()
                }
                Button("取消", role: .cancel) { UpstreamHaptics.tap() }
            } message: {
                Text("是否保存更改？")
            }
            .alert(module?.name ?? "新建模块", isPresented: $showSaveErrorAlert) {
                Button("确定", role: .cancel) { UpstreamHaptics.tap() }
            } message: {
                Text(saveErrorMessage ?? "")
            }
            .concordNavBarBackground()
    }

    /// The editor page itself (pushed; the sheet form was deleted
    /// in v0.2.234 — no callers passed pushed: false).
    private var editorContent: some View {
        VStack(spacing: 0) {
            if showFind {
                findBar
            }
            List {
                Section {
                    MitmPlainEditorView(text: $text, fontSize: editorFontSize.value, wraps: editorWraps, controller: editorController)
                        .frame(minHeight: 420)
                }
            }
            .scrollContentBackground(.hidden)
            .background(ConcordTheme.pageBackground)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButton(systemName: "magnifyingglass", label: "查找") {
                    showFind.toggle()
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButton(systemName: "checkmark", label: "保存") {
                    saveAndDismiss()
                }
                .disabled(!isDirty || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || moduleStore.isBusy)
            }
            ToolbarItem(placement: .topBarTrailing) {
                editorMoreMenu
            }
        }
    }

    /// The ⋯ menu (upstream editor.dart:376-440): undo / redo /
    /// font size (标准·大·超大） / auto-wrap. The sizes are the
    /// GLOBAL editor settings (v0.2.234) — the same EditorFontSize
    /// cases the YAML/Scripts editors offer.
    private var editorMoreMenu: some View {
        // v0.2.219 (P4 F): the raw Menu label had no press
        // feedback — UpstreamBarButtonMenu wraps it in
        // UpstreamPressEffect (swell+tint), like every other
        // top-bar ⋯ menu.
        UpstreamBarButtonMenu(systemName: "ellipsis", label: "更多") {
            Button {
                UpstreamHaptics.tap()
                editorController.undo()
            } label: {
                Label("撤销", systemImage: "arrow.uturn.backward")
            }
            .disabled(!editorController.canUndo)
            Button {
                UpstreamHaptics.tap()
                editorController.redo()
            } label: {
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
            Toggle("自动换行", isOn: $editorWraps)
            .toggleStyle(UpstreamToggleStyle())
        }
    }

    /// All matches of the find text (v0.2.234, upstream
    /// editor.dart FindPanel — same as Scripts in 233): literal by
    /// default, case-sensitive when Aa is on, NSRegularExpression
    /// when .* is on (an invalid pattern matches nothing).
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
                TextField("搜索", text: $findText)
                    .font(.footnote.weight(.semibold))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onChange(of: findText) { _, _ in findIndex = 0; jumpToFindMatch() }
                if !findText.isEmpty {
                    Text(findMatches.isEmpty ? "无" : "\(findIndex + 1)/\(findMatches.count)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                findToggle("Aa", isOn: $matchCase)
                findToggle(".*", isOn: $useRegex)
                findToggle("替换", isOn: $replaceMode)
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
                Button { showFind = false } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(UpstreamInkButtonStyle())
            }
            if replaceMode {
                HStack(spacing: 8) {
                    TextField("替换为", text: $replaceText)
                        .font(.footnote.weight(.semibold))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("替换") { replaceCurrent() }
                        .disabled(findMatches.isEmpty)
                    Button("全部替换") { replaceAll() }
                        .disabled(findMatches.isEmpty)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// A small toggle chip for the find bar (Aa / .* / 替换）,
    /// upstream FindPanel: active = accent-tinted, inactive =
    /// plain. Toggling re-runs the search from the first match.
    private func findToggle(_ label: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
            findIndex = 0
            jumpToFindMatch()
        } label: {
            Text(label)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(isOn.wrappedValue ? ConcordTheme.accent.opacity(0.15) : Color.clear)
                .foregroundStyle(isOn.wrappedValue ? ConcordTheme.accent : .secondary)
                .clipShape(Capsule())
        }
        .buttonStyle(UpstreamInkButtonStyle())
    }

    private func jumpToFindMatch() {
        guard !findMatches.isEmpty, findIndex < findMatches.count else { return }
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
        findIndex = 0
    }

    /// Save and pop on success (the ✓ button and the guard's 保存):
    /// save the module (or create it from text), then dismiss and
    /// offer the consent prompt via onSaved. On failure the editor
    /// stays open and the error shows in a dialog (upstream
    /// safeRun silence:false) — the old in-body red error line is
    /// gone with the other extra texts.
    private func saveAndDismiss() {
        Task {
            if let saved = await saveEditor() {
                dismiss()
                onSaved?(saved)
            }
        }
    }

    /// Persist the editor text. Returns the saved module, or nil
    /// when the store reports an error (page stays, error dialog).
    private func saveEditor() async -> MitmModule? {
        let saved: MitmModule?
        if let module {
            saved = await moduleStore.edit(module, text: text)
        } else {
            saved = await moduleStore.addFromText(text, fileName: nil)
        }
        if moduleStore.lastError != nil {
            saveErrorMessage = moduleStore.lastError
            showSaveErrorAlert = true
            return nil
        }
        return saved
    }
}

// MARK: - Plain-text editor (EditorPage, editor.dart:376-440)

/// Carries undo/redo + find-jump for MitmPlainEditorView through
/// the text view's own undoManager (the same shape as
/// YamlEditorController in ConfigEditorView, and as
/// ScriptEditorController in ScriptsView).
private final class MitmEditorController: ObservableObject {
    var undoHandler: (() -> Void)?
    var redoHandler: (() -> Void)?
    var selectHandler: ((NSRange) -> Void)?
    /// v0.2.234: replace the whole document (find-replace applies
    /// the new text to the text view at once, so the following find
    /// jump lands on the new text — a binding round-trip would
    /// leave the text view one render behind the jump). No folds
    /// in the INI editor, so unfold is a no-op (nil handler).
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

/// INI syntax highlighting (v0.2.234): a per-line scanner in the
/// atom-one palettes (the same palettes YamlHighlighter uses —
/// upstream editor.dart renders with highlight.js `atom-one`).
/// Comment lines (`#` / `;`, Surge `#!…` included) are grey and
/// italic; `[section]` lines and the key before `=` are red
/// (atom-one `name` red); everything else is the root colour.
private enum IniHighlighter {
    private struct Palette {
        let root: UIColor
        let comment: UIColor
        let red: UIColor
    }

    private static func palette(dark: Bool) -> Palette {
        if dark {
            return Palette(
                root: UIColor(red: 0xab / 255, green: 0xb2 / 255, blue: 0xbf / 255, alpha: 1),
                comment: UIColor(red: 0x5c / 255, green: 0x63 / 255, blue: 0x70 / 255, alpha: 1),
                red: UIColor(red: 0xe0 / 255, green: 0x6c / 255, blue: 0x75 / 255, alpha: 1)
            )
        }
        return Palette(
            root: UIColor(red: 0x38 / 255, green: 0x3a / 255, blue: 0x42 / 255, alpha: 1),
            comment: UIColor(red: 0xa0 / 255, green: 0xa1 / 255, blue: 0xa7 / 255, alpha: 1),
            red: UIColor(red: 0xe4 / 255, green: 0x56 / 255, blue: 0x49 / 255, alpha: 1)
        )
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
            // Leading whitespace.
            var i = 0
            while i < len, nsLine.character(at: i) == 0x20 || nsLine.character(at: i) == 0x09 { i += 1 }
            guard i < len else { return }
            let c = nsLine.character(at: i)
            // `#` / `;` comment: the whole line.
            if c == 0x23 || c == 0x3b {
                paint(NSRange(location: 0, length: len), color: palette.comment, italic: true)
                return
            }
            // `[section]`: the bracketed part.
            if c == 0x5b {
                let found = nsLine.range(of: "]", options: [], range: NSRange(location: i, length: len - i))
                if found.location != NSNotFound {
                    paint(NSRange(location: i, length: found.location + found.length - i), color: palette.red)
                }
                return
            }
            // `key = value`: the key (trimmed) is red.
            let found = nsLine.range(of: "=", options: [], range: NSRange(location: i, length: len - i))
            if found.location != NSNotFound {
                var end = found.location
                while end > i, nsLine.character(at: end - 1) == 0x20 || nsLine.character(at: end - 1) == 0x09 { end -= 1 }
                if end > i {
                    paint(NSRange(location: i, length: end - i), color: palette.red)
                }
            }
        }
        return result
    }
}

/// The line-number gutter (v0.2.234, ported from
/// ScriptGutterView): a subview of the UITextView, so it scrolls
/// with the text; 52pt wide, 12pt tabular numbers. No fold
/// chevrons — INI blocks do not fold.
private final class MitmGutterView: UIView {
    // MitmPlainEditorView is private, so its nested Coordinator
    // type is private too — this property must be fileprivate, not
    // internal (same EmitSwiftModule trap as the YAML/JS gutters,
    // v0.2.219).
    fileprivate weak var coordinator: MitmPlainEditorView.Coordinator?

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
            let numberRect = CGRect(x: 8, y: row.y + (row.height - 12) / 2, width: 26, height: 12)
            number.draw(in: numberRect, withAttributes: attrs)
        }
    }
}

/// A monospace UITextView for module text (v0.2.234): line numbers
/// + atom-one INI highlighting — the same machinery as
/// ScriptPlainEditorView, with an INI scanner (IniHighlighter)
/// instead of the JS one and no folding. Font size and auto-wrap
/// are the GLOBAL editor settings (the ⋯ menu drives them).
private struct MitmPlainEditorView: UIViewRepresentable {
    /// Gutter width: numbers right-aligned ending ~36pt, text at
    /// inset 60pt (same as ScriptPlainEditorView / YamlEditorView).
    static let gutterWidth: CGFloat = 52
    @Binding var text: String
    var fontSize: CGFloat
    var wraps: Bool
    var controller: MitmEditorController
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
        textView.backgroundColor = UIColor(ConcordTheme.pageBackground)
        // v0.2.234: left 60pt leaves room for the line-number
        // gutter (52pt gutter + 8pt gap, like the JS/YAML
        // editors); right 16pt is upstream's innerPadding;
        // lineFragmentPadding 0 so the text starts exactly at the
        // inset; bottom clears the floating tab bar.
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 60, bottom: 8 + ConcordTheme.pushedPageClearance, right: 16)
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = context.coordinator
        textView.attributedText = IniHighlighter.highlighted(text, fontSize: fontSize, colorScheme: colorScheme)
        context.coordinator.lastAppliedText = text
        context.coordinator.lastFontSize = fontSize
        context.coordinator.lastLineWrap = wraps
        context.coordinator.lastColorScheme = colorScheme
        context.coordinator.textView = textView
        applyWrap(textView)
        // The gutter lives inside the text view so it scrolls with
        // the text. Its height tracks the content height
        // (Coordinator.syncGutter).
        let gutter = MitmGutterView()
        gutter.coordinator = context.coordinator
        gutter.frame = CGRect(x: 0, y: 0, width: Self.gutterWidth, height: textView.contentSize.height)
        textView.addSubview(gutter)
        context.coordinator.gutterView = gutter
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
        controller.setTextHandler = { [weak textView] newText in
            guard let textView else { return }
            context.coordinator.setText(newText, in: textView)
        }
        context.coordinator.refreshUndoState(textView)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        textView.backgroundColor = UIColor(ConcordTheme.pageBackground)
        // A light/dark switch re-highlights — the atom-one palette
        // is per-scheme.
        if context.coordinator.lastColorScheme != colorScheme {
            context.coordinator.lastColorScheme = colorScheme
            let caret = textView.selectedRange
            textView.attributedText = IniHighlighter.highlighted(textView.text ?? "", fontSize: fontSize, colorScheme: colorScheme)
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
            textView.attributedText = IniHighlighter.highlighted(textView.text ?? "", fontSize: fontSize, colorScheme: colorScheme)
            textView.selectedRange = caret
            context.coordinator.syncGutter(in: textView)
        }
        // External change (load / find-replace): the binding moved
        // without a user edit, so replace the text and keep the
        // caret.
        if context.coordinator.lastAppliedText != text {
            let caret = textView.selectedRange
            textView.attributedText = IniHighlighter.highlighted(text, fontSize: fontSize, colorScheme: colorScheme)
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
        var parent: MitmPlainEditorView
        var lastAppliedText = ""
        /// The font size / wrap last applied, so updateUIView only
        /// re-highlights when they change.
        var lastFontSize: CGFloat = 16
        var lastLineWrap = true
        /// The colour scheme last highlighted with (the atom-one
        /// palette is per-scheme).
        var lastColorScheme: ColorScheme = .light
        weak var textView: UITextView?
        // v0.2.219 fix (CI run 46682629038): MitmGutterView is a
        // private type, so this property must be fileprivate, not
        // internal — otherwise EmitSwiftModule fails with
        // "property must be declared fileprivate because its type
        // uses a private type".
        fileprivate weak var gutterView: MitmGutterView?
        private var isApplying = false

        init(_ parent: MitmPlainEditorView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isApplying else { return }
            let plain = textView.text ?? ""
            lastAppliedText = plain
            parent.text = plain
            refreshUndoState(textView)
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
            textView.attributedText = IniHighlighter.highlighted(textView.text ?? "", fontSize: parent.fontSize, colorScheme: parent.colorScheme)
            textView.selectedRange = caret
            isApplying = false
        }

        /// Replace the whole document (find-replace): show the new
        /// text highlighted, keep the caret where it was.
        func setText(_ newText: String, in textView: UITextView) {
            lastAppliedText = newText
            parent.text = newText
            let caret = textView.selectedRange
            isApplying = true
            textView.attributedText = IniHighlighter.highlighted(newText, fontSize: parent.fontSize, colorScheme: parent.colorScheme)
            textView.selectedRange = caret
            isApplying = false
            refreshUndoState(textView)
            syncGutter(in: textView)
        }

        /// Resize the gutter to the content height and redraw it.
        func syncGutter(in textView: UITextView) {
            guard let gutter = gutterView else { return }
            var frame = gutter.frame
            frame.size.height = max(textView.contentSize.height, textView.bounds.height)
            gutter.frame = frame
            gutter.setNeedsDisplay()
        }

        /// Rows the gutter draws: (line, first-fragment y,
        /// fragment height). From the TextKit 2 layout manager, so
        /// wrapped lines report their real first row. Drawing needs
        /// the whole document (the gutter is a full-height subview
        /// that scrolls).
        func gutterRows(in textView: UITextView, limitToVisible: Bool = false) -> [(line: Int, y: CGFloat, height: CGFloat)] {
            guard let layoutManager = textView.textLayoutManager else { return [] }
            let docRange = layoutManager.documentRange
            var rows: [(line: Int, y: CGFloat, height: CGFloat)] = []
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
                rows.append((line: dLine, y: y, height: max(fragment.layoutFragmentFrame.height, 1)))
                return true
            }
            return rows
        }

        /// Display line index of a character offset in the text.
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
    }
}
