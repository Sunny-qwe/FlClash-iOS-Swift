import SwiftUI

// MARK: - Network settings (FlClash: Tools -> 进阶配置 -> 网络)
// TUN + interface + route settings. The TUN fields are the
// extension's parameters (tunnel.json); the route fields are
// applied by the extension when it sets up the tunnel interface
// (excluded routes bypass the tunnel, DNS hijacking decides
// whether the tunnel sets DNS servers).
//
// v0.2.159: upstream-style cards (ScrollView + UpstreamCardSection,
// 56pt rows, grey icons, 17pt body labels) — the v0.2.34/50 13pt
// container font is gone. Content is unchanged: every control is
// kept (see the per-page table in the v0.2.159 report) because
// each drives real iOS/core behaviour with no other UI.
//
// v0.2.219: aligned to upstream network.dart (rs.2) Android page:
// top VPN card + VPN section + 虚拟网卡 section, in upstream
// order; 系统代理 + 排除域名 + 允许应用绕过VPN + TUN 基础 DNS
// 服务器栏 removed — iOS 没有底层实现，扩展不读 tunnel.json
// 的 system-proxy / bypass-domain / dns（见 PacketTunnelProvider
// readTunnelSettings: dns 硬编码 198.18.0.2，包隧道宿主没有
// 代理绕过列表）；用户决定：直接删掉，不留置灰摆设。interface
// rows + TUN-覆盖 link moved to the 选项 card.

