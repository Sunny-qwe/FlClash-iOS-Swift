import SwiftUI
import UniformTypeIdentifiers
import UIKit
import CoreImage

// MARK: - Profiles (FlClash: lib/views/profiles/profiles.dart)
//
// FlClash structure, 1:1 where the iOS app has an equivalent:
// AppBar [更新 sync (only when profiles exist), 排序 sort (only
// when profiles exist), + addCircle menu (only when profiles
// exist)]; body is an empty state (NullStatus) or a grid of
// profile cards (LazyVGrid adaptive min 300pt -> 1 column on a
// 390pt iPhone). Upstream's AppBar also carries 节点来源 /
// 可视化配置 entries, but add.dart has no such entries — ours
// were removed in v0.2.146 (R-D3). Card tap = activate/select;
// long-press = context menu (编辑 / 扩展 / 同步 (URL) / 更多 submenu /
// 删除）. Reorder lives in its own sheet (配置排序）, never as
// long-press-to-reorder on the page. The API-tool sections that used
// to live on this page were removed in v0.2.41 (no UI surface left);
// the underlying ProfileStore/ConcordClient methods remain.
//
// Differences vs FlClash, all honest:
// - No .custom ProfileKind exists in this app (only url/file), so
//   every profile takes the non-custom menu path; there is no rename
//   action on the card menu (renaming happens via the Edit page's
//   name field — v0.2.156: renaming a URL profile there rewrites
//   the mapped proxy provider in every custom subscription).
//   Custom subscriptions are a separate model
//   (CustomSubscriptionStore) and render as their own cards in the
//   same grid below the profiles (FlClash _ProfilesGridView by
//   type); the groups-count chip lives only on those custom cards,
//   never on url/file cards (FlClash profiles.dart:532-533).
// - subscriptionInfo (used/total traffic, expiry) is stored on
//   Profile from the download's subscription-userinfo header, so
//   the card subtitle is the FlClash usage line when present and
//   the 远程 (URL) / 本地 (file) fallback otherwise; expiry shows
//   as "剩余 N 天" (≤ 7 天红色警告）.
// - No provider-in-use lookup exists (providers are per-config YAML,
//   not profile-linked), so delete always uses the plain
//   "确定删除当前{label}吗？" text, never the provider-in-use variant.
// - "从手机发送" is TV-only in FlClash and has no iOS equivalent;
//   it is skipped.
// - 运行时配置 opens the merged-config preview (FlClash
//   profiles.dart:532-540); the YAML editor is reached from the
//   Edit page's file row instead.

enum ProfileNavDestination: Hashable {
    case nodeSources
    case visualConfig
    case customSubscription(UUID)
    /// v0.2.192 (PF4): the custom card's 运行时配置 preview
    /// (upstream profiles.dart:473-484). The editor's preview
    /// page itself is private to CustomSubscriptionEditorView,
    /// so this destination renders the file-local
    /// CustomSubscriptionRuntimePreviewView below, which reuses
    /// the same bake (CustomSubscriptionStore.bake, background
    /// Task.detached) and the same UITextView surface.
    case customSubscriptionPreview(UUID)
    case extend(UUID)
    case edit(UUID)
    case preview(UUID)
    /// QR-code scan import (upstream BaseNavigator.push(ScanPage),
    /// add.dart:31) — a full page push that returns the scanned
    /// text on pop, never a second sheet stacked on the scan.
    case scan
}

/// The unified-import form's single item: the text handed in and
/// whether to auto-import it ("" / false from the + menu, the
/// scanned text / true from the scan page).
private struct UnifiedImportDraft: Identifiable {
    let id = UUID()
    let text: String
    let autoImport: Bool
}

/// The exported profile file for the system save-file picker
/// (upstream _handleExportFile).
private struct ProfileExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.yaml] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ProfilesView: View {
    /// Picker mode (FlClash profiles.dart:32-38,108-131): as a
    /// dashboard sheet the page hides all bar actions and the add
    /// menu and skips reveal-selected. Used from the dashboard
    /// profile detail (dashboard/widgets/profile_detail.dart:36).
    let picker: Bool

    init(picker: Bool = false) { self.picker = picker }

    @EnvironmentObject private var profileStore: ProfileStore
    @StateObject private var customStore = CustomSubscriptionStore()
    @State private var navPath: [ProfileNavDestination] = []
    /// v0.2.167 (B): the shared push depth (NavDepthStore) — the
    /// tab bar hides while this stack has a pushed page.
    @ObservedObject private var navDepthStore = NavDepthStore.shared
    /// Unified import form (upstream showNamedUrlsForm /
    /// showFormSheet): ONE item is the single source — the text
    /// handed in ("" from the + menu, the scanned text from the
    /// scan page) and whether to auto-import it. No separate Bool
    /// + scanned-text state.
    @State private var unifiedImportDraft: UnifiedImportDraft?
    @State private var showCustomSubscriptionImport = false
    @State private var showReorder = false
    @State private var reorderDraft: [Profile] = []
    @State private var qrProfile: Profile?
    @State private var renameTarget: CustomSubscription?
    @State private var renameText = ""
    /// Export (upstream _handleExportFile): the system save-file
    /// picker + a success banner — no share sheet. The document
    /// is the single source for the fileExporter.
    @State private var showFileExporter = false
    @State private var exportDocument: ProfileExportDocument?
    @State private var exportFileName = "config.yaml"
    @State private var deleteTarget: Profile?
    @State private var updatingIDs: Set<UUID> = []
    @State private var isUpdatingAll = false
    @State private var copyNotice: String?
    @State private var alertMessage: String?
    /// The custom subscription whose tap-to-activate is in flight
    /// (v0.2.191 P0): the card is disabled while its bake runs so
    /// a double tap cannot validate + bake twice.
    @State private var activatingSubscriptionID: UUID?
    /// The + menu's 文件 importer, kept alive so the age-key
    /// prompt (below) can retry the same file with the key.
    @State private var fileImporter: UnifiedImporter?
    @State private var showAgeKeyPrompt = false
    @State private var ageKeyInput = ""

    private var hasProfiles: Bool { !profileStore.profiles.isEmpty }

