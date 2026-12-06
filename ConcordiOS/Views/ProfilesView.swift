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
// - Custom profiles ARE a ProfileKind now (.custom, v0.2.247) and
//   live in CustomProfileStore (upstream-shaped model, no bake);
//   they render as their own cards in the same grid below the
//   url/file profiles (FlClash _ProfilesGridView by type) via
//   customProfileCard. There is no rename action on the card menu
//   (renaming happens via the editor's title menu — upstream
//   custom.dart title menu). The groups-count chip upstream shows
//   only on custom cards (FlClash profiles.dart:532-533,
//   _GroupsCountChip) is OMITTED in v0.2.247 per the 247 card spec
//   (name + updated time + selected check) — known upstream delta,
//   restorable in one row.
// - subscriptionInfo (used/total traffic, expiry) is stored on
//   Profile from the download's subscription-userinfo header, so
//   the card subtitle is the FlClash usage line when present and
//   the 远程 (URL) / 本地 (file) fallback otherwise; expiry shows
//   as "剩余 N 天" (≤ 7 天红色警告）.
// - "从手机发送" is TV-only in FlClash and has no iOS equivalent;
//   it is skipped.
// - 运行时配置 opens the merged-config preview (FlClash
//   profiles.dart:532-540); the YAML editor is reached from the
//   Edit page's file row instead.

enum ProfileNavDestination: Hashable {
    case nodeSources
    case visualConfig
    /// v0.2.247: an upstream-shaped custom profile
    /// (CustomProfileStore). Bool = isNew — only true when the
    /// profile was just created from the + 自定义 menu item
    /// (drives the editor's discard-if-untouched +
    /// rename-before-leaving PopGuard).
    case customProfile(UUID, Bool)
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
    /// v0.2.247: upstream-shaped custom profiles
    /// (CustomProfileStore.shared — the view does not own it).
    @ObservedObject private var customStore = CustomProfileStore.shared
    // Type-erased path prevents the iOS 17 navigation engine from comparing
    // this enum-only array against destinations installed by child pages.
    @State private var navPath = NavigationPath()
    @State private var pendingScannedText: String?
    /// v0.2.167 (B): the shared push depth (NavDepthStore) — the
    /// tab bar hides while this stack has a pushed page.
    @ObservedObject private var navDepthStore = NavDepthStore.shared
    /// Unified import form (upstream showNamedUrlsForm /
    /// showFormSheet): ONE item is the single source — the text
    /// handed in ("" from the + menu, the scanned text from the
    /// scan page) and whether to auto-import it. No separate Bool
    /// + scanned-text state.
    @State private var unifiedImportDraft: UnifiedImportDraft?
    @State private var reorderDraft: ProfileReorderDraft?
    @State private var qrProfile: Profile?
    /// Export (upstream _handleExportFile): the system save-file
    /// picker + a success banner — no share sheet. The document
    /// is the single source for the fileExporter.
    @State private var showFileExporter = false
    @State private var exportDocument: ProfileExportDocument?
    @State private var exportFileName = "config.yaml"
    @State private var deleteTarget: Profile?
    /// v0.2.247: the custom profile awaiting delete confirm
    /// (separate target — the shared alert below serves both).
    @State private var deleteCustomTarget: CustomProfile?
    @State private var updatingIDs: Set<UUID> = []
    @State private var isUpdatingAll = false
    @State private var copyNotice: String?
    @State private var alertMessage: String?
    /// The + menu's 文件 importer, kept alive so the age-key
    /// prompt (below) can retry the same file with the key.
    @State private var fileImporter: UnifiedImporter?
    @State private var showAgeKeyPrompt = false
    @State private var ageKeyInput = ""
    @State private var showAddMenu = false

    /// v0.2.247: custom profiles count as profiles for the bar
    /// actions (upstream profiles.dart shows them when profiles
    /// exist — any type).
    private var hasProfiles: Bool { !profileStore.profiles.isEmpty || !customStore.profiles.isEmpty }

