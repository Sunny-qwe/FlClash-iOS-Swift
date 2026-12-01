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
// The fork shows the actions as swipe-left = direct / swipe-right =
// disconnect cards; the same three actions are offered here as
// native SwiftUI swipe actions (right swipe = direct, left swipe =
// disconnect / delete) plus the per-row menu — same defaults (a
// newly added SSID defaults to direct, renaming keeps the action).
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
// its List structure (swipe actions, reorder, multi-select
// delete); only fonts/nav-bar/wording change.

struct OnDemandView: View {
    @ObservedObject private var store = OnDemandStore.shared
    @ObservedObject private var ssidDirect = SsidDirectStore.shared
    @Environment(\.scenePhase) private var scenePhase
    /// Multi-select delete (upstream on_demand.dart:332-360 — the
    /// SSID ListHeader carries the actions: ⊕ add when nothing is
    /// selected, delete + select-all while selecting).
    @State private var isSelecting = false
    @State private var selectedSSIDs: Set<String> = []
    /// Add / edit sheet (upstream _handleAddOrUpdate dialog): the
    /// SSID plus its action — a new SSID defaults to direct.
    @State private var showSSIDEditor = false
    @State private var editingSSID: String?
    @State private var editingSSIDText = ""
    @State private var editingSSIDDirect = true

    var body: some View {
        List {
            Section {
                Text("按需运行：打开后，iPhone 会在网络变化时自动按规则连接或断开 VPN。列表里的 Wi-Fi 各有动作：直连的 Wi-Fi 上 VPN 保持连接、核心切换为直连模式；不自动连接的 Wi-Fi 上 VPN 不会自动连接；不在列表里的网络都会自动连接。手动从仪表盘启动 VPN 不受这些规则限制。\n\n默认关闭：启动 VPN 时不会自动开启按需连接；打开下面的开关后，断网或切换网络（Wi-Fi ↔ 蜂窝）后系统会自动重连，不用手动再开。")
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
            Section(header: ssidSectionHeader) {
                if store.excludedSSIDs.isEmpty {
                    // B-56: upstream NullStatus + wifi illustration
                    // (on_demand.dart ssidsEmpty), not a footnote.
                    ContentUnavailableView(
                        "暂无 SSID",
                        systemImage: "wifi",
                        description: Text("开启后所有网络都会自动连接。点右上角 ⊕ 或「当前 Wi-Fi」添加。")
                    )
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
                    // B-54: no visible ⋯ menu, no swipe actions —
                    // tap opens the edit sheet; long-press selects.
                    .contextMenu {
                        if !isSelecting {
                            Button("选择") {
                                isSelecting = true
                                selectedSSIDs = [ssid]
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    // Collect first: removing one shifts the later indices.
                    let removed = offsets.map { store.excludedSSIDs[$0] }
                    for ssid in removed {
                        store.removeSSID(ssid)
                    }
                }
                .onMove { from, to in
                    store.excludedSSIDs.move(fromOffsets: from, toOffset: to)
                }
                Text("新加入的 Wi-Fi 默认动作为直连；点按列表里的 SSID 可以改名和改动作，拖动可以排序，长按一行可以多选删除。删除后恢复默认（自动连接）。直连的 Wi-Fi 上隧道保持运行、核心切换为直连；不自动连接的 Wi-Fi 只影响自动连接，正在运行的隧道不会因此断开。")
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
        // Upstream _handleAddOrUpdate (on_demand.dart): the edit
        // sheet holds the SSID and its action — renaming keeps the
        // action, and the action itself is editable here (the old
        // ⋯ menu / swipe actions that used to change it are gone,
        // B-54, so this sheet is the only place left).
        .sheet(isPresented: $showSSIDEditor) {
            NavigationStack {
                Form {
                    Section {
                        TextField("Wi-Fi 名称（SSID）", text: $editingSSIDText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Section("动作") {
                        Picker("动作", selection: $editingSSIDDirect) {
                            Text("直连").tag(true)
                            Text("不自动连接").tag(false)
                        }
                        .pickerStyle(.segmented)
                        Text("直连：该 Wi-Fi 上 VPN 保持连接、核心切换为直连模式；不自动连接：该 Wi-Fi 上 VPN 不会自动连接。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let error = ssidEditorError {
                        Section {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                }
                .navigationTitle(editingSSID == nil ? "添加 SSID" : "编辑 SSID")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showSSIDEditor = false }
                            // v0.2.219 (P4 F): toolbar text button — Tint.
                            .buttonStyle(UpstreamTintButtonStyle())
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") { saveSSIDEditor() }
                            // v0.2.219 (P4 F): toolbar text button — Tint.
                            .buttonStyle(UpstreamTintButtonStyle())
                            .disabled(ssidEditorError != nil)
                    }
                }
            }
            .formSheetChrome()
        }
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
                    deleteSelectedSSIDs()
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
                Button {
                    openSSIDEditor(ssid: nil)
                } label: {
                    Image(systemName: "plus.circle")
                        .foregroundStyle(ConcordTheme.accent)
                }
                // v0.2.216 P1-14: a ± circle button swells.
                .buttonStyle(UpstreamSwellButtonStyle())
                .accessibilityLabel("添加 SSID")
            }
        }
    }

    private func openSSIDEditor(ssid: String?) {
        editingSSID = ssid
        editingSSIDText = ssid ?? ""
        editingSSIDDirect = ssid.map { store.isDirect(ssid: $0) } ?? true
        showSSIDEditor = true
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

    /// The editor's validation error (FlClash on_demand.dart
    /// _handleAddOrUpdate): empty and duplicate names are rejected.
    private var ssidEditorError: String? {
        let value = editingSSIDText.trimmingCharacters(in: .whitespaces)
        if value.isEmpty { return "SSID 不能为空" }
        if value != editingSSID, store.excludedSSIDs.contains(value) { return "这个 SSID 已存在" }
        return nil
    }

    /// Saves the add / edit sheet (FlClash on_demand.dart
    /// _handleAddOrUpdate): a rename keeps the action unless the
    /// sheet changed it; a new SSID takes the sheet's action.
    private func saveSSIDEditor() {
        guard ssidEditorError == nil else { return }
        let value = editingSSIDText.trimmingCharacters(in: .whitespaces)
        if let old = editingSSID {
            if value != old {
                guard store.renameSSID(from: old, to: value) else { return }
            }
            store.setAction(ssid: value, direct: editingSSIDDirect)
        } else {
            guard store.addSSID(value) else { return }
            store.setAction(ssid: value, direct: editingSSIDDirect)
        }
        showSSIDEditor = false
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