    var body: some View {
        NavigationStack(path: $navPath) {
            // FlClash profiles.dart:230-262 _revealSelected: open
            // with the current profile visible.
            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(spacing: 12) {
                        if let notice = copyNotice {
                            Text(notice)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.green, in: RoundedRectangle(cornerRadius: 12))
                        }
                        if profileStore.profiles.isEmpty && customStore.subscriptions.isEmpty {
                            emptyState
                        } else {
                            profileGrid
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, ConcordTheme.tabBarClearance)
                }
                .onAppear {
                    if !picker, let active = profileStore.activeProfile {
                        scrollProxy.scrollTo(active.id, anchor: .center)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ConcordTheme.pageBackground)
            // FlClash pageTitle is 24pt semibold on a tab page
            // (scaffold.dart:780: compactTitle is false — isCompact
            // is true only for bottom/form sheets, sheet.dart:42,
            // and pushed is false at a tab root). SwiftUI's inline
            // title is fixed at 17pt, so the title is a leading
            // toolbar item instead. Pushed pages keep their 17pt
            // inline title.
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("title.profiles".l10n)
                        .font(.system(size: 24, weight: .bold))
                }
                if hasProfiles && !picker {
                    // v0.2.192 (P0 — corrects 191): upstream's
                    // Scaffold groups the first two shown actions
                    // into ONE TonalButtonGroup pill
                    // (`scaffold.dart:626-640`,
                    // `scaffold_actions.dart:35-36`: max 3 bar
                    // buttons, first 2 grouped). profiles.dart
                    // declares iconActions = [sync, sort] and a
                    // separate add IconButton, so sync+sort share
                    // one tonal pill and + stays a bare icon. 191
                    // read only the declarations and made all
                    // three bare — that was wrong for sync+sort.
                    // Fill is tonalFill (light gray), never white.
                    ToolbarItem(placement: .topBarTrailing) {
                        UpstreamBarButtonGroup(
                            firstSystemName: "arrow.clockwise",
                            firstLabel: "common.update".l10n,
                            firstAction: { Task { await updateAll() } },
                            firstDisabled: isUpdatingAll,
                            secondSystemName: "line.3.horizontal.decrease",
                            secondLabel: "profiles.sort".l10n,
                            secondAction: {
                                reorderDraft = profileStore.profiles
                                showReorder = true
                            }
                        )
                    }
                    // v0.2.191: upstream's add button is a bare
                    // addCircle glyph (profiles.dart:110-114) — no
                    // white circle. Reverses the v0.2.72 circle
                    // (IMG_1216), per the user's "参照上游来改".
                    // The menu itself still has no 节点来源 /
                    // 可视化配置 entries (removed in v0.2.146;
                    // upstream add.dart has none either) — the
                    // destination views stay reachable from their
                    // own links.
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            addProfileMenuItems
                        } label: {
                            // v0.2.216 P1-8 (C4): a Menu label gets
                            // no ButtonStyle, so the merged
                            // swell+tint press effect is applied via
                            // UpstreamPressEffect (the Menu still
                            // receives the tap).
                            UpstreamPressEffect {
                                Image(systemName: "plus")
                                    .font(.system(size: 16))
                                    .foregroundStyle(Color(.label))
                                    .frame(width: 44, height: 44)
                                    // v0.2.198: tonal pill INSIDE the label
                                    // (user request, IMG_1509). A background
                                    // on the Menu container does not render
                                    // in a toolbar — that is why the v0.2.196
                                    // pill never showed on-device.
                                    .background(ConcordTheme.tonalFill, in: Capsule())
                            }
                        }
                        .accessibilityLabel("profiles.add".l10n)
                    }
                }
            }
            .navigationDestination(for: ProfileNavDestination.self) { destination in
                // v0.2.83 white-bar fix: the bar blends with the page
                // background on every Profiles sub-page.
                Group {
                    switch destination {
                    case .nodeSources:
                    NodeSourcesView()
                case .visualConfig:
                    VisualConfigView()
                case .customSubscription(let id):
                    CustomSubscriptionEditorView(subscriptionID: id)
                case .customSubscriptionPreview(let id):
                    if let sub = customStore.subscriptions.first(where: { $0.id == id }) {
                        CustomSubscriptionRuntimePreviewView(subscription: sub)
                    } else {
                        ContentUnavailableView("profiles.deleted".l10n, systemImage: "trash")
                    }
                case .extend(let id):
                    if let profile = profileStore.profiles.first(where: { $0.id == id }) {
                        ExtendConfigView(profile: profile)
                    } else {
                        ContentUnavailableView("profiles.deleted".l10n, systemImage: "trash")
                    }
                case .edit(let id):
                    if let profile = profileStore.profiles.first(where: { $0.id == id }) {
                        EditProfileView(profile: profile)
                    } else {
                        ContentUnavailableView("profiles.deleted".l10n, systemImage: "trash")
                    }
                case .preview(let id):
                    if let profile = profileStore.profiles.first(where: { $0.id == id }) {
                        ProfilePreviewView(profile: profile)
                    } else {
                        ContentUnavailableView("profiles.deleted".l10n, systemImage: "trash")
                    }
                case .scan:
                    // ScanImportView keeps its own NavigationStack
                    // (it was built as a sheet) and its 取消 button
                    // pops the page; on a good scan it calls
                    // onScanned and dismisses itself, and the
                    // unified-import form opens from the draft.
                    ScanImportView { text in
                        unifiedImportDraft = UnifiedImportDraft(text: text, autoImport: true)
                    }
                    }
                }
                .concordNavBarBackground()
            }
            .sheet(item: $unifiedImportDraft) { draft in
                UnifiedImportView(profileStore: profileStore, initialText: draft.text, autoImport: draft.autoImport)
                    .formSheetChrome()
            }
            .sheet(isPresented: $showCustomSubscriptionImport) {
                CustomSubscriptionImportView(store: customStore) { sub in
                    navPath.append(.customSubscription(sub.id))
                }
                .environmentObject(profileStore)
                .formSheetChrome()
            }
            .sheet(isPresented: $showReorder) {
                reorderSheet
                    .formSheetChrome()
            }
            // QR code is a floating dialog (upstream dialogs
            // .showQrCode → showCommonDialog AlertDialog with a
            // 关闭 button), not a sheet: a dimmed scrim + a
            // centred card. Tapping the scrim closes it too.
            .overlay {
                if let profile = qrProfile {
                    ZStack {
                        Color.black.opacity(0.4)
                            .ignoresSafeArea()
                            .onTapGesture { qrProfile = nil }
                        ProfileQRCodeDialog(profile: profile) {
                            qrProfile = nil
                        }
                        .padding(.horizontal, 32)
                    }
                }
            }
            // Export: the system save-file picker; success shows
            // the green banner, failure an alert (upstream
            // _handleExportFile, profiles.dart:381).
            .fileExporter(isPresented: $showFileExporter, document: exportDocument, contentType: .yaml, defaultFilename: exportFileName) { result in
                switch result {
                case .success:
                    copyNotice = "profiles.notice.exportOk".l10n
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2.5))
                        copyNotice = nil
                    }
                case .failure(let error):
                    alertMessage = "\("profiles.notice.exportFailed".l10n)\(error.localizedDescription)"
                }
            }
            // Age-encrypted file import (upstream _withAgeSecretKey):
            // the picked file needs its key before it can be
            // decrypted. A sheet, not a third .alert on this view
            // (two .alert modifiers already fight each other here).
            .sheet(isPresented: $showAgeKeyPrompt) {
                NavigationStack {
                    Form {
                        Section {
                            SecureField("age 私钥", text: $ageKeyInput)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        } header: {
                            Text("该文件是 age 加密的")
                        } footer: {
                            Text("输入私钥解密后导入。私钥仅保存在本机（随订阅保存，用于以后更新）。")
                                .font(.footnote)
                        }
                    }
                    .navigationTitle("age 私钥")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("取消") {
                                fileImporter?.pendingAgeFile = nil
                                fileImporter = nil
                                ageKeyInput = ""
                                showAgeKeyPrompt = false
                            }
                            // v0.2.216 P1-8: top-bar text buttons
                            // swell + tint together.
                            .buttonStyle(UpstreamSwellTintButtonStyle())
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("导入") {
                                let key = ageKeyInput
                                ageKeyInput = ""
                                showAgeKeyPrompt = false
                                Task { @MainActor in
                                    guard let importer = fileImporter,
                                          let pending = importer.pendingAgeFile else { return }
                                    await importer.importFileData(pending.data, fileName: pending.fileName, ageSecretKey: key)
                                    if importer.results.allSatisfy({ !$0.succeeded }) {
                                        alertMessage = importer.summaryText ?? "profiles.notice.importFailed".l10n
                                    }
                                    fileImporter = nil
                                }
                            }
                            // v0.2.216 P1-8: top-bar text buttons
                            // swell + tint together.
                            .buttonStyle(UpstreamSwellTintButtonStyle())
                            .disabled(ageKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
                .formSheetChrome()
            }
            .alert("profiles.rename.title".l10n, isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )) {
                TextField("profiles.rename.namePlaceholder".l10n, text: $renameText)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("common.save".l10n) {
                    if let target = renameTarget {
                        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !name.isEmpty {
                            var copy = target
                            copy.name = name
                            customStore.update(copy)
                        }
                    }
                    renameTarget = nil
                }
                Button("common.cancel".l10n, role: .cancel) { renameTarget = nil }
            } message: {
                Text("profiles.rename.hint".l10n)
            }
            // One alert for the whole page (two .alert modifiers on
            // the same view fight each other): it shows either the
            // delete confirmation or a plain message alert.
            .alert("profiles.notice.title".l10n, isPresented: Binding(
                get: { alertMessage != nil || deleteTarget != nil },
                set: { if !$0 { alertMessage = nil; deleteTarget = nil } }
            )) {
                if deleteTarget != nil {
                    Button("common.delete".l10n, role: .destructive) {
                        if let profile = deleteTarget {
                            deleteTarget = nil
                            // FlClash deleteProfile: deleting the
                            // active profile switches to the next one
                            // (or stops the VPN when none remain) —
                            // never leaves the tunnel running deleted
                            // config.
                            Task {
                                await profileStore.deleteProfile(profile)
                                if let error = profileStore.lastError {
                                    alertMessage = error
                                }
                            }
                        } else {
                            deleteTarget = nil
                        }
                    }
                    Button("common.cancel".l10n, role: .cancel) { deleteTarget = nil }
                } else {
                    Button("common.ok".l10n, role: .cancel) {}
                }
            } message: {
                if let profile = deleteTarget {
                    Text(deleteMessage(for: profile))
                } else {
                    Text(alertMessage ?? "")
                }
            }
        }
        // v0.2.230: the .toolbarBackground(pageBackground) that
        // used to sit here is REMOVED — same reason as the editor
        // (ConfigEditorView): SwiftUI re-applies a view's
        // toolbarBackground after onAppear, overwriting the opaque
        // UIKit appearance with a translucent one, so the bar
        // rendered white (IMG_1575). The opaque appearance applied
        // globally (ContentView) is the single source of truth.
        // v0.2.167 (B): report this stack's push depth so
        // ContentView can hide the tab bar on pushed pages. The
        // .onAppear re-reports after a remount (e.g. the language
        // change remounts the tab container and resets navPath —
        // .onChange does not fire for that reset).
        .onChange(of: navPath.count) { _, count in
            navDepthStore.setDepth(count, forTab: AppTab.profiles.rawValue)
        }
        .onAppear {
            navDepthStore.setDepth(navPath.count, forTab: AppTab.profiles.rawValue)
        }
    }

    // MARK: - Add menu (FlClash AddProfileMenu, minus TV-only
    // "从手机发送" which has no iOS equivalent)

    @ViewBuilder
    private var addProfileMenuItems: some View {
        Button { navPath.append(.scan) } label: {
            Label("profiles.addMenu.scan".l10n, systemImage: "qrcode.viewfinder")
                .font(.subheadline)
        }
        Button {
            // v0.2.176: the picker callback is a one-shot closure
            // on the long-lived FileImportPresenter.shared — no
            // @Published + .onChange handoff, no weak-delegate
            // orphan. v0.2.167's @StateObject presenter still
            // dropped the tap (user confirmed 2026-11-29: both
            // files tap-dead, cancel shows no alert), so the
            // delegate callback never ran at all.
            FileImportPresenter.shared.present { [weak store = profileStore] url in
                guard store != nil else { return }
                self.handlePickedFile(.success(url))
            }
        } label: {
            Label("profiles.addMenu.file".l10n, systemImage: "doc")
                .font(.subheadline)
        }
        Button { unifiedImportDraft = UnifiedImportDraft(text: "", autoImport: false) } label: {
            Label("profiles.addMenu.link".l10n, systemImage: "link")
                .font(.subheadline)
        }
        Section {
            // FlClash add.dart:137-149: create the custom profile
            // at once and open its editor (isNew). The editor has
            // no isNew flag of its own — it opens the fresh,
            // still-unnamed subscription for editing, which is the
            // same flow.
            Button {
                let sub = CustomSubscriptionStore().create(name: "profiles.new.defaultName".l10n)
                navPath.append(.customSubscription(sub.id))
            } label: {
                Label("profiles.new.defaultName".l10n, systemImage: "doc.badge.gearshape")
                    .font(.subheadline)
            }
            // v0.2.55: import a Clash-style YAML file/URL as a custom
            // subscription (groups/providers/rules only; nodes are
            // rejected with an explanation — see CustomSubscriptionImport).
            Button { showCustomSubscriptionImport = true } label: {
                Label("profiles.addMenu.importCustom".l10n, systemImage: "arrow.down.doc")
                    .font(.subheadline)
            }
        }
    }

    // MARK: - Empty state (FlClash NullStatus)

    private var emptyState: some View {
        VStack(spacing: 16) {
            ContentUnavailableView(
                "profiles.empty.title".l10n,
                systemImage: "square.stack",
                description: Text("profiles.empty.hint".l10n)
            )
            // v0.2.192 (PF2): upstream profiles.dart:118-133 —
            // NullStatus illustration + description + a
            // TonalButton (bar size, addCircle + 添加配置):
            // tonalFill capsule, not an accent solid button.
            Menu {
                addProfileMenuItems
            } label: {
                // v0.2.216 P1-8 (C4) + P1-14: a Menu label gets no
                // ButtonStyle — the merged swell+tint press effect
                // comes from UpstreamPressEffect. Longest side is
                // the capsule's ~140pt width (icon + 添加配置 +
                // padding), not the 44pt default.
                UpstreamPressEffect(longestSide: 140) {
                    Label("profiles.add".l10n, systemImage: "plus.circle")
                        .font(.headline)
                        .foregroundStyle(Color(.label))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .frame(minHeight: 44)
                        .background(ConcordTheme.tonalFill, in: Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    // MARK: - Grid of cards (FlClash _ProfilesGrid / ProfileItem)
    //
    // FlClash renders custom subscriptions directly in this grid
    // (_ProfilesGridView by type); the separate custom-subscription
    // list page is gone, so the custom cards live here, with tap
    // activating the subscription (v0.2.191 P0, upstream
    // _ProfileItem) and the editor in the long-press menu.

    private var profileGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 300), spacing: 12)],
            spacing: 12
        ) {
            ForEach(profileStore.profiles) { profile in
                profileCard(profile)
                    .id(profile.id)
            }
            ForEach(customStore.subscriptions) { sub in
                customSubscriptionCard(sub)
                    .id(sub.id)
            }
        }
    }

    /// A custom subscription as a grid card (FlClash custom
    /// ProfileItem): name and the groups-count chip — the chip
    /// FlClash shows ONLY on custom cards (profiles.dart:532-533,
    /// _GroupsCountChip, profiles.dart:578-596: a tonal chip with
    /// just the number, square corners). v0.2.192 (PF3): the
    /// accent "N 个分组" capsule under the subtitle and the
    /// "61 组 · 74 规则 · 49 提供方" counts line are gone; the
    /// trailing chip carries the group count. v0.2.191 P0
    /// (upstream _ProfileItem: tap = onChanged = select): tap
    /// ACTIVATES the subscription (bakes it into the active
    /// profile, see activateSubscription); the editor lives in the
    /// long-press menu only. The "已叠加" tag follows
    /// bakedSubscriptionID, like upstream's SelectionBadge.
    private func customSubscriptionCard(_ sub: CustomSubscription) -> some View {
        Button {
            Task { await activateSubscription(sub) }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(sub.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                Spacer()
                if sub.groups.count > 0 {
                    Text("\(sub.groups.count)")
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(ConcordTheme.tonalFill, in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(Color(.label))
                }
                if activatingSubscriptionID == sub.id {
                    ProgressView()
                } else if let active = profileStore.activeProfile,
                   CustomSubscriptionStore.bakedSubscriptionID(for: active.id) == sub.id {
                    // v0.2.198: an active custom subscription shows a
                    // "已叠加" tag (user choice) instead of the blue
                    // checkmark — the checkmark is reserved for the
                    // active host profile, so two checkmarks read as
                    // two selected configs. Styled like the group-count
                    // badge in this row (footnote semibold, tonal fill).
                    Text("已叠加")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(ConcordTheme.tonalFill, in: Capsule())
                        .foregroundStyle(Color(.label))
                }
            }
            .padding(16)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: ConcordTheme.cardRadius))
            .shadow(color: ConcordTheme.cardShadow, radius: 6, x: 0, y: 2)
        }
        // v0.2.216 P1-9: the whole card is a Button with Ink —
        // the ink follows the card's 28pt corners.
        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 28))
        .disabled(activatingSubscriptionID != nil)
        .contextMenu {
            Button { navPath.append(.customSubscription(sub.id)) } label: {
                Label("common.edit".l10n, systemImage: "square.and.pencil")
                    .font(.subheadline)
            }
            // v0.2.192 (PF4): upstream profiles.dart:473-484 —
            // the custom card's menu has a 运行时配置 (preview)
            // item, like the profile card's more-menu entry.
            Button { navPath.append(.customSubscriptionPreview(sub.id)) } label: {
                Label("profiles.menu.runtimeConfig".l10n, systemImage: "eye")
                    .font(.subheadline)
            }
            Button {
                renameTarget = sub
                renameText = sub.name
            } label: {
                Label("profiles.rename.title".l10n, systemImage: "pencil")
                    .font(.subheadline)
            }
            Button(role: .destructive) { customStore.delete(sub) } label: {
                Label("common.delete".l10n, systemImage: "trash")
                    .font(.subheadline)
            }
        }
    }

    private func profileCard(_ profile: Profile) -> some View {
        Button {
            Task { await activate(profile) }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    // MuYu (v0.2.68): expiry renders as a DATE
                    // pill ("2026-12-03", accent text on accent
                    // low-opacity background), not "剩余 N 天".
                    HStack(spacing: 6) {
                        Text(profile.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let info = profile.subscriptionInfo,
                           profile.kind == .url,
                           let dateText = info.expiryDateString {
                            Text(dateText)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(ConcordTheme.accent.opacity(0.12), in: Capsule())
                                .foregroundStyle(ConcordTheme.accent)
                                .lineLimit(1)
                        }
                    }
                    // FlClash card subtitle: the usage line when
                    // the provider sent subscription-userinfo, else
                    // the 远程 / 本地 fallback.
                    Text(profileSubtitle(profile))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    // FlClash _GroupsCountChip (profiles.dart:585)
                    // shows ONLY on custom-type profile cards, and
                    // this app has no custom ProfileKind — so no
                    // chip on url/file cards. Custom subscriptions
                    // get the chip on their own grid cards below.
                    // FlClash's Profile model has no note field, so
                    // there is no note row here either.
                }
                Spacer()
                // v0.2.218 P2-7: upstream swaps the trailing
                // spinner / update-time with an AnimatedSwitcher
                // (300 ms crossfade) — the if/else used to snap.
                // Grouped so the animation covers only this swap,
                // not the checkmark next to it.
                Group {
                    if updatingIDs.contains(profile.id) {
                        ProgressView()
                            .frame(width: 24, height: 24)
                            .transition(.opacity)
                    } else if let updated = profile.updatedAt {
                        Text(ConcordRelativeTime.string(since: updated))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: MotionDuration.seconds(0.3)), value: updatingIDs.contains(profile.id))
                if profile.isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(ConcordTheme.accent)
                }
            }
            .padding(16)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: ConcordTheme.cardRadius))
            .shadow(color: ConcordTheme.cardShadow, radius: 6, x: 0, y: 2)
        }
        // v0.2.216 P1-9: the ink follows the card's 28pt corners
        // (was the style's 16pt default).
        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 28))
        .contextMenu {
            if !updatingIDs.contains(profile.id) && !isUpdatingAll {
                Button { navPath.append(.edit(profile.id)) } label: {
                    Label("common.edit".l10n, systemImage: "square.and.pencil")
                        .font(.subheadline)
                }
                Button { navPath.append(.extend(profile.id)) } label: {
                    Label("profiles.menu.extend".l10n, systemImage: "plus.square.on.square")
                        .font(.subheadline)
                }
                if profile.kind == .url {
                    Button { Task { await sync(profile) } } label: {
                        Label("profiles.menu.sync".l10n, systemImage: "arrow.clockwise")
                            .font(.subheadline)
                    }
                }
                Menu("common.more".l10n) {
                    // FlClash profiles.dart:532-540: 运行时配置 opens
                    // the merged-config preview (the 生效配置 tab).
                    Button {
                        navPath.append(.preview(profile.id))
                    } label: {
                        Label("profiles.menu.runtimeConfig".l10n, systemImage: "eye")
                            .font(.subheadline)
                    }
                    if profile.kind == .url {
                        Button { copyLink(profile) } label: {
                            Label("profiles.menu.copyLink".l10n, systemImage: "doc.on.doc")
                                .font(.subheadline)
                        }
                        Button { qrProfile = profile } label: {
                            Label("profiles.menu.qrCode".l10n, systemImage: "qrcode")
                                .font(.subheadline)
                        }
                    }
                    Button { export(profile) } label: {
                        Label("profiles.menu.exportFile".l10n, systemImage: "square.and.arrow.up")
                            .font(.subheadline)
                    }
                }
                Button(role: .destructive) { deleteTarget = profile } label: {
                    Label("common.delete".l10n, systemImage: "trash")
                        .font(.subheadline)
                }
            }
        }
    }

    // MARK: - Reorder sheet (FlClash ReorderableProfilesSheet)
    //
    // v0.2.218 P2-7 (accepted gap): upstream scales the dragged
    // row 1 -> 1.02 easeInOut. This sheet is a List + .onMove
    // (native reorder); adding .onDrag to a row would hand the
    // drag to drag-and-drop and break the native reorder, and
    // there is no built-in "row being dragged" state to scale
    // against — it needs a custom drag + DropDelegate rewrite of
    // the sheet, so the scale is left out for now.

    private var reorderSheet: some View {
        NavigationStack {
            List {
                ForEach(reorderDraft) { profile in
                    HStack {
                        Text(profile.name)
                            .font(.headline)
                        Spacer()
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(.secondary)
                    }
                }
                .onMove { from, to in
                    reorderDraft.move(fromOffsets: from, toOffset: to)
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("profiles.reorder.title".l10n)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // v0.2.192 (PF1): upstream profiles.dart:606-621
                // ReorderableProfilesSheet has only the trailing
                // confirm ✓ — no leading 取消 text button.
                ToolbarItem(placement: .topBarTrailing) {
                    Button { 
                        profileStore.reorderProfiles(reorderDraft)
                        showReorder = false
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    // v0.2.216 P1-8: a top-bar single button swells
                    // + tints together.
                    .buttonStyle(UpstreamSwellTintButtonStyle())
                    .accessibilityLabel("common.save".l10n)
                }
            }
        }
    }

    // MARK: - Actions

    private func activate(_ profile: Profile) async {
        await profileStore.activate(profile)
        if let error = profileStore.lastError {
            alertMessage = error
        }
    }

    /// v0.2.191 P0 (upstream _ProfileItem: tap = onChanged =
    /// select): activates a custom subscription by baking it into
    /// a host profile and applying it — the sequence
    /// NodeSourcesView.applyNow already runs (validate, then
    /// script-id copy + bake + save + noteBaked + reapply), which
    /// was unreachable since v0.2.146 removed that view, so a fresh
    /// custom subscription could never become the active config.
    /// Behaviour: tap an already-baked subscription = no-op; a
    /// validation failure REFUSES the switch and shows the reason
    /// in alertMessage (never silent); success moves the checkmark
    /// (bakeMap is UserDefaults-backed and unobserved, so the view
    /// is forced to re-render with objectWillChange, per the
    /// OverrideStore precedent). No active profile? Fall back to
    /// the first file profile, else create a minimal bake host
    /// (DefaultConfig.wrap with no nodes — bake() replaces its
    /// groups/rules wholesale) and activate that.
    private func activateSubscription(_ sub: CustomSubscription) async {
        if let active = profileStore.activeProfile,
           CustomSubscriptionStore.bakedSubscriptionID(for: active.id) == sub.id {
            return
        }
        guard activatingSubscriptionID == nil else { return }
        activatingSubscriptionID = sub.id
        defer { activatingSubscriptionID = nil }
        // Host profile: the active one when there is one.
        if profileStore.activeProfile == nil {
            if let fileProfile = profileStore.profiles.first(where: { $0.kind == .file }) {
                await profileStore.activate(fileProfile)
                if let error = profileStore.lastError {
                    alertMessage = error
                    return
                }
            } else {
                // No host at all: create a minimal one. The name
                // marks it as the bake target for custom
                // subscriptions; its own groups/rules are replaced
                // by bake() on the first activation.
                let hostName = "自定义订阅"
                profileStore.addFromFile(
                    name: hostName,
                    data: Data(DefaultConfig.wrap(proxiesSection: "proxies:", names: []).utf8)
                )
                if let error = profileStore.lastError {
                    alertMessage = error
                    return
                }
                guard let host = profileStore.profiles.last, host.name == hostName else {
                    alertMessage = "创建配置失败：未找到新建的宿主配置"
                    return
                }
                await profileStore.activate(host)
                if let error = profileStore.lastError {
                    alertMessage = error
                    return
                }
            }
        }
        guard let host = profileStore.activeProfile,
              let text = profileStore.activeProfileYAML() else {
            alertMessage = "没有已激活的订阅：先导入并切换一个订阅。"
            return
        }
        // Validate the bake with the core BEFORE noteBaked +
        // saveActiveProfileYAML: a baked section the core rejects
        // must never be saved into the active profile. Refuse on
        // issues, and also when the validation itself fails — a
        // gate that fails open would silently save unvalidated
        // content.
        do {
            let issues = try await profileStore.validateBakedSubscription(sub, for: host)
            if !issues.isEmpty {
                alertMessage = "校验未通过，未切换：" + issues.map { $0.message }.joined(separator: "；")
                return
            }
        } catch {
            alertMessage = "校验失败，未切换：\(error.localizedDescription)"
            return
        }
        // v0.2.147: the subscription's chosen library script rides
        // along to the host profile's extend settings (upstream
        // Profile.scriptId lives on the profile itself; here the
        // custom subscription is baked INTO a host profile, so its
        // scriptId lands on the host). Only when the subscription
        // names one — nil leaves the host's own script alone.
        // The id alone is NOT enough: iOS keeps mode / enabled /
        // content beside the id, and the script only runs when
        // mode == .script — so copy the library's current content
        // and switch the host to script mode too. When the library
        // entry is gone, record the id only and leave the host's
        // text/mode as they are (there is nothing to copy).
        if let scriptId = sub.scriptId {
            let extendStore = ExtendConfigStore()
            var settings = extendStore.settings(for: host.id)
            let scriptStore = MitmScriptStore()
            if let script = scriptStore.scripts.first(where: { $0.id == scriptId }),
               let content = scriptStore.content(of: script) {
                if settings.scriptId != scriptId || settings.scriptText != content
                    || settings.mode != .script || !settings.scriptEnabled {
                    settings.scriptId = scriptId
                    settings.mode = .script
                    settings.scriptEnabled = true
                    settings.scriptText = content
                    extendStore.update(settings, for: host.id)
                }
            } else if settings.scriptId != scriptId {
                settings.scriptId = scriptId
                extendStore.update(settings, for: host.id)
            }
        }
        let baked = CustomSubscriptionStore.bake(sub, into: text)
        let message = await profileStore.saveActiveProfileYAML(baked)
        if message.hasPrefix("保存失败") || message.hasPrefix("没有已激活的订阅") {
            alertMessage = message
            return
        }
        // Only record the bake AFTER the file is written: on a
        // save failure the map must not claim this subscription
        // is baked into the host (applyNow notes before saving;
        // the success path is identical, the failure path is not).
        CustomSubscriptionStore.noteBaked(subscriptionID: sub.id, into: host.id)
        _ = await profileStore.reapplyActive()
        // Success: no alert (like activate(_:)) — the "已叠加"
        // tag moves to this card. bakeMap is UserDefaults-backed and
        // unobserved, so force the re-render explicitly.
        profileStore.objectWillChange.send()
    }

    private func sync(_ profile: Profile) async {
        guard profile.kind == .url else { return }
        updatingIDs.insert(profile.id)
        defer { updatingIDs.remove(profile.id) }
        await profileStore.update(profile)
        if let error = profileStore.lastError {
            alertMessage = error
        }
    }

    private func updateAll() async {
        guard !isUpdatingAll else { return }
        isUpdatingAll = true
        defer { isUpdatingAll = false }
        let urlProfiles = profileStore.profiles.filter { $0.kind == .url }
        for profile in urlProfiles {
            updatingIDs.insert(profile.id)
        }
        defer { updatingIDs.removeAll() }
        // FlClash profiles.dart:52-76: one failure message per
        // failed profile, shown together — not just the last error.
        var failures: [(name: String, error: String)] = []
        for profile in urlProfiles {
            await profileStore.update(profile)
            if let error = profileStore.lastError {
                failures.append((profile.name, error))
            }
        }
        // v0.2.148: rule-provider records (ClashProvider) have no
        // auto-update lifecycle of their own — re-download them
        // here too, and re-apply the active profile when a baked
        // custom subscription maps one. A failed download is
        // listed with the profile failures (the old content stays
        // in place).
        let clashStore = ClashProviderStore()
        for record in clashStore.providers {
            if await clashStore.updateContent(for: record) {
                await profileStore.reapplyActiveForClashProvider(id: record.id)
            } else {
                failures.append((record.label, "更新失败"))
            }
        }
        if !failures.isEmpty {
            alertMessage = "\("profiles.notice.updateFailedPrefix".l10n)\(failures.count)\("profiles.notice.updateFailedSuffix".l10n)\n"
                + failures.map { "· \($0.name)：\($0.error)" }.joined(separator: "\n")
        }
    }

    /// Custom subscriptions that use this profile as a
    /// provider (FlClash profilesAction.providerUsers): deleting
    /// the profile breaks their provider reference, so the confirm
    /// names them (profiles.dart:288-310 providerInUse).
    ///
    /// Upstream asks the core's reference graph (its database
    /// profileIdsUsing / profileIdsUsingRuleProvider); the core
    /// has no such query and no profile concept, so this is the
    /// Swift-side equivalent over the stored custom
    /// subscriptions: a subscription references the profile when
    /// a group USES it (`use:` — upstream checks only proxy-kind
    /// use, providers/actions/profiles.dart:82-92) or a RULE-SET
    /// rule names it as its payload. DEFINING a provider of that
    /// name is NOT use — the definition has its own URL and the
    /// profile is never consulted for it — so the old
    /// proxyProviders / ruleProviders name match was a false
    /// positive (the dialog claimed the profile was in use when
    /// nothing referenced it) and is dropped. Those two checks
    /// are name-based, like the bake linkage — a provider is
    /// referenced by name, never by id. The third check is
    /// id-based (v0.2.148): a proxy provider MAPPED to this
    /// profile through providerProfileMap — the map holds the
    /// profile id, so a renamed provider profile is still named
    /// here. Without it the confirm would miss the subscription
    /// whose provider content comes from this profile.
    private func providerUsers(of profile: Profile) -> [String] {
        customStore.subscriptions
            .filter { sub in
                sub.groups.contains(where: { $0.useProviders.contains(profile.name) })
                || sub.rules.contains(where: { $0.type == "RULE-SET" && $0.content == profile.name })
                || sub.providerProfileMap.values.contains(where: { $0.profileId == profile.id })
            }
            .map { $0.name }
    }

    private func deleteMessage(for profile: Profile) -> String {
        let users = providerUsers(of: profile)
        guard !users.isEmpty else { return "\("profiles.delete.confirmPrefix".l10n)\(profile.name)\("profiles.delete.confirmSuffix".l10n)" }
        return "\("common.quote.open".l10n)\(profile.name)\("profiles.delete.usedByPrefix".l10n)\(users.joined(separator: "common.listSeparator".l10n))\("profiles.delete.usedByMiddle".l10n)\("profiles.delete.confirmPrefix".l10n)\(profile.name)\("profiles.delete.confirmSuffix".l10n)"
    }

    /// Card subtitle for one profile: bare "X / Y" (MuYu,
    /// v0.2.68 — no "已用"/"共" prefixes) when the provider sent
    /// subscription-userinfo, else 远程 / 本地.
    private func profileSubtitle(_ profile: Profile) -> String {
        if profile.kind == .url, let line = profile.subscriptionInfo?.usageLine {
            return line
        }
        return profile.kind == .url ? "common.remote".l10n : "common.local".l10n
    }

    private func copyLink(_ profile: Profile) {
        guard let urlString = profile.urlString else { return }
        UIPasteboard.general.string = urlString
        copyNotice = "profiles.notice.copyOk".l10n
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            copyNotice = nil
        }
    }

    /// Export (upstream _handleExportFile, profiles.dart:381):
    /// open the system save-file picker for the profile's local
    /// file; the success banner / failure alert come from the
    /// fileExporter's completion.
    private func export(_ profile: Profile) {
        guard let url = profileStore.exportFileURL(for: profile) else {
            alertMessage = "profiles.notice.exportNoFile".l10n
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            alertMessage = "profiles.notice.exportUnreadable".l10n
            return
        }
        exportDocument = ProfileExportDocument(data: data)
        exportFileName = url.lastPathComponent
        showFileExporter = true
    }

    /// The + menu's 文件 item: read the picked .yaml through the
    /// security-scoped URL, then reuse UnifiedImporter's file path
    /// (importFileData -> importYamlDocument -> addFromFile). A
    /// failed read or a failed import surfaces in an alert with the
    /// importer's summary text — never swallowed silently. An
    /// age-encrypted file opens the key prompt instead (the
    /// importer keeps the pending file); no failure alert is
    /// shown for that case.
    private func handlePickedFile(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            // v0.2.176: diagnostics entry point (see
            // FileImportDiagnostics) — if the picker callback
            // fires, this line is in the export; if it does not,
            // the export shows present/picked without it.
            FileImportDiagnostics.record("handlePickedFile: \(url.lastPathComponent)")
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let data: Data
            do {
                data = try Data(contentsOf: url)
            } catch {
                alertMessage = "\("profiles.notice.readFailed".l10n)\(error.localizedDescription)"
                return
            }
            let importer = UnifiedImporter(profileStore: profileStore)
            fileImporter = importer
            Task { @MainActor in
                await importer.importFileData(data, fileName: url.lastPathComponent)
                if importer.pendingAgeFile != nil {
                    showAgeKeyPrompt = true
                    return
                }
                fileImporter = nil
                if importer.results.allSatisfy({ !$0.succeeded }) {
                    alertMessage = importer.summaryText ?? "profiles.notice.importFailed".l10n
                }
            }
        case .failure(let error):
            alertMessage = "\("providers.import.pickFileFailed".l10n)\(error.localizedDescription)"
        }
    }
}