struct NetworkSettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var proxyStore: ProxyStore
    @EnvironmentObject private var profileStore: ProfileStore
    @ObservedObject private var overrideStore = OverrideStore.shared
    /// MTU input dialog state (B-50: upstream network.dart:296-340
    /// — MTU is a tap-to-edit number row with a value subtitle
    /// and a reset value, not a Stepper).
    @State private var showMtuDialog = false
    @State private var mtuText = ""
    @State private var mtuError: String?

    /// The global TUN override's route-address list (FlClash
    /// network.dart:254-271 RouteAddressItem; tun.route-address).
    /// It is the same key the TUN 覆盖 page edits — this page
    /// surfaces it directly, as FlClash's Network page does.
    private var routeAddresses: [String] {
        guard case .array(let items) = overrideStore.state(scope: nil, section: .tun)["route-address"] else { return [] }
        return items.compactMap { if case .string(let s) = $0 { return s } else { return nil } }
    }

    private func setRouteAddresses(_ addresses: [String]) {
        overrideStore.setValue(scope: nil, section: .tun, key: "route-address", value: .array(addresses.map(JSONValue.string)))
        // v0.2.219: live-apply — setValue only saves overrides.json.
        Task { await overrideStore.applyOverrides() }
    }

    /// The congestion-controller override (global TUN override key,
    /// upstream network.dart:330-388 — the TUN card's options row).
    /// Absent = the spec default "cubic".
    private var congestionValue: String {
        guard case .string(let value) = overrideStore.state(scope: nil, section: .tun)["congestion-controller"] else { return "cubic" }
        return value
    }

    /// The congestion options the core reports (nil = never queried
    /// — fall back to the upstream list); the current value is
    /// always offered so an already-enabled key stays editable.
    /// Upstream congestionControllers (rs.2 clash_config.dart:48)
    /// = [cubic, reno, bbr].
    private var congestionOptions: [String] {
        var options = overrideStore.congestionControllers ?? ["cubic", "reno", "bbr"]
        if !options.contains(congestionValue) {
            options.append(congestionValue)
        }
        return options
    }

    /// The TUN stack options the extension passes to tun.start
    /// (v0.2.249 S-P21): gvisor is the stored default, system is
    /// the other stack the core accepts. The current value is
    /// always offered so a stored value outside this list stays
    /// editable (same pattern as congestionOptions above).
    private var tunStackOptions: [String] {
        var options = ["gvisor", "system"]
        if !options.contains(settingsStore.tunStack) {
            options.append(settingsStore.tunStack)
        }
        return options
    }

    /// Saves the MTU dialog (1280–65535, upstream
    /// network.dart:350-356 minTunMtu/maxTunMtu). A bad value
    /// re-opens the dialog with the error as its message (the
    /// established reopen pattern — setting isPresented
    /// synchronously inside the dismissing action is swallowed).
    private func saveMtu() {
        let raw = mtuText.trimmingCharacters(in: .whitespaces)
        guard let value = Int(raw), (1280...65535).contains(value) else {
            mtuError = "network.mtu.error".l10n
            DispatchQueue.main.async { showMtuDialog = true }
            return
        }
        mtuError = nil
        settingsStore.tunMtu = value
        settingsStore.save()
    }

    var body: some View {
        ScrollView {
            // v0.2.233: section gap 24→35 (Android 1:1).
            VStack(alignment: .leading, spacing: 35) {
                // v0.2.219: upstream's top VPN card (network.dart
                // VpnSections — a title-less section holding the
                // single VPNItem toggle). iOS has no persisted
                // VPN-service master flag (VpnProps.enable drives
                // Android's VpnService); the live equivalent is the
                // tunnel itself, so this binds proxyStore.isRunning
                // and flips it via proxyStore.toggle() — the same
                // control as the dashboard play button. Start is
                // gated on having a profile (same gate as the
                // dashboard); stopping always works.
                UpstreamCardSection(header: nil) {
                    // v0.2.234 (c): toggle rows are direct card
                    // children and the 16pt inset lives inside the
                    // Button label (rowPadding: 16), so the ink
                    // covers the whole row including the padding —
                    // and the whole row toggles, as upstream.
                    Toggle("VPN", isOn: Binding(
                        get: { proxyStore.isRunning },
                        set: { want in
                            Task {
                                if want != proxyStore.isRunning {
                                    await proxyStore.toggle()
                                }
                            }
                        }
                    ))
                    .toggleStyle(UpstreamToggleStyle(rowPadding: 16))
                    .disabled(!proxyStore.isRunning && profileStore.activeProfile == nil)
                    .opacity(proxyStore.isRunning || profileStore.activeProfile != nil ? 1 : 0.4)
                }
                // v0.2.233: upstream VpnSections (network.dart:474-524)
                // moved ABOVE 虚拟网卡 (upstream order). iOS rows
                // only: IPv6, DNS劫持. 上游另三项——允许应用绕过VPN、
                // 系统代理、排除域名——iOS 没有底层实现（扩展不读
                // tunnel.json 的 system-proxy / bypass-domain，包隧道
                // 宿主没有代理绕过列表），v0.2.219 用户决定：直接删掉，
                // 不留置灰摆设。IPv6 here is the same flag as the
                // core ipv6 (general.json) — live-patched; the
                // tunnel side applies at the next VPN start.
                UpstreamCardSection(header: "VPN") {
                    Toggle("IPv6", isOn: $settingsStore.ipv6)
                        .toggleStyle(UpstreamToggleStyle(rowPadding: 16))
                        .onChange(of: settingsStore.ipv6) { _, _ in
                            settingsStore.save()
                            Task { await settingsStore.applyGeneralToCore() }
                        }
                    UpstreamDivider(leading: 16)
                    Toggle("network.dnsHijack".l10n, isOn: $settingsStore.dnsHijack)
                        .toggleStyle(UpstreamToggleStyle(rowPadding: 16))
                        .onChange(of: settingsStore.dnsHijack) { _, _ in settingsStore.save() }
                }
                // B-43 (v0.2.192): the 虚拟网卡 card is upstream's
                // tunItems (network.dart:330-388) — MTU (tap-to-edit
                // number row, B-50) / TCP 拥塞控制 (options) /
                // 绕过私有路由地址 toggle / 路由地址 (list edit
                // page, B-48) / 排除路由地址 (list edit page, B-48).
                // v0.2.249 (S-P21): the TUN master switch + stack
                // picker join the card (top two rows). Upstream
                // shows the TUN toggle desktop-only (network.dart
                // networkOptionsItems: `if (isDesktop) TUNItem()`),
                // but on iOS these values are LIVE — SettingsStore
                // writes them to tunnel.json on every save and the
                // extension reads them at startup (enabled=false
                // throws .tunDisabled and the tunnel never starts;
                // stack feeds tun.start) — so they get rows here
                // instead of staying frozen at true / gvisor. The
                // v0.2.246 comment that claimed "no runtime read"
                // was wrong (see the audit S-P21 correction).
                UpstreamCardSection(header: "network.tunCard".l10n) {
                    // v0.2.249 (S-P21): TUN enable — the iOS data
                    // plane. Off = VPN cannot start (the extension
                    // throws .tunDisabled; see the footnote below).
                    Toggle("TUN", isOn: $settingsStore.tunEnabled)
                        .toggleStyle(UpstreamToggleStyle(rowPadding: 16))
                        .onChange(of: settingsStore.tunEnabled) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    // v0.2.249 (S-P21): TUN stack — the packet-channel
                    // stack the extension passes to tun.start.
                    // gvisor is the stored default; system is the
                    // other stack the core accepts. The current value
                    // is always offered so a stored value outside
                    // this list stays editable.
                    Button {} label: {
                        HStack {
                            Text("network.tunStack".l10n)
                                .font(.body)
                                .foregroundStyle(Color(.label))
                            Spacer()
                            Picker("network.tunStack".l10n, selection: Binding(
                                get: { settingsStore.tunStack },
                                set: {
                                    settingsStore.tunStack = $0
                                    settingsStore.save()
                                }
                            )) {
                                ForEach(tunStackOptions, id: \.self) { option in
                                    Text(option).tag(option)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(Color(.label))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
                    UpstreamDivider(leading: 16)
                    // v0.2.233: the MTU value is a subtitle under
                    // the title, no chevron (upstream network.dart
                    // tap-to-edit number row, value subtitle +
                    // reset value in the dialog).
                    Button {
                        mtuText = "\(settingsStore.tunMtu)"
                        mtuError = nil
                        showMtuDialog = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("MTU")
                                    .font(.body)
                                    .foregroundStyle(Color(.label))
                                Text("\(settingsStore.tunMtu)")
                                    .font(.footnote)
                                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                    UpstreamDivider(leading: 16)
                    // v0.2.234 (b): the whole row is a Button with
                    // Ink (the OverrideView options-row pattern) —
                    // the Picker inside still opens its menu, and
                    // the Button's action is intentionally empty.
                    Button {} label: {
                        HStack {
                            Text("network.congestion".l10n)
                                .font(.body)
                                .foregroundStyle(Color(.label))
                            Spacer()
                            Picker("network.congestion".l10n, selection: Binding(
                                get: { congestionValue },
                                set: {
                                    overrideStore.setValue(scope: nil, section: .tun, key: "congestion-controller", value: .string($0))
                                    // v0.2.219: live-apply — setValue only
                                    // saves overrides.json; the running
                                    // core needs a config re-apply.
                                    Task { await overrideStore.applyOverrides() }
                                }
                            )) {
                                ForEach(congestionOptions, id: \.self) { option in
                                    Text(option).tag(option)
                                }
                            }
                            .pickerStyle(.menu)
                            // v0.2.246: default text color (upstream
                            // shows the value in default dark text;
                            // the menu picker's accent-blue value was
                            // the same diff as General's 延迟测试超时).
                            .tint(Color(.label))
                            // Silent gate (tun.dart:30-35): when the core
                            // reports no congestion controller, the
                            // option is unavailable rather than offering
                            // a choice that cannot take effect.
                            .disabled(overrideStore.congestionControllers?.isEmpty == true)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
                    UpstreamDivider(leading: 16)
                    Toggle("network.bypassPrivateRoute".l10n, isOn: $settingsStore.bypassPrivateRoute)
                        .toggleStyle(UpstreamToggleStyle(rowPadding: 16))
                        .onChange(of: settingsStore.bypassPrivateRoute) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    NavigationLink {
                        NetworkRouteListPage(
                            title: "network.routeAddress".l10n,
                            items: Binding(
                                get: { routeAddresses },
                                set: { setRouteAddresses($0) }
                            ),
                            placeholder: "network.routeAddress.placeholder".l10n
                        )
                    } label: {
                        // v0.2.233: no leading icon; the value
                        // ("无" / "N 项") is a footnote subtitle
                        // under the title (upstream route rows).
                        NetworkRouteNavRow(title: "network.routeAddress".l10n, subtitle: routeAddresses.isEmpty ? "common.none".l10n : String(format: "common.count.rows".l10n, "\(routeAddresses.count)"))
                    }
                    .buttonStyle(RowOpenMorphButtonStyle())
                    UpstreamDivider(leading: 16)
                    NavigationLink {
                        NetworkRouteListPage(
                            title: "network.routeExcludeAddress".l10n,
                            items: Binding(
                                get: { settingsStore.routeExcludeAddress },
                                set: {
                                    settingsStore.routeExcludeAddress = $0
                                    settingsStore.save()
                                }
                            ),
                            placeholder: "network.routeExclude.placeholder".l10n
                        )
                    } label: {
                        NetworkRouteNavRow(title: "network.routeExcludeAddress".l10n, subtitle: settingsStore.routeExcludeAddress.isEmpty ? "common.none".l10n : String(format: "common.count.rows".l10n, "\(settingsStore.routeExcludeAddress.count)"))
                    }
                    .buttonStyle(RowOpenMorphButtonStyle())
                    UpstreamDivider(leading: 16)
                    // v0.2.249 (S-P21): TUN is the only data plane on
                    // iOS — turning it off makes the next VPN start
                    // fail with "TUN 已在设置中关闭" (extension
                    // .tunDisabled). Stack changes also apply at the
                    // next VPN start.
                    Text("network.tunNote".l10n)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
                // v0.2.233: the 选项 card is REMOVED (strict 1:1 —
                // upstream gates its rows desktop-only, absent on
                // Android). The interface rows were functional on
                // iOS, but the user confirmed removal. The TUN 覆盖
                // link was this card's row; the page it opened
                // (TunOverrideView) is deleted in v0.2.249 (S-N4)
                // — upstream exposes the TUN override section only
                // on desktop, and its extra keys have no effect on
                // iOS; the mobile tunItems are all on this page.
                UpstreamCardSection(header: "network.systemTunnel".l10n) {
                    Toggle("network.includeAll".l10n, isOn: $settingsStore.includeAllNetworks)
                        .toggleStyle(UpstreamToggleStyle(rowPadding: 16))
                        .onChange(of: settingsStore.includeAllNetworks) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    Toggle("network.excludeLocal".l10n, isOn: $settingsStore.excludeLocalNetworks)
                        .toggleStyle(UpstreamToggleStyle(rowPadding: 16))
                        .onChange(of: settingsStore.excludeLocalNetworks) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    Toggle("network.excludeApn".l10n, isOn: $settingsStore.excludeAPNs)
                        .toggleStyle(UpstreamToggleStyle(rowPadding: 16))
                        .onChange(of: settingsStore.excludeAPNs) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    Toggle("network.excludeCellular".l10n, isOn: $settingsStore.excludeCellularServices)
                        .toggleStyle(UpstreamToggleStyle(rowPadding: 16))
                        .onChange(of: settingsStore.excludeCellularServices) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    Toggle("network.enforceRoutes".l10n, isOn: $settingsStore.enforceRoutes)
                        .toggleStyle(UpstreamToggleStyle(rowPadding: 16))
                        .onChange(of: settingsStore.enforceRoutes) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    Toggle("network.excludeDevice".l10n, isOn: $settingsStore.excludeDeviceCommunication)
                        .toggleStyle(UpstreamToggleStyle(rowPadding: 16))
                        .onChange(of: settingsStore.excludeDeviceCommunication) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    Text("network.nextStartNote".l10n)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
                // v0.2.233: the 路由 card is REMOVED (strict 1:1 —
                // absent on Android). 本地网络保护 only toggled 3
                // CIDRs in routeExcludeAddress, which the 排除路由
                // 地址 row still edits directly.
            }
            .padding(.horizontal, 16)
            .padding(.top, 40)
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "network.title".l10n)
        // B-49 (P2): no save button — every discrete control saves
        // in its own onChange (above), text fields save on submit,
        // and leaving the page saves once more as a backstop
        // (settingsStore.save is idempotent).
        .onDisappear {
            settingsStore.save()
        }
        // B-50: MTU is a tap-to-edit number row (upstream
        // network.dart:296-340) with a value subtitle and a reset
        // value (1500).
        .alert("MTU", isPresented: $showMtuDialog) {
            TextField("MTU（1280–65535）", text: $mtuText)
                .keyboardType(.numberPad)
            Button("common.cancel".l10n, role: .cancel) { UpstreamHaptics.tap() }
            Button("network.mtu.reset".l10n) {
                UpstreamHaptics.tap()
                settingsStore.tunMtu = 9000
                settingsStore.save()
            }
            Button("common.save".l10n) { UpstreamHaptics.tap(); saveMtu() }
        } message: {
            Text(mtuError ?? "network.mtu.message".l10n)
        }
        .task {
            // The congestion gate needs the capability before the
            // user opens the picker (same refresh the deleted
            // TunOverrideView used to do).
            if overrideStore.congestionControllers == nil {
                await overrideStore.refreshCongestionCapability()
            }
        }
    }

    static func isValidCIDR(_ value: String) -> Bool {
        if value.contains(":") {
            let parts = value.split(separator: "/")
            guard parts.count == 2, let prefix = Int(parts[1]), (0...128).contains(prefix) else { return false }
            return !parts[0].isEmpty
        }
        return SettingsStore.isValidIPv4CIDR(value)
    }
}

/// One route list as its own edit page (FlClash network.dart:360-388
/// ConfigListEditItem → list edit page, B-48): rows tap to edit in
/// a dialog, swipe to delete, ⊕ in the top bar to add. Writes are
/// live — the binding's setter persists (override setValue for
/// route-address, settings save for route-exclude-address).
private struct NetworkRouteListPage: View {
    let title: String
    @Binding var items: [String]
    let placeholder: String
    @State private var showAddDialog = false
    @State private var addText = ""
    @State private var addError: String?
    @State private var editingIndex: Int?
    @State private var editText = ""
    @State private var editError: String?
    @State private var showQuickEdit = false

    var body: some View {
        Group {
            if items.isEmpty {
                // v0.2.246: upstream empty state
                // (list_edit_view.dart NullStatus: label noData
                // "暂无数据", illustration data, no description) —
                // same shape as HostsView's empty state
                // (illustration + 暂无数据).
                VStack(spacing: 12) {
                    RouteEmptyIllustration()
                    Text("common.noData".l10n)
                        .font(.headline)
                        .foregroundStyle(Color(.label))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ConcordTheme.pageBackground)
            } else {
                List {
                    ForEach(items.indices, id: \.self) { index in
                        Button {
                            editingIndex = index
                            editText = items[index]
                            editError = nil
                        } label: {
                            Text(items[index])
                                .font(.system(.body, design: .monospaced))
                                .foregroundStyle(Color(.label))
                                // v0.2.234 (a): the label spans the row so
                                // the ink covers it, like the MTU button.
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
                    }
                    .onDelete { offsets in
                        items.remove(atOffsets: offsets)
                    }
                }
                .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
                .contentMargins(.top, 16)
                .scrollContentBackground(.hidden)
                .background(ConcordTheme.pageBackground)
                .listStyle(.insetGrouped)
            }
        }
        .upstreamNavBar(title: title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // v0.2.246: bare icon (upstream ListEditorAddAction:
                // a bare addCircle icon opening a menu with 添加 +
                // 快速编辑). The v0.2.198 tonal pill (user request
                // IMG_1509) painted a white circle; removed per the
                // upstream-parity directive — no tonal:, no
                // whiteCircle: (both default false).
                UpstreamBarButtonMenu(systemName: "plus", label: "common.add".l10n) {
                    Button {
                        UpstreamHaptics.tap()
                        addText = ""
                        addError = nil
                        showAddDialog = true
                    } label: {
                        Label("common.add".l10n, systemImage: "plus")
                    }
                    Button {
                        UpstreamHaptics.tap()
                        showQuickEdit = true
                    } label: {
                        Label("common.quickEdit".l10n, systemImage: "square.and.pencil")
                    }
                }
            }
        }
        .sheet(isPresented: $showQuickEdit) {
            RouteQuickEditSheet(items: $items)
                .formSheetChrome()
        }
        .alert("common.add".l10n, isPresented: $showAddDialog) {
            TextField(placeholder, text: $addText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("common.cancel".l10n, role: .cancel) { UpstreamHaptics.tap() }
            Button("common.add".l10n) { UpstreamHaptics.tap(); addItem() }
        } message: {
            Text(addError ?? "network.routeList.cidrHint".l10n)
        }
        .alert("common.edit".l10n, isPresented: Binding(
            get: { editingIndex != nil },
            set: { if !$0 { editingIndex = nil } }
        )) {
            TextField(placeholder, text: $editText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("common.cancel".l10n, role: .cancel) { UpstreamHaptics.tap(); editingIndex = nil }
            Button("common.save".l10n) { UpstreamHaptics.tap(); saveEditedItem() }
        } message: {
            Text(editError ?? "network.routeList.cidrHint".l10n)
        }
    }

    private func addItem() {
        let value = addText.trimmingCharacters(in: .whitespaces)
        guard NetworkSettingsView.isValidCIDR(value) else {
            addError = "network.routeList.invalid".l10n
            DispatchQueue.main.async { showAddDialog = true }
            return
        }
        guard !items.contains(value) else {
            addError = "network.routeList.exists".l10n
            DispatchQueue.main.async { showAddDialog = true }
            return
        }
        addError = nil
        items.append(value)
        addText = ""
    }

    private func saveEditedItem() {
        guard let index = editingIndex, items.indices.contains(index) else { return }
        let value = editText.trimmingCharacters(in: .whitespaces)
        guard value != items[index] else {
            editingIndex = nil
            return
        }
        guard NetworkSettingsView.isValidCIDR(value) else {
            editError = "network.routeList.invalid".l10n
            DispatchQueue.main.async { editingIndex = index }
            return
        }
        guard !items.contains(value) else {
            editError = "network.routeList.exists".l10n
            DispatchQueue.main.async { editingIndex = index }
            return
        }
        editError = nil
        items[index] = value
        editingIndex = nil
    }
}

// MARK: - Route quick edit (v0.2.246, upstream list_edit_view.dart
// showQuickEdit: one entry per line in a text editor)

/// Batch-edits the route list as text, one CIDR per line
/// (same shape as HostsQuickEditSheet; each line validated
/// with isValidCIDR, duplicate lines dropped silently).
private struct RouteQuickEditSheet: View {
    @Binding var items: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var phase: QuickEditPhase = .loading
    @State private var parseError: String?

    private enum QuickEditPhase { case loading, content }

    var body: some View {
        NavigationStack {
            ZStack {
                if phase == .loading {
                    ZStack {
                        ConcordTheme.pageBackground
                        ThreeShapeLoadingIndicator()
                    }
                } else {
                    VStack(alignment: .leading, spacing: 24) {
                        if let parseError {
                            UpstreamErrorBanner(message: parseError)
                        }
                        TextEditor(text: $text)
                            .font(.system(.body, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .scrollContentBackground(.hidden)
                            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 16)
                }
            }
            .background(ConcordTheme.pageBackground)
            .navigationTitle("common.quickEdit".l10n)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    UpstreamWhiteCircleBarButton(systemName: "xmark", label: "取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamWhiteCircleBarButton(systemName: "checkmark", label: "common.save".l10n) {
                        commit()
                    }
                }
            }
            .task {
                text = items.joined(separator: "\n")
                try? await Task.sleep(for: .milliseconds(600))
                if !Task.isCancelled { phase = .content }
            }
        }
    }

    private func commit() {
        guard phase == .content else { return }
        var out: [String] = []
        let lines = text.components(separatedBy: "\n")
        for (offset, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let number = offset + 1
            guard NetworkSettingsView.isValidCIDR(line) else {
                parseError = String(format: "network.routeList.lineInvalid".l10n, "\(number)")
                return
            }
            if out.contains(line) { continue }
            out.append(line)
        }
        items = out
        dismiss()
    }
}

// MARK: - Empty state illustration (upstream NullStatus, data)

/// Route illustration for the empty state: 160pt rounded
/// square, accent 15% fill, network glyph, four accent
/// decorations. Same shape as HostsEmptyIllustration.
private struct RouteEmptyIllustration: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(ConcordTheme.accent.opacity(0.15))
                .frame(width: 160, height: 160)
            Image(systemName: "network")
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

/// One nav row without a leading icon (v0.2.233): upstream's
/// route-address rows carry no glyph; the value ("无" / "N 项")
/// is a footnote subtitle under the title, not trailing text.
/// Same geometry as UpstreamNavRowContent (16pt insets, 56pt
/// min height) minus the icon.
private struct NetworkRouteNavRow: View {
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Color(.label))
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
            Spacer()
            UpstreamChevron()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}
