import SwiftUI

// MARK: - DNS settings (FlClash: Tools -> 进阶配置 -> DNS)
// The DNS fields of the shared dns.json, merged into
// config.apply's overlay by the extension. Same fields as the
// 常规 page's DNS section; this page is the Advanced hub's entry.
//
// v0.2.159: upstream nav bar + 17pt body rows (the 13pt container
// font is gone) + 17pt semibold grey section headers, and the
// option order now follows upstream dns.dart (listen first,
// enhanced-mode last; Nameserver in default-nameserver /
// nameserver / fallback / proxy-server-nameserver /
// direct-nameserver order). All ours-only fields are KEPT
// (restyled only) — each drives real core behaviour with no other
// UI: 启用 DNS, Fake-IP toggle, 监听路由标记， IPv6 超时， 缓存上限，
// Fake-IP 段/TTL, 解析策略， 备用懒查询， 代理节点解析策略，
// 直连跟随解析策略， the whole Fallback过滤 section, 按订阅覆盖.
// B-23: no save button — settings apply live (see applyDns). The page stays a List: InlineProfileOverrideSection
// (OverrideView.swift, another agent's file) emits SwiftUI
// Sections, which only render inside a List/Form — so the 24pt
// UpstreamCardSection conversion is blocked here; the List uses
// insetGrouped cards on the page background instead.