// MARK: - File import picker (UIKit, v0.2.167; reworked v0.2.176; dedicated UIWindow v0.2.177)

/// File-import diagnostics (v0.2.176): the four stages of a
/// + menu file import — present / picked / cancelled /
/// handlePickedFile entry — as timestamped lines in a
/// UserDefaults ring buffer (same pattern as
/// ProxyTapDiagnostics, last 8 lines), surfaced in
/// LogStore.fullExportText. If 176 still fails on-device, the
/// export names the exact break point instead of "tap does
/// nothing".
struct FileImportDiagnostics {
    private static let storageKey = "concord.fileImportDiagnostics"
    private static let maxLines = 8

    static func record(_ line: String) {
        var lines = UserDefaults.standard.string(forKey: storageKey)
            .map { $0.split(separator: "\n").map(String.init) } ?? []
        lines.append("[\(timestamp())] \(line)")
        if lines.count > maxLines {
            lines.removeFirst(lines.count - maxLines)
        }
        UserDefaults.standard.set(lines.joined(separator: "\n"), forKey: storageKey)
    }

    static func lastDiagnosticText() -> String? {
        guard let text = UserDefaults.standard.string(forKey: storageKey),
              !text.isEmpty else { return nil }
        return text
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: Date())
    }
}

/// Presents the system document picker for a file import.
///
/// History: SwiftUI's `.fileImporter` orphaned its coordinator
/// when presented out of the + menu (user video cf/cfc04069);
/// v0.2.166's 350ms delay did not fix it, and v0.2.167's UIKit
/// UIDocumentPickerViewController held by a @StateObject
/// presenter did not fix it either — the user confirmed
/// 2026-11-29 that tapping either file does nothing and
/// cancelling shows no alert, so the delegate callback never
/// ran at all. The break point was never the presentation; it
/// was the handoff: `delegate` is weak, and the picked URL
/// travelled through `@Published pickedURL` + `.onChange`.
///
/// v0.2.176 removes both fragile links at once, following
/// upstream (FilePicker.pickFile(): no type filter, menu
/// dismissed first, a long-lived plugin-singleton delegate,
/// validation after selection with errors surfaced, never
/// silent): the presenter is a singleton, so the weak delegate
/// always has a strong holder; the picked URL is delivered
/// through a one-shot closure passed to `present(onPicked:)`,
/// cleared after it fires (or on cancel); the delegate
/// dismisses the picker explicitly; the type filter is gone
/// (`UTType.item` — anything selectable, validation happens
/// after selection in handlePickedFile and failures alert).
/// v0.2.177: 176's log proved the delegate is alive (present
/// 13:32:15 + cancelled 13:32:19, didPick never ran) and a fresh
/// verified 22,851 B file failed identically, so the file and
/// the delegate handoff are both excluded — the picker's own
/// selection dispatch swallows the tap. Two changes, both in
/// present(): asCopy: true (the system copies the file into the
/// Inbox before calling back) and a dedicated UIWindow at
/// .alert level with a fresh root VC (the Stack Overflow
/// workaround for the identical cancel-fires/pick-does-not
/// symptom). 167 already did "UIKit + topmost VC", so this is
/// the half it did not do. The window is torn down 0.5s after
/// pick/cancel and the previous key window is made key again.
/// No new Swift file: a new file would need a pbxproj
/// registration.
final class FileImportPresenter: NSObject, UIDocumentPickerDelegate {
    /// Long-lived singleton: UIDocumentPickerViewController.delegate
    /// is weak, so the delegate must outlive the pick independent
    /// of any view's lifetime.
    static let shared = FileImportPresenter()

