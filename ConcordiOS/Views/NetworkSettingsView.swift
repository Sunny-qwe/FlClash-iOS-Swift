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

    /// Saves the MTU dialog (1280–65535, upstream
    /// network.dart:350-356 minTunMtu/maxTunMtu). A bad value
    /// re-opens the dialog with the error as its message (the
    /// established reopen pattern — setting isPresented
    /// synchronously inside the dismissing action is swallowed).
    private func saveMtu() {
        let raw = mtuText.trimmingCharacters(in: .whitespaces)
        guard let value = Int(raw), (1280...65535).contains(value) else {
            mtuError = "MTU 应为 1280–65535 的数字"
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
                    UpstreamSettingRow(title: "VPN") {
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
                        .labelsHidden()
                        .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                        .disabled(!proxyStore.isRunning && profileStore.activeProfile == nil)
                        .opacity(proxyStore.isRunning || profileStore.activeProfile != nil ? 1 : 0.4)
                    }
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
                    UpstreamSettingRow(title: "IPv6") {
                        Toggle("IPv6", isOn: $settingsStore.ipv6)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.ipv6) { _, _ in
                        settingsStore.save()
                        Task { await settingsStore.applyGeneralToCore() }
                    }
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "DNS 劫持") {
                        Toggle("DNS 劫持", isOn: $settingsStore.dnsHijack)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.dnsHijack) { _, _ in settingsStore.save() }
                }
                // B-43 (v0.2.192): the 虚拟网卡 card is upstream's
                // tunItems (network.dart:330-388) — MTU (tap-to-edit
                // number row, B-50) / TCP 拥塞控制 (options) /
                // 绕过私有路由地址 toggle / 路由地址 (list edit
                // page, B-48) / 排除路由地址 (list edit page, B-48).
                // The iOS-only extension rows (enable / stack / DNS
                // server) moved to the "TUN 基础" card below — they
                // have no other UI, so removing them from the page
                // would strand the switches.
                UpstreamCardSection(header: "虚拟网卡") {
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
                    UpstreamSettingRow(title: "TCP 拥塞控制") {
                        Picker("TCP 拥塞控制", selection: Binding(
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
                        // Silent gate (tun.dart:30-35): when the core
                        // reports no congestion controller, the
                        // option is unavailable rather than offering
                        // a choice that cannot take effect.
                        .disabled(overrideStore.congestionControllers?.isEmpty == true)
                    }
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "绕过私有路由地址") {
                        Toggle("绕过私有路由地址", isOn: $settingsStore.bypassPrivateRoute)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.bypassPrivateRoute) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    NavigationLink {
                        NetworkRouteListPage(
                            title: "路由地址",
                            items: Binding(
                                get: { routeAddresses },
                                set: { setRouteAddresses($0) }
                            ),
                            placeholder: "路由地址，如 0.0.0.0/0"
                        )
                    } label: {
                        // v0.2.233: no leading icon; the value
                        // ("无" / "N 项") is a footnote subtitle
                        // under the title (upstream route rows).
                        NetworkRouteNavRow(title: "路由地址", subtitle: routeAddresses.isEmpty ? "无" : "\(routeAddresses.count) 项")
                    }
                    .buttonStyle(RowOpenMorphButtonStyle())
                    UpstreamDivider(leading: 16)
                    NavigationLink {
                        NetworkRouteListPage(
                            title: "排除路由地址",
                            items: Binding(
                                get: { settingsStore.routeExcludeAddress },
                                set: {
                                    settingsStore.routeExcludeAddress = $0
                                    settingsStore.save()
                                }
                            ),
                            placeholder: "排除地址，如 192.168.1.0/24"
                        )
                    } label: {
                        NetworkRouteNavRow(title: "排除路由地址", subtitle: settingsStore.routeExcludeAddress.isEmpty ? "无" : "\(settingsStore.routeExcludeAddress.count) 项")
                    }
                    .buttonStyle(RowOpenMorphButtonStyle())
                }
                // v0.2.233: the 选项 card is REMOVED (strict 1:1 —
                // upstream gates its rows desktop-only, absent on
                // Android). The interface rows were functional on
                // iOS, but the user confirmed removal. The TUN 覆盖
                // link was this card's row, so TunOverrideView is
                // now unreachable from this page (the view itself
                // stays — other entry points may exist).
                UpstreamCardSection(header: "系统隧道网络") {
                    UpstreamSettingRow(title: "包含所有网络") {
                        Toggle("包含所有网络", isOn: $settingsStore.includeAllNetworks)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.includeAllNetworks) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "排除本地网络") {
                        Toggle("排除本地网络", isOn: $settingsStore.excludeLocalNetworks)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.excludeLocalNetworks) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "排除 APN") {
                        Toggle("排除 APN", isOn: $settingsStore.excludeAPNs)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.excludeAPNs) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "排除蜂窝服务") {
                        Toggle("排除蜂窝服务", isOn: $settingsStore.excludeCellularServices)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.excludeCellularServices) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "强制路由") {
                        Toggle("强制路由", isOn: $settingsStore.enforceRoutes)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.enforceRoutes) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "排除设备间通信") {
                        Toggle("排除设备间通信", isOn: $settingsStore.excludeDeviceCommunication)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.excludeDeviceCommunication) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    Text("下次启动 VPN 时生效。")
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
        .upstreamNavBar(title: "网络")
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
            Button("取消", role: .cancel) {}
            Button("重置为 9000") {
                settingsStore.tunMtu = 9000
                settingsStore.save()
            }
            Button("保存") { saveMtu() }
        } message: {
            Text(mtuError ?? "MTU 取值 1280–65535，默认 9000，下次启动 VPN 时生效。")
        }
        .task {
            // The congestion gate needs the capability before the
            // user opens the picker (same refresh as TunOverrideView).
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

    var body: some View {
        List {
            if items.isEmpty {
                ContentUnavailableView(
                    "暂无地址",
                    systemImage: "list.bullet",
                    description: Text("点右上角 ⊕ 添加一条。")
                )
            }
            ForEach(items.indices, id: \.self) { index in
                Button {
                    editingIndex = index
                    editText = items[index]
                    editError = nil
                } label: {
                    Text(items[index])
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(Color(.label))
                }
                .buttonStyle(UpstreamTintButtonStyle())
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
        .upstreamNavBar(title: title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // v0.2.198: tonal pill via tonal: true (painted
                // inside the label by the component).
                // User request, IMG_1509.
                UpstreamBarButton(systemName: "plus", label: "添加", tonal: true) {
                    addText = ""
                    addError = nil
                    showAddDialog = true
                }
            }
        }
        .alert("添加", isPresented: $showAddDialog) {
            TextField(placeholder, text: $addText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) {}
            Button("添加") { addItem() }
        } message: {
            Text(addError ?? "CIDR 格式，如 0.0.0.0/0。")
        }
        .alert("编辑", isPresented: Binding(
            get: { editingIndex != nil },
            set: { if !$0 { editingIndex = nil } }
        )) {
            TextField(placeholder, text: $editText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) { editingIndex = nil }
            Button("保存") { saveEditedItem() }
        } message: {
            Text(editError ?? "CIDR 格式，如 0.0.0.0/0。")
        }
    }

    private func addItem() {
        let value = addText.trimmingCharacters(in: .whitespaces)
        guard NetworkSettingsView.isValidCIDR(value) else {
            addError = "格式不对，应为 a.b.c.d/n 或 IPv6 地址/n"
            DispatchQueue.main.async { showAddDialog = true }
            return
        }
        guard !items.contains(value) else {
            addError = "这条已存在"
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
            editError = "格式不对，应为 a.b.c.d/n 或 IPv6 地址/n"
            DispatchQueue.main.async { editingIndex = index }
            return
        }
        guard !items.contains(value) else {
            editError = "这条已存在"
            DispatchQueue.main.async { editingIndex = index }
            return
        }
        editError = nil
        items[index] = value
        editingIndex = nil
    }
}

/// One no-icon setting row (upstream network.dart _vpnToggle /
/// _networkToggle build ConfigToggleItem with no leading: the
/// Network/TUN field rows carry no glyph, so the title starts at the
/// 16pt card inset and the divider below starts there too).
private struct UpstreamSettingRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack {
            Text(title)
                .font(.body)
                .foregroundStyle(Color(.label))
            Spacer()
            control()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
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