struct DnsSettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    // FlClash dns.dart:191-193: listen-routing-mark number field.
    // Stored here until the SettingsStore owner wires it into
    // dns.json ("listen-routing-mark").
    @AppStorage("ConcordiOS.dnsListenRoutingMark") private var listenRoutingMark = 0

    // v0.2.141 fix: restored — C7-d1 deleted the inline validators,
    // but CustomSubscriptionEditorView.swift:123 still calls this
    // static helper (scoped DNS listen validation). Verbatim from
    // the pre-141 implementation.
    /// "IP" or "IP:port" (FlClash validateListenAddress).
    static func isValidListenAddress(_ value: String) -> Bool {
        let host: String
        if value.hasPrefix("[") {
            // [IPv6]:port
            guard let close = value.firstIndex(of: "]") else { return false }
            host = String(value[value.index(after: value.startIndex)..<close])
            let rest = value[value.index(after: close)...]
            if !rest.isEmpty {
                guard rest.hasPrefix(":"), let port = Int(rest.dropFirst()), (1...65535).contains(port) else { return false }
            }
            return !host.isEmpty
        }
        let parts = value.split(separator: ":")
        if parts.count == 2 {
            guard let port = Int(parts[1]), (1...65535).contains(port) else { return false }
            host = String(parts[0])
        } else if parts.count == 1 {
            host = value
        } else {
            return false
        }
        return isValidIP(host)
    }

    private static func isValidIP(_ host: String) -> Bool {
        if host.contains(":") { return !host.isEmpty }
        let octets = host.split(separator: ".")
        guard octets.count == 4 else { return false }
        return octets.allSatisfy { octet in
            !octet.isEmpty && octet.count <= 3 && octet.allSatisfy(\.isNumber)
                && (Int(octet).map { (0...255).contains($0) } ?? false)
        }
    }

    /// Upstream section header: 17pt semibold, onSurfaceVariant grey.
    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(ConcordTheme.onSurfaceVariant)
    }

    /// P2 (B-23): discrete controls apply live through
    /// applyDnsSettings (save + configApply, idempotent); text
    /// fields apply on submit / when the page disappears.
    private func applyDns() {
        Task { await settingsStore.applyDnsSettings() }
    }

    // v0.2.192: body split into section subviews — the single List
    // expression was too large for the type checker (unable to
    // type-check in reasonable time). Content moved verbatim.
    @ViewBuilder
    private var optionsSection: some View {
        // B-24: upstream dns.dart has no intro text at the top
        // of the page.
        // FlClash dns.dart grouping: options first, then the
        // Fake-IP block, then the nameserver block. Option
        // order follows upstream (dns.dart:59-91): listen
        // first, enhanced-mode last; ours-only fields sit
        // next to the key they belong to.
        Section(header: sectionHeader("选项")) {
            Toggle("启用 DNS", isOn: $settingsStore.dnsEnabled)
                .toggleStyle(UpstreamToggleStyle())
                .onChange(of: settingsStore.dnsEnabled) { _, _ in applyDns() }
            TextField("监听地址，如 127.0.0.1:1053（留空为默认）", text: $settingsStore.dnsListen)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .onSubmit { applyDns() }
            Stepper("监听路由标记：\(listenRoutingMark == 0 ? "默认" : "\(listenRoutingMark)")", value: $listenRoutingMark, in: 0...65535)
                .onChange(of: listenRoutingMark) { _, _ in settingsStore.save() }
            Text("监听路由标记（listen-routing-mark）：DNS 监听套接字用的路由标记，0 为默认。改动随 DNS 设置保存，下次启动 VPN 或重载配置后生效。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("使用 Hosts", isOn: $settingsStore.dnsUseHosts)
                .toggleStyle(UpstreamToggleStyle())
                .onChange(of: settingsStore.dnsUseHosts) { _, _ in applyDns() }
            Toggle("使用系统 Hosts", isOn: $settingsStore.dnsUseSystemHosts)
                .toggleStyle(UpstreamToggleStyle())
                .onChange(of: settingsStore.dnsUseSystemHosts) { _, _ in applyDns() }
            Toggle("DNS 用 IPv6", isOn: $settingsStore.dnsIpv6)
                .toggleStyle(UpstreamToggleStyle())
                .onChange(of: settingsStore.dnsIpv6) { _, _ in applyDns() }
            Text("只控制 DNS 解析是否用 IPv6（核心 dns.ipv6，默认关），不影响通用里的 IPv6 开关。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Stepper("IPv6 超时：\(settingsStore.dnsIpv6Timeout) ms", value: $settingsStore.dnsIpv6Timeout, in: 0...10000, step: 10)
                .onChange(of: settingsStore.dnsIpv6Timeout) { _, _ in applyDns() }
            Toggle("遵循规则", isOn: $settingsStore.dnsRespectRules)
                .toggleStyle(UpstreamToggleStyle())
                .onChange(of: settingsStore.dnsRespectRules) { _, _ in applyDns() }
            Toggle("优先 HTTP/3", isOn: $settingsStore.dnsPreferH3)
                .toggleStyle(UpstreamToggleStyle())
                .onChange(of: settingsStore.dnsPreferH3) { _, _ in applyDns() }
            Picker("缓存算法", selection: $settingsStore.dnsCacheAlgorithm) {
                Text("LRU").tag("lru")
                Text("ARC").tag("arc")
            }
            .onChange(of: settingsStore.dnsCacheAlgorithm) { _, _ in applyDns() }
            Stepper("缓存上限：\(settingsStore.dnsCacheMaxSize) 条", value: $settingsStore.dnsCacheMaxSize, in: 0...65536, step: 256)
                .onChange(of: settingsStore.dnsCacheMaxSize) { _, _ in applyDns() }
            Picker("增强模式", selection: $settingsStore.dnsEnhancedMode) {
                Text("普通").tag("normal")
                Text("Fake-IP").tag("fake-ip")
                Text("redir-host").tag("redir-host")
                // No "hosts": the core rejects it as an
                // enhanced-mode (FlClash dns.dart:95).
            }
            .onChange(of: settingsStore.dnsEnhancedMode) { _, mode in
                settingsStore.dnsFakeIpEnabled = (mode == "fake-ip")
                applyDns()
            }
            Toggle("Fake-IP", isOn: $settingsStore.dnsFakeIpEnabled)
                .toggleStyle(UpstreamToggleStyle())
                .onChange(of: settingsStore.dnsFakeIpEnabled) { _, value in
                    settingsStore.dnsEnhancedMode = value ? "fake-ip" : "normal"
                    applyDns()
                }
        }
    }
    @ViewBuilder
    private var fakeIpSection: some View {
        // Upstream Fake-IP block (dns.dart:59-91): the filter
        // list first, then the filter mode; ours-only range /
        // TTL fields follow.
        Section(header: sectionHeader("Fake-IP")) {
            StringListEditor(items: $settingsStore.dnsFakeIpFilter, placeholder: "域名，如 example.com")
                .onChange(of: settingsStore.dnsFakeIpFilter) { _, _ in applyDns() }
            Picker("Fake-IP 过滤模式", selection: $settingsStore.dnsFakeIpFilterMode) {
                Text("黑名单").tag("blacklist")
                Text("白名单").tag("whitelist")
                Text("规则").tag("rule")
            }
            .onChange(of: settingsStore.dnsFakeIpFilterMode) { _, _ in applyDns() }
            TextField("Fake-IP 段，如 198.18.0.1/16", text: $settingsStore.dnsFakeIpRange)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .onSubmit { applyDns() }
            TextField("Fake-IP 段（IPv6），如 2001:db8::/32", text: $settingsStore.dnsFakeIpRange6)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .onSubmit { applyDns() }
            Stepper("Fake-IP TTL：\(settingsStore.dnsFakeIpTtl)", value: $settingsStore.dnsFakeIpTtl, in: 0...86400)
                .onChange(of: settingsStore.dnsFakeIpTtl) { _, _ in applyDns() }
        }
    }
    @ViewBuilder
    private var nameserverSection: some View {
        // FlClash dns.dart: the Nameserver section is one
        // bucket (default-nameserver + nameserver-policy +
        // nameserver + fallback + fallback-lazy-query +
        // proxy-server-nameserver + direct-nameserver + the
        // follow-policy toggle); upstream shows it untranslated
        // as "Nameserver". Order follows upstream's key order.
        Section(header: sectionHeader("Nameserver")) {
            StringListEditor(items: $settingsStore.dnsDefaultNameserver, placeholder: "默认解析服务器 IP")
                .onChange(of: settingsStore.dnsDefaultNameserver) { _, _ in applyDns() }
            Text("默认解析服务器：解析 Fake-IP 过滤域名和 nameserver 自身域名时用。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("上游 DoH 地址", text: $settingsStore.dnsNameserver)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .keyboardType(.URL)
                .onSubmit { applyDns() }
            StringListEditor(items: $settingsStore.dnsExtraNameservers, placeholder: "其它解析服务器，如 tls://1.1.1.1:853")
                .onChange(of: settingsStore.dnsExtraNameservers) { _, _ in applyDns() }
            Text("主上游在上面；这里的会追加到 nameserver 列表里。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            KeyValueListEditor(items: $settingsStore.dnsNameserverPolicy, keyPlaceholder: "域名 / 规则集", valuePlaceholder: "服务器")
                .onChange(of: settingsStore.dnsNameserverPolicy) { _, _ in applyDns() }
            Text("解析策略：键是域名或规则集（如 geosite:cn），值是解析服务器。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            StringListEditor(items: $settingsStore.dnsFallback, placeholder: "备用解析服务器")
                .onChange(of: settingsStore.dnsFallback) { _, _ in applyDns() }
            Toggle("备用懒查询", isOn: $settingsStore.dnsFallbackLazyQuery)
                .toggleStyle(UpstreamToggleStyle())
                .onChange(of: settingsStore.dnsFallbackLazyQuery) { _, _ in applyDns() }
            StringListEditor(items: $settingsStore.dnsProxyServerNameserver, placeholder: "代理节点解析服务器")
                .onChange(of: settingsStore.dnsProxyServerNameserver) { _, _ in applyDns() }
            KeyValueListEditor(items: $settingsStore.dnsProxyServerNameserverPolicy, keyPlaceholder: "域名 / 规则集", valuePlaceholder: "服务器")
                .onChange(of: settingsStore.dnsProxyServerNameserverPolicy) { _, _ in applyDns() }
            StringListEditor(items: $settingsStore.dnsDirectNameserver, placeholder: "直连解析服务器")
                .onChange(of: settingsStore.dnsDirectNameserver) { _, _ in applyDns() }
            Toggle("直连跟随解析策略", isOn: $settingsStore.dnsDirectNameserverFollowPolicy)
                .toggleStyle(UpstreamToggleStyle())
                .onChange(of: settingsStore.dnsDirectNameserverFollowPolicy) { _, _ in applyDns() }
        }
    }
    @ViewBuilder
    private var fallbackFilterSection: some View {
        // Upstream l.fallbackFilter = "Fallback过滤".
        Section(header: sectionHeader("Fallback过滤")) {
            Toggle("GeoIP 过滤", isOn: $settingsStore.dnsFallbackFilterGeoip)
                .toggleStyle(UpstreamToggleStyle())
                .onChange(of: settingsStore.dnsFallbackFilterGeoip) { _, _ in applyDns() }
            TextField("GeoIP 国家码，如 CN", text: $settingsStore.dnsFallbackFilterGeoipCode)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .onSubmit { applyDns() }
                // v0.2.196: the divider below this row was missing —
                // the GeoSite StringListEditor's addRow hides its
                // own listRowSeparator (which hides the separator
                // ABOVE it, i.e. this row's bottom edge) and only
                // draws a manual Divider at ITS OWN bottom, so
                // nothing ever drew this boundary. Restore it with
                // the same manual hairline StringListEditor uses
                // (Divider offset 10pt, landing on the boundary),
                // so it matches the GeoSite→IP段→域名 dividers.
                .overlay(alignment: .bottom) {
                    Divider().offset(y: 10)
                }
            StringListEditor(items: $settingsStore.dnsFallbackFilterGeosite, placeholder: "GeoSite，如 gfw")
                .onChange(of: settingsStore.dnsFallbackFilterGeosite) { _, _ in applyDns() }
            StringListEditor(items: $settingsStore.dnsFallbackFilterIpcidr, placeholder: "IP 段，如 1.2.3.0/24")
                .onChange(of: settingsStore.dnsFallbackFilterIpcidr) { _, _ in applyDns() }
            StringListEditor(items: $settingsStore.dnsFallbackFilterDomain, placeholder: "域名")
                .onChange(of: settingsStore.dnsFallbackFilterDomain) { _, _ in applyDns() }
        }
    }
    @ViewBuilder
    private var overrideSection: some View {
        // v0.2.141 (C7-c1): per-profile DNS overrides live on
        // this page now (FlClash DnsView.profile), not behind a
        // link to the generic OverrideView.
        InlineProfileOverrideSection(section: .dns)
    }
    @ViewBuilder
    private var applyMessageSection: some View {
        // B-23: no save button upstream (real-time apply); the
        // apply message line is kept so failures stay visible.
        if let message = settingsStore.dnsApplyMessage {
            Section {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
    var body: some View {
        List {
            optionsSection
            fakeIpSection
            nameserverSection
            fallbackFilterSection
            overrideSection
            applyMessageSection
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .contentMargins(.top, 16)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "DNS")
        // B-23: every discrete control (toggles, steppers, pickers,
        // list editors) applies live. Text fields apply on submit
        // (above) and once when leaving the page. The listen-routing
        // mark stepper is excluded: it is @AppStorage-local and not
        // yet wired into dns.json (see its comment), so applying
        // would be a no-op for it.
        .onDisappear { applyDns() }
    }
}