    /// One-shot callback from present(onPicked:), cleared after
    /// it fires (or on cancel). Runs on the main thread.
    private var onPicked: ((URL) -> Void)?

    private override init() { super.init() }

    /// The dedicated window the picker is presented from (v0.2.177
    /// — see below), held strongly while the picker is alive; the
    /// previous key window, restored when the picker window goes
    /// away. Both are main-thread only.
    private var pickerWindow: UIWindow?
    private weak var previousKeyWindow: UIWindow?

    func present(onPicked: @escaping (URL) -> Void) {
        self.onPicked = onPicked
        // v0.2.177: asCopy — the system copies the picked file
        // into the app's Inbox and delivers the copy URL.
        // handlePickedFile reads with Data(contentsOf:) +
        // security-scoped access, which accepts a tmp copy URL.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.item], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        // One runloop tick, not a timed delay: let the + menu's
        // dismissal start before presenting, so the picker is
        // never offered while a presentation is in flight.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard let scene = Self.foregroundWindowScene() else {
                FileImportDiagnostics.record("present: no window scene — picker not shown")
                self.onPicked = nil
                return
            }
            // Tear down any stale picker window from a previous
            // attempt (defensive; the delegate paths tear down
            // after every pick/cancel).
            self.teardownPickerWindow()
            self.previousKeyWindow = scene.windows.first(where: { $0.isKeyWindow })
            // v0.2.177: present from a dedicated UIWindow at
            // .alert level with a fresh root VC, not from the key
            // window's root VC. 176's log proved the delegate is
            // alive (present + cancelled both recorded, didPick
            // never ran) and a fresh verified file failed the
            // same way, so the break is the picker window's own
            // selection dispatch swallowing the tap — the
            // Stack Overflow workaround for exactly this symptom
            // (cancel fires, pick does not) is a brand-new
            // UIWindow; minis-open's identical symptom was fixed
            // by UIKit picker + asCopy: true. 167 already did
            // "UIKit + topmost VC", so this is the half it did
            // not do. Window and root view are transparent, so
            // while the picker dismisses the app shows through
            // instead of a black flash.
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert
            window.backgroundColor = .clear
            let root = UIViewController()
            root.view.backgroundColor = .clear
            window.rootViewController = root
            window.makeKeyAndVisible()
            self.pickerWindow = window
            FileImportDiagnostics.record("present: dedicated UIWindow (.alert)")
            root.present(picker, animated: true)
        }
    }

    /// A foreground window scene to host the picker window.
    private static func foregroundWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let active = scenes.first(where: { $0.activationState == .foregroundActive }) {
            return active
        }
        if let keyed = scenes.first(where: { $0.windows.contains(where: { $0.isKeyWindow }) }) {
            return keyed
        }
        return scenes.first
    }

    /// Hides the dedicated picker window and makes the previous
    /// key window key again. Idempotent: safe to call from every
    /// exit path (pick / cancel / a second present()).
    private func teardownPickerWindow() {
        guard let window = pickerWindow else { return }
        pickerWindow = nil
        window.isHidden = true
        if let previous = previousKeyWindow {
            previous.makeKeyAndVisible()
        } else if let scene = Self.foregroundWindowScene(),
                  let visible = scene.windows.first(where: { !$0.isHidden }) {
            // Fallback: no previous key window was recorded;
            // make the first visible window key again.
            visible.makeKeyAndVisible()
        }
        previousKeyWindow = nil
    }

    /// Schedules the picker window's teardown after the picker's
    /// dismiss animation (~0.35s). Delayed, not in the dismiss
    /// completion: if iOS already dismissed the picker itself
    /// the completion may never run, and a leftover .alert
    /// window would blank the app.
    private func schedulePickerWindowTeardown() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.teardownPickerWindow()
        }
    }

    // MARK: UIDocumentPickerDelegate

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        // Explicit dismiss: never rely on iOS auto-dismissing the
        // picker; calling dismiss on an already-dismissed picker
        // is a no-op.
        controller.dismiss(animated: true)
        // The picker is dismissing out of the dedicated window;
        // hide the window after the animation.
        schedulePickerWindowTeardown()
        let callback = onPicked
        onPicked = nil
        guard let url = urls.first else {
            FileImportDiagnostics.record("didPickDocumentsAt: empty urls")
            return
        }
        FileImportDiagnostics.record("didPickDocumentsAt: \(url.lastPathComponent)")
        // Delegate callbacks arrive on the main thread, so call
        // the closure directly — no @Published + .onChange
        // handoff in between.
        callback?(url)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        controller.dismiss(animated: true)
        schedulePickerWindowTeardown()
        onPicked = nil
        // Cancel is not an error: nothing to report, no alert.
        FileImportDiagnostics.record("cancelled")
    }
}

