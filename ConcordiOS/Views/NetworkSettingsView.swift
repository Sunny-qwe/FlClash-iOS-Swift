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

struct NetworkSettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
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
    }

    /// The congestion-controller override (global TUN override key,
    /// upstream network.dart:330-388 — the TUN card's options row).
    /// Absent = the spec default "cubic".
    private var congestionValue: String {
        guard case .string(let value) = overrideStore.state(scope: nil, section: .tun)["congestion-controller"] else { return "cubic" }
        return value
    }

    /// The congestion options the core reports (nil = never queried
    /// — fall back to the two known values); the current value is
    /// always offered so an already-enabled key stays editable.
    private var congestionOptions: [String] {
        var options = overrideStore.congestionControllers ?? ["cubic", "bbr"]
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

    /// FlClash's local-network-protection defaults (moved here
    /// from LocalNetworkView in v0.2.136 — M4: the Tools →
    /// 本地网络设置 row moves to Advanced → 网络）: these three
    /// CIDRs in routeExcludeAddress keep local services
    /// (AirDrop, LAN devices) out of the tunnel.
    static let protectionCIDRs = ["127.0.0.0/8", "10.7.0.0/24", "::1/128"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // B-43 (v0.2.192): the TUN card is upstream's 5 iOS
                // rows (network.dart:330-388) — MTU (tap-to-edit
                // number row, B-50) / congestion control (options)
                // / bypass-private-route toggle / route addresses
                // (list edit page, B-48) / excluded route addresses
                // (list edit page, B-48). The iOS-only extension
                // rows (enable / stack / DNS server) moved to the
                // "TUN 基础" card below — they have no other UI, so
                // removing them from the page would strand the
                // switches.
                UpstreamCardSection(header: "TUN") {
                    UpstreamSettingRow(title: "MTU") {
                        Button {
                            mtuText = "\(settingsStore.tunMtu)"
                            mtuError = nil
                            showMtuDialog = true
                        } label: {
                            HStack(spacing: 4) {
                                Text("\(settingsStore.tunMtu)")
                                    .foregroundStyle(Color(.label))
                                UpstreamChevron()
                            }
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                    }
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "拥塞控制") {
                        Picker("拥塞控制", selection: Binding(
                            get: { congestionValue },
                            set: { overrideStore.setValue(scope: nil, section: .tun, key: "congestion-controller", value: .string($0)) }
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
                    UpstreamSettingRow(title: "绕过私有路由") {
                        Toggle("绕过私有路由", isOn: $settingsStore.bypassPrivateRoute)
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
                        UpstreamNavRowContent(icon: "list.bullet", title: "路由地址", value: "\(routeAddresses.count) 条")
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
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
                        UpstreamNavRowContent(icon: "list.bullet", title: "排除路由地址", value: "\(settingsStore.routeExcludeAddress.count) 条")
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                }
                UpstreamCardSection(header: "TUN 基础") {
                    UpstreamSettingRow(title: "启用 TUN") {
                        Toggle("启用 TUN", isOn: $settingsStore.tunEnabled)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.tunEnabled) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "协议栈") {
                        Picker("协议栈", selection: $settingsStore.tunStack) {
                            Text("gVisor").tag("gvisor")
                            Text("系统").tag("system")
                            Text("Lwip").tag("lwip")
                        }
                        .pickerStyle(.menu)
                    }
                    .onChange(of: settingsStore.tunStack) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    HStack(spacing: 16) {
                        TextField("DNS 服务器，逗号分隔", text: $settingsStore.tunDns)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .onSubmit { settingsStore.save() }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 56)
                }
                UpstreamCardSection(header: "网络") {
                    // FlClash VpnSections (network.dart:474-524, iOS):
                    // system proxy, bypass-domain, IPv6, DNS hijacking,
                    // in that order. The switch + list write to
                    // tunnel.json (SettingsStore); the list is only
                    // passed to the VPN setup while the switch is on
                    // (FlClash core.dart:247).
                    UpstreamSettingRow(title: "系统代理") {
                        Toggle("系统代理", isOn: $settingsStore.systemProxy)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.systemProxy) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    BypassDomainEditorView()
                    UpstreamDivider(leading: 16)
                    Text("系统代理：上游 iOS 版提供的开关，随隧道设置保存；它是否影响 iOS 的系统代理行为尚未验证——iOS 的包隧道主要靠接口路由接管流量。绕过域名只在系统代理打开时传给 VPN 设置，开关关闭不会丢掉列表。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "IPv6") {
                        Toggle("IPv6", isOn: $settingsStore.ipv6)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.ipv6) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "DNS 劫持") {
                        Toggle("DNS 劫持", isOn: $settingsStore.dnsHijack)
                            .labelsHidden()
                            .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    .onChange(of: settingsStore.dnsHijack) { _, _ in settingsStore.save() }
                    UpstreamDivider(leading: 16)
                    Text("关闭后隧道不再设置 DNS 服务器，系统 DNS 保持原样，DNS 请求不走代理。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    UpstreamDivider(leading: 16)
                    UpstreamSettingRow(title: "出站网卡模式") {
                        Picker("出站网卡模式", selection: $settingsStore.interfaceNameMode) {
                            Text("跟随订阅").tag("follow")
                            Text("清空").tag("clear")
                            Text("指定网卡").tag("custom")
                        }
                        .pickerStyle(.menu)
                    }
                    .onChange(of: settingsStore.interfaceNameMode) { _, _ in settingsStore.save() }
                    if settingsStore.interfaceNameMode == "custom" {
                        UpstreamDivider(leading: 16)
                        HStack(spacing: 16) {
                            TextField("网卡名，如 en0", text: $settingsStore.interfaceName)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .onSubmit { settingsStore.save() }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(minHeight: 56)
                    }
                    UpstreamDivider(leading: 16)
                    Text("跟随订阅：用订阅自己的 interface-name；清空：强制不绑定网卡；指定网卡：核心出站走这块网卡（还会作为 TUN 的自动检测依据）。写入 general-overlay.json，随 config.apply 的 overlay 下发。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    UpstreamDivider(leading: 16)
                    NavigationLink {
                        TunOverrideView()
                    } label: {
                        UpstreamNavRowContent(icon: "slider.horizontal.3", title: "TUN 覆盖（拥塞控制、路由、劫持…）")
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                }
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
                    Text("iOS 隧道开关，下次启动 VPN 时生效；默认值与系统默认一致。包含所有网络会把全部流量送进隧道；其余几项把本地网络、运营商配置、蜂窝服务和设备间通信排除在外。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
                UpstreamCardSection(header: "路由") {
                    // M4 (v0.2.136): the 本地网络保护 toggle, moved
                    // from the deleted Tools → 本地网络设置 page — it
                    // only manipulates routeExcludeAddress, which this
                    // section already edits.
                    UpstreamSettingRow(title: "本地网络保护") {
                        Toggle("本地网络保护", isOn: Binding(
                            get: { Self.protectionCIDRs.allSatisfy { settingsStore.routeExcludeAddress.contains($0) } },
                            set: { on in
                                if on {
                                    for cidr in Self.protectionCIDRs where !settingsStore.routeExcludeAddress.contains(cidr) {
                                        settingsStore.routeExcludeAddress.append(cidr)
                                    }
                                } else {
                                    settingsStore.routeExcludeAddress.removeAll { Self.protectionCIDRs.contains($0) }
                                }
                                settingsStore.save()
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
                    }
                    UpstreamDivider(leading: 16)
                    Text("开启后 127.0.0.0/8、10.7.0.0/24、::1/128 不走隧道，本地服务（隔空投送、局域网设备等）不受影响。路由地址与排除路由地址在上面的 TUN 卡里编辑。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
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
            Button("重置为 1500") {
                settingsStore.tunMtu = 1500
                settingsStore.save()
            }
            Button("保存") { saveMtu() }
        } message: {
            Text(mtuError ?? "MTU 取值 1280–65535，默认 1500，下次启动 VPN 时生效。")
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

/// One upstream-style settings row (v0.2.159): grey 24pt icon,
/// 17pt regular title, control trailing — the same geometry as
/// UpstreamNavRowContent (16pt insets, 56pt min height) composed
/// from the shared atoms, for rows whose trailing is a control
/// instead of a chevron.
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

/// The bypass-domain list editor (FlClash network.dart
/// BypassDomainItem, in VpnSections and in the Network page's
/// system-proxy section). The list lives in
/// SettingsStore.bypassDomain and is written to tunnel.json (only
/// passed to the VPN setup while the system-proxy switch is on).
/// (v0.2.136: the second user, LocalNetworkView, was deleted with
/// the Tools → 本地网络设置 page — the editor now lives only here.)
struct BypassDomainEditorView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @State private var newDomain = ""
    @State private var domainError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Text("绕过域名")
                    .font(.body)
                    .foregroundStyle(Color(.label))
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            ForEach(settingsStore.bypassDomain, id: \.self) { domain in
                UpstreamDivider(leading: 16)
                HStack {
                    Text(domain)
                        .font(.system(.body, design: .monospaced))
                    Spacer()
                    Button {
                        settingsStore.bypassDomain.removeAll { $0 == domain }
                        settingsStore.save()
                    } label: {
                        Image(systemName: "minus.circle")
                            .foregroundStyle(.red)
                    }
                    // v0.2.216 P1-14: a ± circle button swells.
                    .buttonStyle(UpstreamSwellButtonStyle())
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 56)
            }
            UpstreamDivider(leading: 16)
            HStack {
                TextField("域名，如 example.com", text: $newDomain)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("添加") {
                    addDomain()
                }
                .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            if let domainError {
                Text(domainError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
        }
    }

    private func addDomain() {
        let value = newDomain.trimmingCharacters(in: .whitespaces).lowercased()
        guard Self.isValidDomain(value) else {
            domainError = "格式不对，应为域名，如 example.com"
            return
        }
        guard !settingsStore.bypassDomain.contains(value) else {
            domainError = "这个域名已存在"
            return
        }
        domainError = nil
        settingsStore.bypassDomain.append(value)
        settingsStore.save()
        newDomain = ""
    }

    /// A bare domain: labels of letters/digits/hyphens separated
    /// by dots, no leading/trailing dot or hyphen, no whitespace.
    /// Wildcards ("*.example.com") are rejected — FlClash's list
    /// holds plain domains.
    static func isValidDomain(_ value: String) -> Bool {
        guard !value.isEmpty, !value.contains(" "), !value.contains("*"),
              !value.hasPrefix("."), !value.hasSuffix("."),
              !value.hasPrefix("-"), !value.hasSuffix("-") else { return false }
        return value.split(separator: ".").allSatisfy { label in
            !label.isEmpty && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
                && !label.hasPrefix("-") && !label.hasSuffix("-")
        }
    }
}
