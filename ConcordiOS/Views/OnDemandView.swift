import SwiftUI

// MARK: - On-demand rules (FlClash: lib/views/config/on_demand.dart)
// FlClash's on-demand page is the list of SSIDs with a per-SSID
// action: direct (直连 — the tunnel stays up and the core switches
// to direct mode on that Wi-Fi) or disconnect (不自动连接 — the
// system does not auto-connect the VPN on that Wi-Fi). An SSID not
// in the list is the default action: auto-connect like any other
// network. On iOS the disconnect action is one
// NEOnDemandRuleDisconnect per SSID plus a trailing
// NEOnDemandRuleConnect, installed by TunnelManager; the direct
// action is enforced by the extension's SsidDirectController, which
// reads the list from the App Group (ssid-direct.json) and switches
// the core's mode itself. Every change saves immediately.
//
// v0.2.234 (1:1): the 前置条件 card (location-permission row +
// red 点击授权 pill; 忽略电池优化 is Android-only), the SSID
// add/edit centred InputDialog (no 动作 picker — the action is
// changed from the row's long-press menu), the blue-wifi empty
// state ("SSIDs为空"), the single-sentence list footer, the ⊕
// white circle, multi-select delete with confirm, no swipe-delete.
// The 直连 action itself is a MuYu-fork feature upstream does NOT
// have — kept per the blanket rule, reachable from the row menu.
//
// Reading the current Wi-Fi name needs the wifi-info entitlement
// plus location permission (fork: "根据系统要求，获取Wi-Fi名称需要
// 您授予位置权限"). The permission is requested only from this
// page's button, never automatically; a denial is shown honestly
// and the SSID is never guessed.
//
// v0.2.159: title 按需运行 (upstream onDemand, l10n_zh:2344);
// the list section is 排除 SSID (upstream excludeSsids). KEPT
// functional: the 启用按需运行 toggle (upstream has no toggle on
// this page, but it is the only switch for the NEOnDemandRule
// install), the 当前 Wi-Fi section (only way to request location
// permission / add the current SSID), the 直连覆盖生效中 banner
// (live status) and the 重新应用按需规则 button. The list keeps
// its List structure (reorder, multi-select delete); only
// fonts/nav-bar/wording change.

struct OnDemandView: View {
    @ObservedObject private var store = OnDemandStore.shared
    @ObservedObject private var ssidDirect = SsidDirectStore.shared
    @Environment(\.scenePhase) private var scenePhase
    /// Multi-select delete (upstream on_demand.dart:332-360 — the
    /// SSID ListHeader carries the actions: ⊕ add when nothing is
    /// selected, delete + select-all while selecting).
    @State private var isSelecting = false
    @State private var selectedSSIDs: Set<String> = []
    @State private var showDeleteConfirm = false
    /// Add / edit dialog (upstream _handleAddOrUpdate InputDialog):
    /// the SSID being edited (nil = adding a new one) + its draft
    /// text. A new SSID defaults to direct (store.addSSID); a
    /// rename keeps the action. The 直连/不自动连接 action itself
    /// is changed from the row's long-press menu, not here —
    /// upstream has no action picker in the dialog.
    @State private var showSSIDDialog = false
    @State private var ssidDialogEditing: String?
    @State private var ssidDialogText = ""