// MARK: - QR code sheet (FlClash dialogs.showQrCode)

/// QR-code dialog (upstream dialogs.showQrCode → showCommonDialog
/// AlertDialog): a centred floating card over a dimmed scrim, not
/// a sheet. The scrim tap (in the overlay) and the 关闭 button
/// both close it.
private struct ProfileQRCodeDialog: View {
    let profile: Profile
    let onClose: () -> Void
    /// Generated off the main thread (see the .task below): the
    /// CIFilter + CIContext render used to run inside body
    /// evaluation and stall the sheet's first frame, title included.
    @State private var qrImage: UIImage?
    @State private var qrGenerated = false

    private static func makeQRImage(for profile: Profile) -> UIImage? {
        guard let urlString = profile.urlString,
              let data = urlString.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(profile.name)
                .font(.headline)
                .multilineTextAlignment(.center)
            if let image = qrImage {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 240, height: 240)
            } else if !qrGenerated {
                ProgressView()
                    .frame(width: 240, height: 240)
            } else {
                Text("profiles.qr.noLink".l10n)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let urlString = profile.urlString {
                Text(urlString)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .multilineTextAlignment(.center)
            }
            Text("profiles.qr.hint".l10n)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("common.close".l10n) { onClose() }
                // v0.2.218 P2-7: a Tint text button, not a solid
                // prominent one (upstream dialog close = TextButton).
                .buttonStyle(UpstreamTintButtonStyle())
        }
        .padding(24)
        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
        .task {
            let image = await Task.detached(priority: .userInitiated) {
                Self.makeQRImage(for: profile)
            }.value
            qrImage = image
            qrGenerated = true
        }
    }
}