    var body: some View {
        NavigationStack(path: $navPath) {
            // FlClash profiles.dart:230-262 _revealSelected: open
            // with the current profile visible.
            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(spacing: 8) {
                        if let notice = copyNotice {
                            Text(notice)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.green, in: RoundedRectangle(cornerRadius: 12))
                        }
                        if profileStore.profiles.isEmpty && customStore.profiles.isEmpty {
                            emptyState
                        } else {
                            profileGrid
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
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
            .safeAreaInset(edge: .top, spacing: 0) {
                profilePageBar
            }
            .toolbar(.hidden, for: .navigationBar)
            .overlayPreferenceValue(ProfileAddMenuAnchorKey.self) { anchor in
                GeometryReader { geometry in
                    if showAddMenu, let anchor {
                        let rect = geometry[anchor]
                        ReferenceAnchoredMenuOverlay(anchor: rect, availableSize: geometry.size,
                                                     items: addProfileMenuItems, identifier: "profiles.addMenu") {
                            showAddMenu = false
                        }
                    }
                }
            }
            .navigationDestination(for: ProfileNavDestination.self) { destination in
                // Each destination owns its chrome. Hidden editors/scanner
                // must not install a native appearance resolver at this boundary.
                Group {
                    switch destination {
                    case .nodeSources:
                    NodeSourcesView()
                case .visualConfig:
                    VisualConfigView()
                case .customProfile(let id, let isNew):
                    CustomProfileView(profileID: id, isNew: isNew)
                case .extend(let id):
                    if let profile = profileStore.profiles.first(where: { $0.id == id }) {
                        ExtendConfigView(profile: profile)
                    } else {
                        ContentUnavailableView("profiles.deleted".l10n, systemImage: "trash")
                            .concordNativeNavigationChrome()
                    }
                case .edit(let id):
                    if let profile = profileStore.profiles.first(where: { $0.id == id }) {
                        EditProfileView(profile: profile)
                    } else {
                        ContentUnavailableView("profiles.deleted".l10n, systemImage: "trash")
                            .concordNativeNavigationChrome()
                    }
                case .preview(let id):
                    if let profile = profileStore.profiles.first(where: { $0.id == id }) {
                        ProfilePreviewView(profile: profile)
                    } else {
                        ContentUnavailableView("profiles.deleted".l10n, systemImage: "trash")
                            .concordNativeNavigationChrome()
                    }
                case .scan:
                    // The scanner is pushed in THIS stack, not a nested stack.
                    // Queue its result until the push has popped before opening
                    // a form sheet; do not present and pop in the same update.
                    ScanImportView(onScanned: { text in
                        pendingScannedText = text
                    }, ownsNavigationStack: false)
                    }
                }
            }
            .sheet(item: $unifiedImportDraft) { draft in
                UnifiedImportView(profileStore: profileStore, initialText: draft.text, autoImport: draft.autoImport)
            }
            .sheet(item: $reorderDraft) { draft in
                ProfileReorderSheet(draft: draft) { profiles, customIDs in
                    profileStore.reorderProfiles(profiles)
                    let ordered = ProfileOrdering.reconciledIDs(requested: customIDs,
                                                               existing: customStore.profiles.map(\.id))
                    for (target, id) in ordered.enumerated() {
                        guard let source = customStore.profiles.firstIndex(where: { $0.id == id }),
                              source != target else { continue }
                        customStore.moveProfile(fromOffsets: IndexSet(integer: source),
                                                toOffset: source < target ? target + 1 : target)
                    }
                }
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
            // One alert for the whole page (two .alert modifiers on
            // the same view fight each other): it shows either the
            // delete confirmation (url/file profile or custom
            // profile) or a plain message alert.
            .alert("profiles.notice.title".l10n, isPresented: Binding(
                get: { alertMessage != nil || deleteTarget != nil || deleteCustomTarget != nil },
                set: { if !$0 { alertMessage = nil; deleteTarget = nil; deleteCustomTarget = nil } }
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
                } else if deleteCustomTarget != nil {
                    Button("common.delete".l10n, role: .destructive) {
                        if let custom = deleteCustomTarget {
                            deleteCustomTarget = nil
                            // Same rule as url/file profiles: deleting
                            // the active custom profile switches to
                            // the next one (or the minimal direct
                            // config when none remain).
                            Task {
                                await profileStore.deleteCustomProfile(custom)
                                if let error = profileStore.lastError {
                                    alertMessage = error
                                }
                            }
                        } else {
                            deleteCustomTarget = nil
                        }
                    }
                    Button("common.cancel".l10n, role: .cancel) { deleteCustomTarget = nil }
                } else {
                    Button("common.ok".l10n, role: .cancel) {}
                }
            } message: {
                if let profile = deleteTarget {
                    Text(deleteMessage(for: profile))
                } else if let custom = deleteCustomTarget {
                    Text(deleteCustomMessage(for: custom))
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
            showAddMenu = false
            navDepthStore.setDepth(count, forTab: AppTab.profiles.rawValue)
            if count == 0, let text = pendingScannedText {
                pendingScannedText = nil
                unifiedImportDraft = UnifiedImportDraft(text: text, autoImport: true)
            }
        }
        .onAppear {
            navDepthStore.setDepth(navPath.count, forTab: AppTab.profiles.rawValue)
        }
    }

    // MARK: - Add menu (FlClash AddProfileMenu, minus TV-only
    // "从手机发送" which has no iOS equivalent)

    private var profilePageBar: some View {
        HStack(spacing: 8) {
            Text("title.profiles".l10n)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(ConcordTheme.onSurface)
            Spacer(minLength: 8)
            if hasProfiles && !picker {
                // All three actions occur in the complete Android recording.
                UpstreamBarButtonGroup(
                    firstSystemName: "arrow.clockwise",
                    firstLabel: "common.update".l10n,
                    firstAction: { Task { await updateAll() } },
                    firstDisabled: isUpdatingAll,
                    secondSystemName: "line.3.horizontal.decrease",
                    secondLabel: "profiles.sort".l10n,
                    secondAction: {
                        reorderDraft = ProfileReorderDraft(profiles: profileStore.profiles,
                                                          customs: customStore.profiles)
                    },
                    backgroundRole: .pageRaised
                )
                .accessibilityIdentifier("profiles.refreshSort")
                Button { showAddMenu.toggle() } label: {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(ConcordTheme.onSurface)
                        .frame(width: 44, height: 44)
                        .background(ConcordTheme.cardBackground, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("profiles.add".l10n)
                .accessibilityIdentifier("profiles.add")
                .anchorPreference(key: ProfileAddMenuAnchorKey.self, value: .bounds) { $0 }
            }
        }
        .frame(height: 56)
        .padding(.horizontal, 16)
        .background(ConcordTheme.pageBackground)
    }

    // This view owns presentation. The shared component renders menu content
    // only; a native Menu/popover would restore the wide, right-icon iOS menu.
    private var addProfileMenuItems: [ReferenceScreenshotMenuItem] {
        [
            ReferenceScreenshotMenuItem(title: "二维码", systemImage: "qrcode", accessibilityID: "profiles.addMenu.qr") {
                showAddMenu = false
                navPath.append(ProfileNavDestination.scan)
            },
            ReferenceScreenshotMenuItem(title: "profiles.addMenu.file".l10n, systemImage: "doc.badge.arrow.up",
                                        accessibilityID: "profiles.addMenu.file") {
                showAddMenu = false
                FileImportPresenter.shared.present { [weak store = profileStore] url in
                    guard store != nil else { return }
                    self.handlePickedFile(.success(url))
                }
            },
            ReferenceScreenshotMenuItem(title: "profiles.addMenu.link".l10n, systemImage: "icloud.and.arrow.down",
                                        accessibilityID: "profiles.addMenu.link") {
                showAddMenu = false
                unifiedImportDraft = UnifiedImportDraft(text: "", autoImport: false)
            },
            ReferenceScreenshotMenuItem(title: "自定义", systemImage: "square.grid.2x2", dividerBefore: true,
                                        accessibilityID: "profiles.addMenu.custom", gridPlus: true) {
                showAddMenu = false
                let profile = customStore.addProfile(name: "未命名")
                navPath.append(ProfileNavDestination.customProfile(profile.id, true))
            }
        ]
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
            if !picker {
                Button { showAddMenu.toggle() } label: {
                    Label("profiles.add".l10n, systemImage: "plus.circle")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(ConcordTheme.onSurface)
                        .padding(.horizontal, 20)
                        .frame(height: 44)
                        .background(ConcordTheme.cardBackground, in: Capsule())
                }
                .buttonStyle(.plain)
                .anchorPreference(key: ProfileAddMenuAnchorKey.self, value: .bounds) { $0 }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    // MARK: - Grid of cards (FlClash _ProfilesGrid / ProfileItem)
    //
    // FlClash renders custom profiles directly in this grid
    // (_ProfilesGridView by type): url/file profiles first, then
    // the custom profiles (upstream _ProfilesGrid — custom profiles
    // are profiles too). Tap activates (upstream _ProfileItem: tap
    // = onChanged = select); the editor lives in the long-press
    // menu only.

    private var profileGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 300), spacing: 8)],
            spacing: 8
        ) {
            ForEach(profileStore.profiles.filter { $0.kind != .custom }) { profile in
                profileCard(profile)
                    .id(profile.id)
            }
            ForEach(customStore.profiles) { custom in
                customProfileCard(custom)
                    .id(custom.id)
            }
        }
    }

    /// A custom profile as a grid card (FlClash custom
    /// ProfileItem, profiles.dart:532-573): name + subtitle
    /// "自定义" (upstream _subtitle for ProfileType.custom) +
    /// updated time + the blue check on the selected one — the
    /// same shape as a url/file card. Tap ACTIVATES the profile
    /// (builds its YAML and applies it, see
    /// ProfileStore.activateCustomProfile); the editor lives in
    /// the long-press menu only. v0.2.247: no groups-count chip
    /// (upstream _GroupsCountChip shows one on custom cards, but
    /// the 247 card spec is name + updated time + selected check).
    private func customProfileCard(_ custom: CustomProfile) -> some View {
        Button {
            Task { await activateCustom(custom) }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(custom.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ConcordTheme.onSurface)
                        .lineLimit(1)
                    Text(ProfileKind.custom.rawValue)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .lineLimit(1)
                }
                Spacer()
                Text(ConcordRelativeTime.string(since: custom.updatedAt))
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                if profileStore.activeCustomProfileID == custom.id {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(ConcordTheme.accent)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 64)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: ConcordTheme.cardRadius))
        }
        // v0.2.216 P1-9: the whole card is a Button with Ink —
        // the ink follows the card's 28pt corners.
        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 28))
        .contextMenu {
            Button { navPath.append(ProfileNavDestination.customProfile(custom.id, false)) } label: {
                Label("common.edit".l10n, systemImage: "square.and.pencil")
                    .font(.subheadline)
            }
            Button {
                if let duplicate = customStore.duplicateProfile(custom) {
                    navPath.append(ProfileNavDestination.customProfile(duplicate.id, false))
                }
            } label: {
                Label("复制", systemImage: "plus.square.on.square")
                    .font(.subheadline)
            }
            Button(role: .destructive) { deleteCustomTarget = custom } label: {
                Label("common.delete".l10n, systemImage: "trash")
                    .font(.subheadline)
            }
        }
    }

    /// Activates a custom profile (upstream _ProfileItem tap =
    /// onChanged = select). A build/validation failure REFUSES the
    /// switch and shows the reason in alertMessage (never silent).
    private func activateCustom(_ custom: CustomProfile) async {
        await profileStore.activateCustomProfile(custom)
        if let error = profileStore.lastError {
            alertMessage = error
        }
    }

    private func profileCard(_ profile: Profile) -> some View {
        Button {
            Task { await activate(profile) }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(profile.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ConcordTheme.onSurface)
                        .lineLimit(1)
                    // FlClash card subtitle: the usage line when
                    // the provider sent subscription-userinfo, else
                    // the 远程 / 本地 fallback.
                    Text(profileSubtitle(profile))
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .lineLimit(1)
                    // FlClash _GroupsCountChip (profiles.dart:585)
                    // shows ONLY on custom-type profile cards, and
                    // url/file cards never carry it. Custom profiles
                    // render as their own cards (customProfileCard
                    // above), which omits the chip per the v0.2.247
                    // card spec — known upstream delta.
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
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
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
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 64)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: ConcordTheme.cardRadius))
        }
        // v0.2.216 P1-9: the ink follows the card's 28pt corners
        // (was the style's 16pt default).
        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 28))
        .contextMenu {
            if !updatingIDs.contains(profile.id) && !isUpdatingAll {
                Button { navPath.append(ProfileNavDestination.edit(profile.id)) } label: {
                    Label("common.edit".l10n, systemImage: "square.and.pencil")
                        .font(.subheadline)
                }
                Button { navPath.append(ProfileNavDestination.extend(profile.id)) } label: {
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
                        navPath.append(ProfileNavDestination.preview(profile.id))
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

    // Reorder UI is data-driven below (ProfileReorderSheet), not a Boolean
    // presentation plus a separate array that can open with an empty snapshot.

    // MARK: - Actions

    private func activate(_ profile: Profile) async {
        await profileStore.activate(profile)
        if let error = profileStore.lastError {
            alertMessage = error
        }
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
        // here too, and re-apply the active config when it
        // references one (v0.2.247: the active config may be a
        // custom profile whose rule provider links the record, or
        // a url/file profile naming it). A failed download is
        // listed with the profile failures (the old content stays
        // in place).
        let clashStore = ClashProviderStore()
        for record in clashStore.providers {
            if await clashStore.updateContent(for: record) {
                await profileStore.reapplyActiveForRuleProviderRecord(id: record.id, label: record.label)
            } else {
                failures.append((record.label, "更新失败"))
            }
        }
        if !failures.isEmpty {
            alertMessage = "\("profiles.notice.updateFailedPrefix".l10n)\(failures.count)\("profiles.notice.updateFailedSuffix".l10n)\n"
                + failures.map { "· \($0.name)：\($0.error)" }.joined(separator: "\n")
        }
    }

    /// Profiles that use this custom profile as a provider
    /// (FlClash profilesAction.providerUsers, profiles.dart:288-310
    /// providerInUse — the same delete confirm upstream shows for
    /// every profile type, custom included): deleting the profile
    /// breaks their provider reference, so the confirm names them.
    ///
    /// Upstream asks the core's reference graph (its database
    /// profileIdsUsing / profileIdsUsingRuleProvider); the core
    /// has no such query and no profile concept, so this is the
    /// Swift-side equivalent: a url/file profile references the
    /// custom profile when its YAML defines a proxy-provider of
    /// that name or a group USES it (`use:` — upstream checks only
    /// proxy-kind use, providers/actions/profiles.dart:82-92), and
    /// another custom profile references it when a group USES it
    /// by name. DEFINING a provider of that name is NOT use — the
    /// definition has its own URL and the profile is never
    /// consulted for it. All checks are name-based — a provider is
    /// referenced by name, never by id.
    private func customProfileUsers(of custom: CustomProfile) -> [String] {
        var users: [String] = []
        for profile in profileStore.profiles {
            guard let path = profileStore.absolutePathForPreflight(profile),
                  let text = try? String(contentsOfFile: path, encoding: .utf8),
                  let doc = try? YamlParser.parse(text),
                  case .object(let top) = doc else { continue }
            var referenced = false
            if case .object(let providers) = top["proxy-providers"], providers[custom.name] != nil {
                referenced = true
            }
            if !referenced, case .array(let groups) = top["proxy-groups"] {
                for group in groups {
                    guard case .object(let groupObject) = group,
                          case .array(let use) = groupObject["use"] else { continue }
                    if use.contains(where: { if case .string(let entry) = $0 { return entry == custom.name }; return false }) {
                        referenced = true
                        break
                    }
                }
            }
            if referenced { users.append(profile.name) }
        }
        users.append(contentsOf: customStore.profiles
            .filter { $0.id != custom.id }
            .filter { other in other.groups.contains { $0.useProviders.contains(custom.name) } }
            .map { $0.name })
        return users
    }

    /// Delete confirm for a url/file profile (v0.2.247: the old
    /// custom-subscription providerUsers branch is gone with the
    /// bake system — url/file profiles have no in-use lookup left;
    /// the in-use variant lives on the custom-profile confirm
    /// below, mirroring upstream's providerInUse).
    private func deleteMessage(for profile: Profile) -> String {
        "\("profiles.delete.confirmPrefix".l10n)\(profile.name)\("profiles.delete.confirmSuffix".l10n)"
    }

    /// Delete confirm for a custom profile (upstream
    /// _handleDeleteProfile → providerInUse when other profiles
    /// use it as a provider).
    private func deleteCustomMessage(for custom: CustomProfile) -> String {
        let users = customProfileUsers(of: custom)
        guard !users.isEmpty else { return "\("profiles.delete.confirmPrefix".l10n)\(custom.name)\("profiles.delete.confirmSuffix".l10n)" }
        return "\("common.quote.open".l10n)\(custom.name)\("profiles.delete.usedByPrefix".l10n)\(users.joined(separator: "common.listSeparator".l10n))\("profiles.delete.usedByMiddle".l10n)\("profiles.delete.confirmPrefix".l10n)\(custom.name)\("profiles.delete.confirmSuffix".l10n)"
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
            .concordNativeNavigationChrome()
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

// MARK: - Data-driven profile ordering
private struct ProfileReorderDraft: Identifiable {
    let id = UUID()
    let profiles: [Profile]
    let customs: [CustomProfile]
}

private struct ProfileReorderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var profiles: [Profile]
    @State private var customs: [CustomProfile]
    let onSave: ([Profile], [UUID]) -> Void

    init(draft: ProfileReorderDraft, onSave: @escaping ([Profile], [UUID]) -> Void) {
        _profiles = State(initialValue: draft.profiles)
        _customs = State(initialValue: draft.customs)
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 44)
                        .background(ConcordTheme.cardBackground, in: Circle())
                }
                .accessibilityLabel("关闭")
                Spacer()
                Text("配置排序").font(.system(size: 17, weight: .regular))
                Spacer()
                Button {
                    onSave(profiles, customs.map(\.id))
                    dismiss()
                } label: {
                    Image(systemName: "checkmark")
                        .frame(width: 44, height: 44)
                        .background(ConcordTheme.cardBackground, in: Circle())
                }
                .accessibilityLabel("保存排序")
            }
            .buttonStyle(.plain)
            .font(.system(size: 20, weight: .regular))
            .foregroundStyle(ConcordTheme.onSurface)
            .frame(height: 56)
            .padding(.horizontal, 16)
            List {
                ForEach(profiles) { profile in
                    Text(profile.name).font(.body).foregroundStyle(Color(.label))
                        .frame(minHeight: 44)
                        .listRowBackground(ConcordTheme.cardBackground)
                }
                .onMove { profiles.move(fromOffsets: $0, toOffset: $1) }
                ForEach(customs) { profile in
                    Text(profile.name).font(.body).foregroundStyle(Color(.label))
                        .frame(minHeight: 44)
                        .listRowBackground(ConcordTheme.cardBackground)
                }
                .onMove { customs.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))
        }
        .background(ConcordTheme.sheetBackground)
        .presentationDetents([.fraction(0.5625), .fraction(0.9)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .presentationBackground(ConcordTheme.sheetBackground)
    }
}

// Anchor preferences keep the narrow menu attached to the actual add control
// after rotation, split-screen resizing, or an empty/nonempty-state change.
private struct ProfileAddMenuAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

// MARK: - Reference layout components
// Internal (not private): other configuration views use these declarations.
// Kept in an existing target member so no Xcode project-file change is needed.
struct ReferenceScreenshotMenuItem {
    let title: String
    let systemImage: String
    let dividerBefore: Bool
    let isEnabled: Bool
    let accessibilityID: String?
    let gridPlus: Bool
    let hasSubmenu: Bool
    let action: () -> Void

    init(title: String, systemImage: String, dividerBefore: Bool = false,
         isEnabled: Bool = true, accessibilityID: String? = nil, gridPlus: Bool = false,
         hasSubmenu: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.dividerBefore = dividerBefore
        self.isEnabled = isEnabled
        self.accessibilityID = accessibilityID
        self.gridPlus = gridPlus
        self.hasSubmenu = hasSubmenu
        self.action = action
    }
}

/// Menu CONTENT only: the owning page supplies state, anchors and outside-tap
/// dismissal. Never wrap this in SwiftUI Menu or a system popover.
struct ReferenceScreenshotMenu: View {
    let items: [ReferenceScreenshotMenuItem]
    var width: CGFloat = 168
    var maxHeight: CGFloat? = nil
    var identifier: String = "reference.menu"
    var onContentHeightChange: (CGFloat) -> Void = { _ in }
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 16
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView(.vertical) {
            menuContent
                .fixedSize(horizontal: false, vertical: true)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: width, height: min(maxHeight ?? .greatestFiniteMagnitude,
                                       contentHeight > 0 ? contentHeight : ReferenceMenuLayout.minimumHeight(items)))
        .background(alignment: .top) {
            // Measure the same rows at their real width, but with an unbounded
            // vertical proposal, independently of the scroll viewport/cap.
            menuContent
                .frame(width: width)
                .fixedSize(horizontal: false, vertical: true)
                .background {
                    GeometryReader { geometry in
                        Color.clear
                            .onAppear { updateContentHeight(geometry.size.height) }
                            .onChange(of: geometry.size.height) { _, height in
                                updateContentHeight(height)
                            }
                    }
                }
                // Keep the natural-size measuring subtree laid out without
                // depending on preference propagation through hidden content.
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 28))
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .shadow(color: .black.opacity(0.12), radius: 16, x: 0, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private func updateContentHeight(_ measuredHeight: CGFloat) {
        guard measuredHeight.isFinite, measuredHeight > 0 else { return }
        let height = ceil(measuredHeight)
        // Width/rows determine this size, never contentHeight or maxHeight.
        // Share one deduplicated update path for appearance and later reflow.
        guard contentHeight != height else { return }
        contentHeight = height
        onContentHeightChange(height)
    }

    private var menuContent: some View {
            VStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { index in
                    let item = items[index]
                    if item.dividerBefore && index > 0 {
                        Rectangle()
                            .fill(ConcordTheme.onSurface.opacity(0.14))
                            .frame(height: 1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                            .accessibilityHidden(true)
                    }
                    Button(action: item.action) {
                        HStack(spacing: 12) {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: item.systemImage)
                                    .font(.system(size: 20, weight: .regular))
                                if item.gridPlus {
                                    // Reference: three grid cells + a top-right plus,
                                    // not a four-cell grid with a bottom badge.
                                    Image(systemName: "plus")
                                        .font(.system(size: 9, weight: .semibold))
                                        .frame(width: 10, height: 10)
                                        .background(ConcordTheme.cardBackground)
                                }
                            }
                            .frame(width: 20, height: 20)
                            .accessibilityHidden(true)
                            Text(item.title)
                                .font(.system(size: textSize, weight: .regular))
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            if item.hasSubmenu {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12))
                                    .accessibilityHidden(true)
                            }
                        }
                        .foregroundStyle(ConcordTheme.onSurface)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 47, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!item.isEnabled)
                    .opacity(item.isEnabled ? 1 : 0.38)
                    .accessibilityIdentifier(item.accessibilityID ?? "\(identifier).item.\(index)")
                }
            }
            .padding(.vertical, 8)
    }
}