    var body: some View {
        List {
            // v0.2.234: 前置条件 (upstream _buildPrerequisites) —
            // the location-permission row with the red 点击授权
            // pill. 忽略电池优化 is Android-only, do NOT add.
            // iOS needs location permission for the Wi-Fi name.
            Section {
                HStack {
                    Text("位置权限")
                        .font(.body)
                        .foregroundStyle(Color(.label))
                    Spacer()
                    locationAuthorizePill
                }
            } header: {
                Text("前置条件")
            } footer: {
                // Upstream locationPermissionDesc, minus the
                // Android "始终允许" sentence.
                Text("根据系统要求，获取 Wi-Fi 名称需要您授予位置权限。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if ssidDirect.overrideActive {
                Section {
                    HStack {
                        Image(systemName: "wifi")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("直连覆盖生效中")
                                .font(.subheadline)
                            Text(overrideDetail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let note = ssidDirect.mirrorNote {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("当前 Wi-Fi") {
                currentWiFiContent
            }
            Section("按需运行") {
                Toggle("启用按需运行", isOn: $store.enabled)
                    .toggleStyle(UpstreamToggleStyle())
            }
            Section {
                if store.excludedSSIDs.isEmpty {
                    // v0.2.234: upstream NullStatus — blue wifi
                    // illustration + "SSIDs为空", no description.
                    VStack(spacing: 12) {
                        OnDemandEmptyIllustration()
                        Text("SSIDs为空")
                            .font(.headline)
                            .foregroundStyle(Color(.label))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
                ForEach(store.excludedSSIDs, id: \.self) { ssid in
                    HStack {
                        if isSelecting {
                            // P2-4 (v0.2.218): upstream Checkbox animates
                            // 150 ms easeOut (fill fades in, check draws
                            // progressively) instead of swapping the SF
                            // symbol instantly.
                            UpstreamAnimatedCheckmark(isSelected: selectedSSIDs.contains(ssid))
                        }
                        Button {
                            if isSelecting {
                                toggleSSIDSelection(ssid)
                            } else {
                                openSSIDEditor(ssid: ssid)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ssid)
                                    .font(.body)
                                    .foregroundStyle(Color(.label))
                                Text(store.isDirect(ssid: ssid) ? "直连" : "不自动连接")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                        Spacer()
                    }
                    // B-54: no visible ⋯ menu, no swipe actions.
                    // The long-press menu changes the action (直连
                    // is a MuYu-fork feature upstream does NOT have
                    // — kept per the blanket rule, reachable here),
                    // edits, or enters multi-select.
                    .contextMenu {
                        Button {
                            UpstreamHaptics.tap()
                            store.setAction(ssid: ssid, direct: true)
                        } label: {
                            Label("直连", systemImage: store.isDirect(ssid: ssid) ? "checkmark" : "wifi")
                        }
                        Button {
                            UpstreamHaptics.tap()
                            store.setAction(ssid: ssid, direct: false)
                        } label: {
                            Label("不自动连接", systemImage: store.isDirect(ssid: ssid) ? "wifi.slash" : "checkmark")
                        }
                        Button {
                            UpstreamHaptics.tap()
                            openSSIDEditor(ssid: ssid)
                        } label: {
                            Label("编辑", systemImage: "square.and.pencil")
                        }
                        if !isSelecting {
                            Button("选择") {
                                UpstreamHaptics.tap()
                                isSelecting = true
                                selectedSSIDs = [ssid]
                            }
                        }
                    }
                }
                .onMove { from, to in
                    store.excludedSSIDs.move(fromOffsets: from, toOffset: to)
                }
            } header: {
                ssidSectionHeader
            } footer: {
                // Upstream excludeSsidsDesc — the single sentence.
                Text("连接到被排除 SSID 的 Wi-Fi 时，将会自动切换应用运行状态。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("重新应用按需规则") {
                    Task { await store.apply() }
                }
                // v0.2.219 (P4 F): a List section row — Ink.
                .buttonStyle(UpstreamInkButtonStyle())
                if let message = store.applyMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        // v0.2.66: tab-bar clearance for pushed pages
        // v0.2.165 (D): no EditButton (upstream on_demand.dart has
        // no bar button at all). Reorder / delete do not depend on
        // it: editMode is always on outside multi-select, so the
        // drag handles + delete affordance stay. While selecting
        // (B-51 header actions) editMode goes off, so a row tap
        // toggles selection instead of deleting.
        .environment(\.editMode, .constant(isSelecting ? .inactive : .active))
        .contentMargins(.top, 16)
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        .listStyle(.insetGrouped)
        .upstreamNavBar(title: "按需运行")
        .concordNavBarBackground()
        .onAppear {
            Task { await ssidDirect.refreshAll() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await ssidDirect.refreshAll() }
            }
        }
        // v0.2.234: SSID add/edit is a centred InputDialog
        // (upstream _handleAddOrUpdate) — title with NO space,
        // 32-char limit, inline red errors, 提交 always tappable.
        // The bottom form + its 动作 segmented picker are gone;
        // the action is changed from the row's long-press menu.
        .overlay {
            if showSSIDDialog {
                UpstreamInputDialog(
                    title: ssidDialogEditing == nil ? "添加SSID" : "编辑SSID",
                    maxLength: 32,
                    text: $ssidDialogText,
                    validate: { value in
                        let trimmed = value.trimmingCharacters(in: .whitespaces)
                        if trimmed.isEmpty { return "SSID不能为空" }
                        if trimmed != ssidDialogEditing, store.excludedSSIDs.contains(trimmed) {
                            return "SSID当前已存在"
                        }
                        return nil
                    },
                    onSubmit: { value in
                        let trimmed = value.trimmingCharacters(in: .whitespaces)
                        if let old = ssidDialogEditing {
                            if trimmed != old {
                                guard store.renameSSID(from: old, to: trimmed) else { return }
                            }
                        } else {
                            guard store.addSSID(trimmed) else { return }
                        }
                        showSSIDDialog = false
                    },
                    onCancel: { showSSIDDialog = false }
                )
            }
        }
        .alert("提示", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) {
                UpstreamHaptics.tap()
                deleteSelectedSSIDs()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("确定删除选中的 SSID 吗？")
        }
    }

    /// The 前置条件 authorize pill (upstream _buildAuthorizeButton:
    /// FilledButton, min 80×40, padding 12). Not authorized: red
    /// 点击授权 pill (errorContainer bg + onErrorContainer fg);
    /// authorized: default filled pill, 已授权. A denied /
    /// restricted status opens the system settings instead of
    /// re-requesting (same routing as the 当前 Wi-Fi group).
    private var locationAuthorizePill: some View {
        Button {
            UpstreamHaptics.tap()
            if ssidDirect.permissionStatus == .denied || ssidDirect.permissionStatus == .restricted {
                ssidDirect.openSystemSettings()
            } else {
                ssidDirect.requestLocationPermission()
            }
        } label: {
            Text(ssidDirect.locationAuthorized ? "已授权" : "点击授权")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(ssidDirect.locationAuthorized ? Color.white : Color.red)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(minWidth: 80, minHeight: 40)
                .background(
                    ssidDirect.locationAuthorized ? ConcordTheme.accent : Color.red.opacity(0.12),
                    in: Capsule()
                )
        }
        // A filled button: Tint is the press mechanism.
        .buttonStyle(UpstreamTintButtonStyle())
    }

    /// The SSID section header (B-51/B-57, upstream
    /// on_demand.dart:332-360 + l10n_zh.dart:2335 "排除SSIDs"):
    /// ⊕ add when nothing is selected, delete + select-all while
    /// selecting. No separate 取消 button — 全选 deselects
    /// everything (and leaves selection mode) once all are picked.
    private var ssidSectionHeader: some View {
        HStack {
            Text("排除SSIDs")
                .font(.headline)
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
            Spacer()
            if isSelecting {
                Button(role: .destructive) {
                    // v0.2.234: multi-select delete needs a confirm
                    // (was a direct delete with no confirm).
                    if !selectedSSIDs.isEmpty { showDeleteConfirm = true }
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(.red)
                }
                .buttonStyle(UpstreamTintButtonStyle())
                .disabled(selectedSSIDs.isEmpty)
                Button(selectedSSIDs.count == store.excludedSSIDs.count ? "取消全选" : "全选") {
                    toggleSelectAllSSIDs()
                }
                // P2-9 (v0.2.218): a text button is Tint, not Ink.
                .buttonStyle(UpstreamTintButtonStyle())
                .font(.subheadline)
            } else {
                // v0.2.234: ⊕ white circle (was an accent
                // plus.circle + Swell).
                UpstreamBarButton(systemName: "plus", label: "添加 SSID", whiteCircle: true) {
                    openSSIDEditor(ssid: nil)
                }
            }
        }
    }

    private func openSSIDEditor(ssid: String?) {
        ssidDialogEditing = ssid
        ssidDialogText = ssid ?? ""
        showSSIDDialog = true
    }

    private func toggleSSIDSelection(_ ssid: String) {
        if selectedSSIDs.contains(ssid) {
            selectedSSIDs.remove(ssid)
        } else {
            selectedSSIDs.insert(ssid)
        }
    }

    private func toggleSelectAllSSIDs() {
        if selectedSSIDs.count == store.excludedSSIDs.count {
            selectedSSIDs.removeAll()
            isSelecting = false
        } else {
            selectedSSIDs = Set(store.excludedSSIDs)
        }
    }

    private func deleteSelectedSSIDs() {
        guard !selectedSSIDs.isEmpty else { return }
        for ssid in selectedSSIDs {
            store.removeSSID(ssid)
        }
        selectedSSIDs.removeAll()
        isSelecting = false
    }

    /// The override banner's detail line: which mode the core will
    /// restore on leaving, and the SSID when it is known. The SSID
    /// is shown only when actually read — never guessed.
    private var overrideDetail: String {
        let restore = ssidDirect.restoreMode.flatMap { OutboundMode(rawValue: $0)?.label } ?? "规则模式"
        if let ssid = ssidDirect.currentSSID {
            return "当前 Wi-Fi「\(ssid)」下核心已切换为直连模式；离开后恢复为\(restore)。"
        }
        return "核心已切换为直连模式；离开当前 Wi-Fi 后恢复为\(restore)。"
    }

    @ViewBuilder
    private var currentWiFiContent: some View {
        if ssidDirect.locationAuthorized {
            if let ssid = ssidDirect.currentSSID {
                HStack {
                    Text("当前 Wi-Fi：\(ssid)")
                    Spacer()
                    if store.excludedSSIDs.contains(ssid) {
                        Text(store.isDirect(ssid: ssid) ? "已加入（直连）" : "已加入（不自动连接）")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Button("加入列表") {
                            _ = store.addSSID(ssid)
                        }
                        // v0.2.219 (P4 F): in-row text button — Tint.
                        .buttonStyle(UpstreamTintButtonStyle())
                    }
                }
                Text("加入后默认直连；可以在下面的列表里改动作。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("当前未读取到 Wi-Fi 名称（可能未连接 Wi-Fi）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else if let reason = ssidDirect.ssidUnavailableReason {
            Text(reason)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if ssidDirect.permissionStatus == .denied || ssidDirect.permissionStatus == .restricted {
                Button("打开系统设置") {
                    ssidDirect.openSystemSettings()
                }
                // v0.2.219 (P4 F): a List section row — Ink.
                .buttonStyle(UpstreamInkButtonStyle())
            } else {
                Button("允许读取 Wi-Fi 名称") {
                    ssidDirect.requestLocationPermission()
                }
                // v0.2.219 (P4 F): a List section row — Ink.
                // (Upstream _buildAuthorizeButton is a FilledButton
                // in an ElasticButton, but this row renders as a
                // plain-text List row, so Ink is the row primitive.)
                .buttonStyle(UpstreamInkButtonStyle())
            }
            Text("没有位置权限也可以手动在下面输入 SSID 加入列表；按需规则本身不需要位置权限。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Empty state illustration (upstream NullStatus, blue wifi)

/// Blue wifi illustration for the empty state (frame_10):
/// 160pt rounded square, accent 15% fill, blue wifi glyph,
/// four accent decorations (+, ring, ~, dot). Static — the video
/// shows no entry animation on this page.
private struct OnDemandEmptyIllustration: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(ConcordTheme.accent.opacity(0.15))
                .frame(width: 160, height: 160)
            Image(systemName: "wifi")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(ConcordTheme.accent)
            decoration(Text("+").font(.system(size: 20, weight: .bold)), offset: CGPoint(x: -96, y: -88))
            decoration(Circle().stroke(ConcordTheme.accent, lineWidth: 3).frame(width: 22, height: 22), offset: CGPoint(x: 96, y: -40))
            decoration(Text("~").font(.system(size: 22, weight: .bold)), offset: CGPoint(x: 88, y: -96))
            decoration(Circle().fill(ConcordTheme.accent).frame(width: 10, height: 10), offset: CGPoint(x: -92, y: 88))
        }
        .frame(width: 220, height: 220)
    }

    private func decoration<V: View>(_ content: V, offset: CGPoint) -> some View {
        content
            .foregroundStyle(ConcordTheme.accent)
            .offset(x: offset.x, y: offset.y)
    }
}

// MARK: - P2-4 animated checkbox (v0.2.218)

/// Upstream's Checkbox animates over 150 ms easeOut: the box fill
/// fades in and the check path draws progressively. The old code
/// swapped the SF symbol instantly (checkmark.circle.fill <-> circle),
/// so the toggle had no motion at all.
///
/// One shared view for the four sites (OnDemand SSIDs, MITM
/// hostnames, NodeSources profiles, UserAgents selection); `kind`
/// keeps each site's glyph — circle, square, or the plain checkmark
/// (UserAgents' upstream SelectionCheck). `size` matches the SF
/// symbol the view replaces: body 17 in the list rows, footnote 13
/// in NodeSources' footnote-sized list, 24 for UserAgents.
struct UpstreamAnimatedCheckmark: View {
    enum Kind {
        case circle
        case square
        case plain
    }

    var isSelected: Bool
    var kind: Kind = .circle
    var size: CGFloat = 17
    var color: Color = ConcordTheme.accent

    var body: some View {
        ZStack {
            if kind != .plain {
                // Unselected outline, fades out as the fill fades in.
                CheckBoxShape(kind: kind, size: size)
                    .stroke(Color.secondary, lineWidth: max(1.2, size * 0.09))
                    .opacity(isSelected ? 0 : 1)
                // Selected fill, fades in over the 150 ms.
                CheckBoxShape(kind: kind, size: size)
                    .fill(color)
                    .opacity(isSelected ? 1 : 0)
            }
            // The check draws progressively (trim): white on the
            // fill, accent when there is no box (plain).
            CheckmarkPath()
                .trim(from: 0, to: isSelected ? 1 : 0)
                .stroke(
                    kind == .plain ? color : Color.white,
                    style: StrokeStyle(lineWidth: max(1.5, size * 0.12), lineCap: .round, lineJoin: .round)
                )
                .frame(width: size * (kind == .plain ? 0.85 : 0.62), height: size * (kind == .plain ? 0.85 : 0.62))
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.15), value: isSelected)
    }
}

/// The checkbox outline/fill shape for `UpstreamAnimatedCheckmark`.
private struct CheckBoxShape: Shape {
    var kind: UpstreamAnimatedCheckmark.Kind
    var size: CGFloat

    func path(in rect: CGRect) -> Path {
        switch kind {
        case .circle:
            return Circle().path(in: rect)
        case .square:
            return RoundedRectangle(cornerRadius: size * 0.14, style: .continuous).path(in: rect)
        case .plain:
            return Path()
        }
    }
}

/// The check polyline, in unit coordinates, for
/// `UpstreamAnimatedCheckmark` (trimmed 0 -> 1 as it draws).
private struct CheckmarkPath: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.14, y: rect.minY + rect.height * 0.54))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.40, y: rect.minY + rect.height * 0.76))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.86, y: rect.minY + rect.height * 0.26))
        return path
    }
}