// Profile preview (FlClash profiles/preview.dart): ONLY the
// built-config editor — PreviewProfileView is an EditorPage over the
// merged effective config (profile.build). There are no "原始 YAML"
// or "节点列表" tabs; the raw YAML is read from the Edit page's file
// row and the node list lives in Proxies.
struct ProfilePreviewView: View {
    let profile: Profile
    @EnvironmentObject private var profileStore: ProfileStore
    @Environment(\.dismiss) private var dismiss
    @State private var builtText: String?
    @State private var previewError: String?
    /// v0.2.192 (C-40, upstream preview.dart: the preview IS an
    /// EditorPage): find goes through the top-bar search icon,
    /// not a permanent card; the ⋯ menu carries undo / redo /
    /// font size / line wrap (editor.dart:397-440). Undo/redo are
    /// disabled — the preview is read-only, there is nothing to
    /// undo. The font size / wrap share the editor's settings
    /// with ConfigEditorView (one upstream editorFontSize /
    /// editorLineWrap).
    @State private var showFind = false
    @State private var findText = ""
    @State private var findIndex = 0
    @AppStorage("ConcordiOS.editorFontSize") private var fontSizeRaw = "standard"
    @AppStorage("ConcordiOS.editorLineWrap") private var lineWrap = true

    private var editorFontSize: EditorFontSize {
        EditorFontSize(rawValue: fontSizeRaw) ?? .standard
    }