private struct ReferenceMenuContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// popup.dart: card inset 8, item icon 20, divider 17, overAnchorEnd overlap 8.
/// 169/390 = 43.33%; four default-size rows total 4*47 + 17 + 16 = 221pt.
/// 168 remains the legacy content API default; roots opt into calibrated 169.
enum ReferenceMenuLayout {
    static let rootWidth: CGFloat = 169
    static let screenMargin: CGFloat = 16
    static let anchorOverlap: CGFloat = 8

    static func width(available: CGFloat, expanded: Bool) -> CGFloat {
        min(expanded ? 280 : rootWidth, max(0, available - 2 * screenMargin))
    }

    static func minimumHeight(_ items: [ReferenceScreenshotMenuItem]) -> CGFloat {
        CGFloat(items.count) * 47 + CGFloat(items.dropFirst().filter(\.dividerBefore).count) * 17 + 16
    }

    static func origin(anchor: CGRect, size: CGSize, width: CGFloat, height: CGFloat) -> CGPoint {
        let margin = min(screenMargin, max(0, size.width / 2))
        return CGPoint(x: max(margin, min(anchor.maxX - width, size.width - margin - width)),
                       y: max(0, min(anchor.minY - anchorOverlap, size.height - screenMargin - height)))
    }
}

/// Both pages resolve an Anchor<CGRect> from the real button in the same view
/// tree. Cover the trigger (not rect.maxY); bound long/AX menus and scroll them.
struct ReferenceAnchoredMenuOverlay: View {
    let anchor: CGRect
    let availableSize: CGSize
    let items: [ReferenceScreenshotMenuItem]
    let identifier: String
    var expanded = false
    let onDismiss: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var measuredHeight: CGFloat = 0