    /// Case-insensitive literal matches of the find text.
    private var findMatches: [NSRange] {
        guard let built = builtText, !findText.isEmpty else { return [] }
        let ns = built as NSString
        var out: [NSRange] = []
        var from = 0
        while from < ns.length {
            let range = ns.range(of: findText, options: [.caseInsensitive], range: NSRange(location: from, length: ns.length - from))
            guard range.location != NSNotFound else { break }
            out.append(range)
            from = range.location + max(range.length, 1)
        }
        return out
    }

    /// The built text with every find match highlighted (the
    /// current match in the accent colour). No scroll-to-match:
    /// the text is one Text view, so matches are highlighted in
    /// place rather than scrolled to.
    private var highlightedText: NSAttributedString {
        guard let built = builtText else { return NSAttributedString(string: "") }
        let result = NSMutableAttributedString(string: built)
        for (index, range) in findMatches.enumerated() {
            result.addAttribute(
                .backgroundColor,
                value: index == findIndex ? UIColor(ConcordTheme.accent).withAlphaComponent(0.35) : UIColor.systemGray4,
                range: range)
        }
        return result
    }

    private func stepFind(by delta: Int) {
        let matches = findMatches
        guard !matches.isEmpty else { return }
        findIndex = (findIndex + delta + matches.count) % matches.count
    }

    private var findBar: some View {
        HStack(spacing: 8) {
            TextField("profiles.editor.findPlaceholder".l10n, text: $findText)
                .font(.footnote.weight(.semibold))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: findText) { _, _ in findIndex = 0 }
            if !findText.isEmpty {
                Text(findMatches.isEmpty ? "profiles.editor.noMatch".l10n : "\(findIndex + 1)/\(findMatches.count)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button { stepFind(by: -1) } label: {
                    Image(systemName: "chevron.up")
                }
                // v0.2.216 P1-9: the find-bar step buttons swell.
                .buttonStyle(UpstreamSwellButtonStyle())
                .disabled(findMatches.isEmpty)
                Button { stepFind(by: 1) } label: {
                    Image(systemName: "chevron.down")
                }
                // v0.2.216 P1-9: the find-bar step buttons swell.
                .buttonStyle(UpstreamSwellButtonStyle())
                .disabled(findMatches.isEmpty)
                Button { findText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(UpstreamTintButtonStyle())
            }
        }
        .font(.footnote.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if showFind {
                    findBar
                }
                ScrollView(lineWrap ? .vertical : [.vertical, .horizontal]) {
                    if let error = previewError {
                        Text(error).font(.footnote).foregroundStyle(.red).padding()
                    } else if builtText != nil {
                        Text(AttributedString(highlightedText))
                            .font(.system(size: editorFontSize.value, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: !lineWrap, vertical: false)
                            .frame(maxWidth: lineWrap ? .infinity : nil, alignment: .leading)
                            .padding()
                    } else {
                        ProgressView().padding()
                    }
                }
                // v0.2.66: tab-bar clearance for pushed pages
                .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
            }
            .background(ConcordTheme.pageBackground)
            .navigationTitle(profile.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFind.toggle() } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 16))
                            .foregroundStyle(Color(.label))
                            .frame(width: 44, height: 44)
                    }
                    // v0.2.216 P1-9: a top-bar single button swells
                    // + tints together.
                    .buttonStyle(UpstreamSwellTintButtonStyle())
                    .accessibilityLabel("查找")
                    .disabled(builtText == nil)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // Read-only preview: no undo stack, so both
                        // are disabled (upstream EditorPage still
                        // lists them).
                        Button {} label: {
                            Label("撤销", systemImage: "arrow.uturn.backward")
                        }
                        .disabled(true)
                        Button {} label: {
                            Label("重做", systemImage: "arrow.uturn.forward")
                        }
                        .disabled(true)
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
                            // v0.2.216 C5: the row-level Ink comes
                            // with the style. hidesLabel stays false
                            // — the style draws the Toggle's own
                            // "自动换行" label, so it is not drawn
                            // twice.
                            .toggleStyle(UpstreamToggleStyle())
                    } label: {
                        // v0.2.216 P1-8 (C4): a Menu label gets no
                        // ButtonStyle — the merged swell+tint press
                        // effect comes from UpstreamPressEffect.
                        UpstreamPressEffect {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 16))
                                .foregroundStyle(Color(.label))
                                .frame(width: 44, height: 44)
                                .accessibilityLabel("更多")
                        }
                    }
                }
            }
            .task {
                if builtText == nil {
                    switch await profileStore.buildProfileText(profile) {
                    case .success(let built):
                        builtText = built
                        previewError = nil
                    case .failure(let error):
                        previewError = error.localizedDescription
                    }
                }
            }
        }
    }
}

// MARK: - Custom subscription runtime-config preview (v0.2.192 PF4)

/// The custom subscription baked into the active profile's YAML
/// (or a minimal template when there is no active profile),
/// read-only text with copy — the same preview surface the
/// editor pushes (CustomSubscriptionEditorView's private
/// CustomSubscriptionPreviewPage, custom.dart:215-221), reached
/// here from the custom card's context menu (upstream
/// profiles.dart:473-484: custom → 重命名 + 运行时配置).
/// Baking runs off the main thread (v0.2.191 Bug A) and the text
/// renders in a UITextView, so a large baked config neither
/// freezes the push nor stalls layout.
private struct CustomSubscriptionRuntimePreviewView: View {
    let subscription: CustomSubscription
    @EnvironmentObject private var profileStore: ProfileStore
    @State private var copied = false
    @State private var bakedText: String? = nil

    var body: some View {
        Group {
            if let bakedText {
                CustomSubscriptionPreviewTextView(text: bakedText)
            } else {
                ProgressView("正在生成运行时配置…")
            }
        }
        .task {
            let base = profileStore.activeProfileYAML()
                ?? "mode: rule\nproxies: []\nproxy-groups: []\nproxy-providers: {}\nrule-providers: {}\nrules: []\n"
            let subscription = subscription
            let baked = await Task.detached(priority: .userInitiated) {
                CustomSubscriptionStore.bake(subscription, into: base)
            }.value
            guard !Task.isCancelled else { return }
            bakedText = baked
        }
        .background(ConcordTheme.pageBackground)
        .navigationTitle("运行时配置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(copied ? "common.copied".l10n : "common.copy".l10n) {
                    if let bakedText {
                        UIPasteboard.general.string = bakedText
                        copied = true
                    }
                }
                // v0.2.216 P1-8: top-bar text buttons swell + tint
                // together.
                .buttonStyle(UpstreamSwellTintButtonStyle())
                .disabled(bakedText == nil)
            }
        }
    }
}

/// Read-only monospaced text view for the baked runtime config
/// (same UITextView surface as the editor's BakedYamlTextView:
/// large documents lay out incrementally instead of blocking the
/// main thread like one SwiftUI Text would).
private struct CustomSubscriptionPreviewTextView: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        view.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: ConcordTheme.pushedPageClearance, right: 0)
        view.scrollIndicatorInsets = view.contentInset
        view.text = text
        return view
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }
    }
}