    var body: some View {
        let width = ReferenceMenuLayout.width(available: availableSize.width,
                                             expanded: expanded || dynamicTypeSize.isAccessibilitySize)
        let height = min(max(0, availableSize.height - 16),
                         measuredHeight > 0 ? measuredHeight : ReferenceMenuLayout.minimumHeight(items))
        let origin = ReferenceMenuLayout.origin(anchor: anchor, size: availableSize, width: width, height: height)
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
                .accessibilityLabel("关闭菜单")
                .accessibilityIdentifier("\(identifier).dismiss")
            ReferenceScreenshotMenu(items: items, width: width,
                                    maxHeight: max(0, availableSize.height - origin.y - 16), identifier: identifier,
                                    onContentHeightChange: { measuredHeight = $0 })
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, onDismiss)
                .offset(x: origin.x, y: origin.y)
        }
    }
}

/// Historical API name only: surfaces follow the upstream theme palette,
/// NOT hardcoded white. Used on pushed pages, never the 24-point tab root.
struct ReferenceWhitePageBar<Actions: View>: View {
    let title: String
    let onBack: () -> Void
    private let actions: Actions

    init(title: String, onBack: @escaping () -> Void,
         @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.onBack = onBack
        self.actions = actions()
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                Image(systemName: "arrow.left")
                    .font(.system(size: 20, weight: .regular))
                    .frame(width: 44, height: 44)
                    .background(ConcordTheme.cardBackground, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回")
            Text(title)
                .font(.system(size: 20, weight: .regular))
                .lineLimit(1)
            Spacer(minLength: 8)
            actions
        }
        .foregroundStyle(ConcordTheme.onSurface)
        .frame(height: 56)
        .padding(.horizontal, 16)
        .background(ConcordTheme.pageBackground)
    }
}
