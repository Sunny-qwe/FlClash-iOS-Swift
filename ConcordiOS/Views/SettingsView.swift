import SwiftUI
import UIKit

// MARK: - Upstream row atoms (v0.2.159, shared by the Settings cluster)
// Defined here — not in DesignSystem.swift (coordinator-owned):
// toggle / picker / stepper rows in the upstream card style, built
// on the shared UpstreamDivider / UpstreamToggleStyle atoms.
// Upstream's general/config field rows carry NO leading glyph
// (general.dart has none), so these rows have no icon either and
// their titles start at the 16pt card inset (dividers leading 16).

/// One 56pt upstream toggle row: 17pt title, optional 15pt grey
/// subtitle, UpstreamToggleStyle switch (52x32, solid grey OFF
/// track). The whole row toggles (upstream ListItem.toggle).
struct UpstreamToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Color(.label))
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                }
            }
        }
        .toggleStyle(UpstreamToggleStyle())
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}

/// One 56pt upstream options row: 17pt title, optional 15pt grey
/// subtitle, menu Picker showing the current value.
struct UpstreamPickerRow<Value: Hashable, Options: View>: View {
    let title: String
    var subtitle: String? = nil
    @Binding var selection: Value
    @ViewBuilder let options: () -> Options

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Color(.label))
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                }
            }
            Spacer()
            Picker("", selection: $selection) { options() }
                .pickerStyle(.menu)
                .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}

/// One 56pt upstream stepper row: 17pt title, 15pt grey value
/// subtitle, − / + stepper.
struct UpstreamStepperRow: View {
    let title: String
    var valueText: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int = 1

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Color(.label))
                Text(valueText)
                    .font(.subheadline)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
            Spacer()
            Stepper("", value: $value, in: range, step: step)
                .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}

// MARK: - Settings / Tools (FlClash: ToolsView, lib/views/tools.dart)
// FlClash's Tools page is the settings hub: locale, theme, hotkeys,
// access, backup, advanced config, general config (log level, ports,
// allow LAN, IPv6, sniffing, user agent, delay timeout), plus the
// "More" pages (Requests, DNS, Resources, Logs). On iOS the equivalents
// are: 通用、TUN、DNS、MITM、网络、提供方、资源、关于. DNS queries and
// Resources are sub-pages here, matching FlClash's moreFull/more modes.
//
// v0.2.159: upstream FlClash general.dart order + wording
// (启动与后台 / 请求 / 入站 / 出站 / 连接 / 核心 / 日志与诊断,
// then the kept 配置 / 图标源 / 更多工具 sections). Sections and
// entries removed here are all duplicates of Tools landing rows or
// Advanced pages — see the per-page table in
// scratch/v0.2.159/reports/settings-cluster.md.

struct SettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var profileStore: ProfileStore
    // User-imported group icon pack (Settings → 图标源). A shared
    // singleton, not an environment object: the Proxies page reads
    // it through its icon leaf views only, never at page level.
    @ObservedObject private var iconPack = IconPackStore.shared
    /// Cached 主机映射 summary ("无" / "N 条"): hosts.json is
    /// read + parsed once here (and refreshed on appear) instead
    /// of on every body evaluation.
    @State private var hostsSummaryCache: String = Self.readHostsSummary()
    // FlClash general/port_form.dart: HTTP / redir ports
    // (0 = disabled, otherwise 1024–49151, no conflicts).
    // tproxy is linux/android-only (B-09) and has no field.
    // SettingsStore writes them into the shared general-overlay.json
    // (RawConfig kebab-case keys, as FlClash writes rawConfig) and
    // PacketTunnelProvider.buildApplyOverlay merges every key into
    // every config.apply overlay — boot and live re-apply (C1-c5).
    @AppStorage("ConcordiOS.httpPort") private var httpPort = 0
    @AppStorage("ConcordiOS.redirPort") private var redirPort = 0
    @AppStorage("ConcordiOS.tproxyPort") private var tproxyPort = 0
    /// Port form sheet (upstream general/port_form.dart): the five
    /// ports live on one 端口 row + form sheet, not as inline
    /// steppers.
    @State private var showPortForm = false

    /// The app's own version (Info.plist CFBundleShortVersionString),
    /// never a hardcoded string.
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    /// Hosts summary for the 核心 → Hosts row: "无" when the
    /// user has no hosts.json entries, else "N 条". Read from the
    /// shared hosts.json (same file HostsView edits).
    private static func readHostsSummary() -> String {
        guard let url = ConfigStore.sharedFileURL(name: ConfigStore.hostsFileName),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
            return "common.none".l10n
        }
        return json.isEmpty ? "common.none".l10n : String(format: "common.count.hosts".l10n, "\(json.count)")
    }

    private var hostsSummary: String { hostsSummaryCache }

    /// Keep-alive display: 0 = the core default. Idle defaults to
    /// 15 s (Go's defaultTCPKeepAliveIdle, which concord inherits
    /// when keep-alive-idle is unset); the interval default could
    /// not be verified from the core code in this tree, so 0 shows
    /// "默认" rather than a guessed number.
    private var keepAliveIdleText: String {
        settingsStore.keepAliveIdle == 0 ? "settings.keepalive.idleDefault".l10n : String(format: "common.seconds".l10n, "\(settingsStore.keepAliveIdle)")
    }

    private var keepAliveIntervalText: String {
        settingsStore.keepAliveInterval == 0 ? "common.default".l10n : String(format: "common.seconds".l10n, "\(settingsStore.keepAliveInterval)")
    }

    /// B-02 (general.dart:303-321, same logic as
    /// GeneralAuthView): enabling the controller with an empty
    /// secret auto-generates a random 32-char one; disabling it
    /// clears the secret. Persists on every flip.
    private var externalControllerBinding: Binding<Bool> {
        Binding(
            get: { settingsStore.externalControllerEnabled },
            set: { newValue in
                settingsStore.externalControllerEnabled = newValue
                if newValue {
                    if settingsStore.externalControllerSecret.isEmpty {
                        settingsStore.externalControllerSecret = GeneralAuthView.randomSecret(length: 32)
                    }
                } else {
                    settingsStore.externalControllerSecret = ""
                }
                settingsStore.save()
                // v0.2.219: live-apply (upstream patches the running
                // core on toggle; previously this only saved).
                Task { await settingsStore.applyGeneralToCore() }
            }
        )
    }

    var body: some View {
        // No NavigationStack here on purpose: this page is pushed
        // from the Tools tab, whose stack provides the navigation
        // bar.
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // 启动与后台 (upstream general.dart _startupItems):
                // 自动运行 + 按需运行。上游另三行 minimizeOnExit /
                // exclude(hidden) / showNotificationStopAction 是
                // Android/桌面专属，iOS 没有底层实现，v0.2.219
                // 用户决定：直接删掉，不留置灰摆设。
                VStack(alignment: .leading, spacing: 8) {
                    UpstreamCardSection(header: "settings.section.startup".l10n) {
                        UpstreamToggleRow(title: "settings.autorun".l10n, isOn: $settingsStore.autoRun)
                        UpstreamDivider(leading: 16)
                        NavigationLink {
                            OnDemandView()
                        } label: {
                            UpstreamNavRowContent(icon: "wifi", title: "settings.ondemand".l10n)
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                    }
                    Text("自动运行会在打开应用时启动代理。")
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                }

                // 请求 (upstream _requestItems): 用户代理 + 校验 TLS
                // 证书. The 自动检查更新 toggle lived here until
                // v0.2.159 — upstream puts it in About → 更新
                // (about.dart:89-102); removed here, to be added
                // there by the About agent (AboutView has no 更新
                // section yet). Behaviour/default unchanged.
                VStack(alignment: .leading, spacing: 8) {
                    UpstreamCardSection(header: "请求") {
                        NavigationLink {
                            UserAgentsView()
                        } label: {
                            UpstreamNavRowContent(
                                icon: "globe",
                                title: "settings.userAgent".l10n,
                                subtitle: settingsStore.globalUa.isEmpty ? "common.default".l10n : settingsStore.globalUa
                            )
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                        UpstreamDivider()
                        UpstreamToggleRow(title: "settings.checkCertificate".l10n, isOn: $settingsStore.checkCertificate)
                    }
                    Text("关闭证书校验后，订阅和备份可能遭中间人攻击。")
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                }

                // 入站 (upstream _inboundItems): 端口 row (subtitle
                // = mixed-port number) → form sheet with the same
                // fields (general/port_form.dart:26-76);
                // 局域网代理; 外部控制器 toggle + 密钥行（仅开启
                // 时）+ CORS toggle（仅开启时，general.dart:303-321）
                // inline; 鉴权子页链接（保留，GeneralAuthView 不动）;
                // 认证 toggle.
                VStack(alignment: .leading, spacing: 8) {
                    UpstreamCardSection(header: "settings.section.inbound".l10n) {
                        Button { showPortForm = true } label: {
                            UpstreamNavRowContent(icon: "number", title: "端口", subtitle: "\(settingsStore.mixedPort)")
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                        UpstreamDivider()
                        UpstreamToggleRow(title: "settings.allowLan".l10n, isOn: $settingsStore.allowLan)
                        UpstreamDivider(leading: 16)
                        // B-02 (general.dart:303-321): the external
                        // controller toggle lives inline on this
                        // page upstream, with the secret row and
                        // the CORS toggle only while it is on.
                        // The GeneralAuthView sub-page link below
                        // is kept as well (it holds the auth rows).
                        UpstreamToggleRow(title: "开启外部控制器", isOn: externalControllerBinding)
                        if settingsStore.externalControllerEnabled {
                            UpstreamDivider(leading: 16)
                            HStack(spacing: 16) {
                                Text("控制器密钥")
                                    .font(.body)
                                    .foregroundStyle(Color(.label))
                                SecureField("控制器密钥", text: $settingsStore.externalControllerSecret)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .font(.body)
                                    .multilineTextAlignment(.trailing)
                                    .onSubmit {
                                        settingsStore.save()
                                        Task { await settingsStore.applyGeneralToCore() }
                                    }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                            UpstreamDivider(leading: 16)
                            UpstreamToggleRow(title: "允许跨域访问（CORS）", isOn: $settingsStore.externalControllerCors)
                        }
                        UpstreamDivider(leading: 16)
                        NavigationLink {
                            GeneralAuthView()
                        } label: {
                            UpstreamNavRowContent(
                                icon: "key",
                                title: "settings.externalControllerSecret".l10n,
                                value: settingsStore.externalControllerSecret.isEmpty ? "common.notset".l10n : settingsStore.externalControllerSecret
                            )
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                        UpstreamDivider()
                        UpstreamToggleRow(title: "settings.auth".l10n, isOn: $settingsStore.authEnabled)
                    }
                    // v0.2.219: upstream inbound footer is
                    // externalControllerDesc (+ externalControllerCorsDesc
                    // on a second line while the controller is on;
                    // general.dart joins with '\n'). The old port
                    // explainer that lived here moves nowhere — the
                    // port form sheet keeps its own validation help.
                    Text("外部控制器监听 9090 端口。" + (settingsStore.externalControllerEnabled ? "\n允许网页面板从其他网址连接。" : ""))
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                }

                // 出站 — KEPT functional (restyle only): upstream
                // has keep-alive in desktop-only outboundItems
                // (network.dart:396-425) and IPv6 in the
                // Android-only VpnSections, but the three
                // keep-alive keys + IPv6 are real core behaviour
                // with no other UI in our app, so they stay here.
                VStack(alignment: .leading, spacing: 8) {
                    UpstreamCardSection(header: "settings.section.outbound".l10n) {
                        UpstreamToggleRow(title: "settings.disableKeepAlive".l10n, isOn: $settingsStore.disableKeepAlive)
                        UpstreamDivider(leading: 16)
                        // TCP 保活（核心 keep-alive-idle / interval /
                        // disable-keep-alive；0 = 核心默认）。经
                        // general-overlay.json 下发，下次启动 VPN 或切换出站
                        // 模式时生效。
                        UpstreamStepperRow(title: "settings.keepalive.idleLabel".l10n, valueText: keepAliveIdleText, value: $settingsStore.keepAliveIdle, range: 0...3600, step: 15)
                        UpstreamDivider(leading: 16)
                        UpstreamStepperRow(title: "settings.keepalive.intervalLabel".l10n, valueText: keepAliveIntervalText, value: $settingsStore.keepAliveInterval, range: 0...3600, step: 15)
                        UpstreamDivider(leading: 16)
                        UpstreamToggleRow(title: "IPv6", isOn: $settingsStore.ipv6)
                    }
                    Text("保活空闲 / 间隔为 0 表示用核心默认（空闲 15 秒）。改动在下次启动 VPN 时生效；切换出站模式时也会立即应用。")
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                }

                // 连接 (upstream _connectionItems,
                // general.dart:330-352) — v0.2.219 去重核实：本页
                // 只有一个 连接 分组、四项（grep 全文件仅一处
                // settings.section.connection）。参考图里上面那组
                // 只有三项是滚动长截图拼接重影，不是真实 UI；留
                // 的就是下面这组完整四项。源码四项（general.dart
                // _connectionItems）：延迟测试超时（默认 8000 ms，
                // 选项 constant.dart:101 [500,1000,2000,5000,8000]）、
                // 始终查找进程（默认关 = strict）、自动关闭连接
                // （上游默认开，AppSettingProps.closeConnections
                // @Default(true)）、仅统计代理流量（默认关）。
                // B-04: the 域名嗅探 master toggle, TCP 并发 and
                // 统一延迟 do NOT belong here upstream — TCP 并发 /
                // 统一延迟 live only in the core-override spec
                // (overrides.dart: 40-72) and stay in the 内核
                // override card below; the sniffer master is the
                // per-profile sniffer page's own 状态
                // (SnifferSettingsView).
                VStack(alignment: .leading, spacing: 8) {
                    UpstreamCardSection(header: "settings.section.connection".l10n) {
                        UpstreamPickerRow(title: "settings.delayTestTimeout".l10n, selection: $settingsStore.delayTestTimeout) {
                            Text("500 ms").tag(500)
                            Text("1000 ms").tag(1000)
                            Text("2000 ms").tag(2000)
                            Text("5000 ms").tag(5000)
                            Text("8000 ms").tag(8000)
                            // A value saved by the old Stepper (500–8000,
                            // step 500) or the old menu (3000/10000/15000)
                            // may not be one of the five upstream menu
                            // options — keep it selectable instead of
                            // showing a blank picker.
                            if ![500, 1000, 2000, 5000, 8000].contains(settingsStore.delayTestTimeout) {
                                Text("\(settingsStore.delayTestTimeout) ms").tag(settingsStore.delayTestTimeout)
                            }
                        }
                        UpstreamDivider(leading: 16)
                        // NOTED DIFFERENCE (flagged, kept on purpose):
                        // MuYu shows 始终查找进程 as a toggle; ours keeps
                        // the 3-way Picker (默认 strict / 始终 always /
                        // 关闭 off) — collapsing it to a toggle would force
                        // "off" on everyone who never touched it and disable
                        // PROCESS-NAME / PROCESS-PATH rules (config B4).
                        UpstreamPickerRow(title: "查找进程", selection: $settingsStore.findProcessModeSetting) {
                            Text("settings.findProcess.strict".l10n).tag("strict")
                            Text("settings.findProcess.always".l10n).tag("always")
                            Text("settings.findProcess.off".l10n).tag("off")
                        }
                        UpstreamDivider(leading: 16)
                        UpstreamToggleRow(title: "settings.autoCloseConnections".l10n, isOn: $settingsStore.autoCloseConnections)
                        UpstreamDivider(leading: 16)
                        UpstreamToggleRow(title: "settings.onlyStatisticsProxy".l10n, isOn: $settingsStore.onlyStatisticsProxy)
                    }
                    // v0.2.219: upstream _connectionItems has NO
                    // footer — the two custom footnotes that lived
                    // here （查找进程生效值说明、仅统计代理流量
                    // 说明） are deleted. onlyStatisticsProxy still
                    // takes effect immediately (traffic.json is
                    // file-watched by the extension + TrafficStore).
                }

                // 核心 (upstream OverrideSection, title
                // appLocalizations.core = '内核'; the old hardcoded
                // "核心" was wrong — use the l10n key).
                VStack(alignment: .leading, spacing: 8) {
                    UpstreamCardSection(header: "settings.section.core".l10n) {
                        NavigationLink {
                            HostsView()
                        } label: {
                            UpstreamNavRowContent(icon: "list.bullet", title: "Hosts", subtitle: hostsSummary)
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                        UpstreamDivider()
                        // FlClash general.dart:360 _coreItems:
                        // appendSystemDns — append the system DNS
                        // servers to dns.nameserver at config build
                        // (task.dart:314). Wired in SettingsStore:
                        // the servers are read from /etc/resolv.conf
                        // and appended to dns.json's nameserver list.
                        UpstreamToggleRow(title: "settings.appendSystemDns".l10n, isOn: $settingsStore.appendSystemDns)
                        UpstreamDivider(leading: 16)
                        NavigationLink {
                            OverrideView()
                        } label: {
                            UpstreamNavRowContent(icon: "slider.horizontal.3", title: "settings.addOverride".l10n)
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                    }
                    OverrideSectionEditorCard(section: .general, scope: .constant(nil))
                        .padding(.top, 16) // 8 (group spacing) + 16 = 24, the page's inter-card gap
                    // v0.2.219: upstream override-section footer is
                    // generalOverrideDesc (l10n_zh:2932). The old
                    // 追加系统 DNS explainer is deleted — upstream
                    // has no note for it on this page.
                    Text("添加的项覆写所有配置的对应设置。")
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                }

                // 日志与诊断 (upstream _logItems): 日志捕获 only.
                // The 日志级别 picker lived here until v0.2.159 —
                // upstream sets the level in the Logs page menu
                // (logs.dart:76-100); LogsView already has that
                // submenu (Picker "日志等级" writing
                // SettingsStore.logLevel), so nothing else to move.
                // v0.2.219: the missing upstream footer logcatDesc
                // is added (was absent).
                VStack(alignment: .leading, spacing: 8) {
                    UpstreamCardSection(header: "settings.section.logs".l10n) {
                        // v0.2.68: the 日志捕获 toggle is back (deleted in
                        // v0.2.40). When it is OFF the Tools → 日志 row is
                        // hidden (ToolsView gates on openLogs); logging
                        // itself is still collected by LogStore either way.
                        UpstreamToggleRow(title: "settings.openLogs".l10n, isOn: $settingsStore.openLogs)
                    }
                    Text("关闭日志捕获会隐藏日志入口。")
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                }

                // 配置 — KEPT (restyle only): the only entry to the
                // global NTP / 嗅探 pages. Upstream has NTP/Sniffer
                // per-profile only, but our global pages are the
                // only UI for those settings.
                VStack(alignment: .leading, spacing: 8) {
                    UpstreamCardSection(header: "settings.section.config".l10n) {
                        NavigationLink {
                            NtpSettingsView()
                        } label: {
                            UpstreamNavRowContent(icon: "clock", title: "NTP")
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                        UpstreamDivider()
                        NavigationLink {
                            SnifferSettingsView()
                        } label: {
                            UpstreamNavRowContent(icon: "waveform", title: "settings.sniff".l10n)
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                    }
                    Text("settings.sniff.hint".l10n)
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                }

                // 图标源 — KEPT (restyle only): NOT a duplicate of
                // Advanced → 图标集. Evidence: IconPackStore is the
                // single app-wide name→URL pack that ProxiesView /
                // Dashboard actually resolve group icons from
                // (IconPackStore.shared.iconURL); IconSetStore
                // manages multiple imported packs + a picker whose
                // selectedPack has no consumer outside IconSetsView.
                // Removing this section would orphan the live pack.
                VStack(alignment: .leading, spacing: 8) {
                    UpstreamCardSection(header: "settings.section.iconSource".l10n) {
                        HStack(spacing: 16) {
                            UpstreamRowIcon(systemName: "link")
                            TextField("settings.iconSource.urlPlaceholder".l10n, text: $iconPack.urlText)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.body)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        UpstreamDivider(leading: 16)
                        HStack(spacing: 16) {
                            Button(iconPack.iconCount > 0 ? "common.update".l10n : "common.import".l10n) {
                                Task { await iconPack.importPack() }
                            }
                            // P2-9 (v0.2.218): Tint. The foreground is
                            // set explicitly: a custom ButtonStyle does
                            // not inherit the default accent text colour.
                            .buttonStyle(UpstreamTintButtonStyle())
                            .foregroundStyle(ConcordTheme.accent)
                            .disabled(iconPack.isImporting || iconPack.urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            Spacer()
                            if iconPack.isImporting {
                                ProgressView()
                            } else if iconPack.iconCount > 0 {
                                Button("common.delete".l10n, role: .destructive) {
                                    iconPack.clearPack()
                                }
                                // P2-9 (v0.2.218): Tint; the red is set
                                // explicitly, as a custom ButtonStyle
                                // does not honour the destructive role.
                                .buttonStyle(UpstreamTintButtonStyle())
                                .foregroundStyle(.red)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        if let name = iconPack.packName, iconPack.iconCount > 0 {
                            UpstreamDivider(leading: 16)
                            iconPackValueRow(title: "settings.iconPack.name".l10n, value: name)
                            UpstreamDivider(leading: 16)
                            iconPackValueRow(title: "settings.iconPack.count".l10n, value: String(format: "common.count.items".l10n, "\(iconPack.iconCount)"))
                            if let date = iconPack.fetchedAt {
                                UpstreamDivider(leading: 16)
                                iconPackValueRow(title: "settings.iconPack.updated".l10n, value: date.formatted(date: .abbreviated, time: .shortened))
                            }
                        }
                    }
                    if iconPack.packName == nil || iconPack.iconCount == 0 {
                        Text("settings.iconSource.hint".l10n)
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            .padding(.horizontal, 16)
                    }
                    if let error = iconPack.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 16)
                    } else if let notice = iconPack.noticeMessage {
                        Text(notice)
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            .padding(.horizontal, 16)
                    }
                }

                // 更多工具 — KEPT (restyle only): without this
                // section the three pages are unreachable. Upstream
                // has no such section in Settings, and none of these
                // three pages has an upstream standalone entry:
                // RulesView is the global rules-in-force viewer
                // (upstream shows rules in force only inside the
                // profile editor / connections); ShortcutsView is
                // iOS-only (concord:// URL actions); the MITM
                // capture list upstream lives in the
                // Connections/Requests HTTP segment (same mitm.query
                // feed as MitmCaptureListView).
                UpstreamCardSection(header: "更多工具") {
                    NavigationLink {
                        RulesView()
                    } label: {
                        UpstreamNavRowContent(icon: "list.bullet.rectangle", title: "规则")
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                    UpstreamDivider()
                    NavigationLink {
                        ShortcutsView()
                    } label: {
                        UpstreamNavRowContent(icon: "bolt", title: "快捷指令")
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                    UpstreamDivider()
                    NavigationLink {
                        MitmCaptureListView()
                    } label: {
                        UpstreamNavRowContent(icon: "eye", title: "MITM 拦截记录")
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .background(ConcordTheme.pageBackground)
        .tint(ConcordTheme.accent)
        .upstreamNavBar(title: "title.settings".l10n)
        .concordNavBarBackground()
        .onChange(of: settingsStore.mode) { _, _ in settingsStore.save() }
        .onChange(of: settingsStore.logLevel) { _, _ in settingsStore.save() }
        .onChange(of: settingsStore.allowLan) { _, _ in
            settingsStore.save()
            Task { await settingsStore.applyGeneralToCore() }
        }
        .onChange(of: settingsStore.externalControllerCors) { _, _ in
            settingsStore.save()
            Task { await settingsStore.applyGeneralToCore() }
        }
        .onChange(of: settingsStore.ipv6) { _, _ in
            settingsStore.save()
            Task { await settingsStore.applyGeneralToCore() }
        }
        .onChange(of: settingsStore.tunEnabled) { _, _ in settingsStore.save() }
        .onChange(of: settingsStore.autoRun) { _, _ in settingsStore.save() }
        .onChange(of: settingsStore.autoCloseConnections) { _, value in
            profileStore.autoCloseConnections = value
            settingsStore.save()
        }
        .onChange(of: settingsStore.checkCertificate) { _, value in
            profileStore.checkCertificate = value
            settingsStore.save()
        }
        .onChange(of: settingsStore.autoCheckUpdate) { _, _ in settingsStore.save() }
        .onChange(of: settingsStore.openLogs) { _, _ in settingsStore.save() }
        // v0.2.219 (live-apply): upstream patches the running core
        // the moment a general-page value changes; these fields
        // previously only saved (autosave) and waited for the next
        // VPN start. applyGeneralToCore no-ops while the tunnel is
        // off / in sample mode. Not listed here on purpose:
        // delayTestTimeout (live-read per test), onlyStatisticsProxy
        // (traffic.json is file-watched), keep-alive idle/interval
        // (steppers — a reload per tap would spam; they apply at
        // the next start / next apply, like before).
        .onChange(of: settingsStore.authEnabled) { _, _ in Task { await settingsStore.applyGeneralToCore() } }
        .onChange(of: settingsStore.appendSystemDns) { _, _ in Task { await settingsStore.applyGeneralToCore() } }
        .onChange(of: settingsStore.findProcessModeSetting) { _, _ in Task { await settingsStore.applyGeneralToCore() } }
        .onChange(of: settingsStore.disableKeepAlive) { _, _ in Task { await settingsStore.applyGeneralToCore() } }
        .onAppear { hostsSummaryCache = Self.readHostsSummary() }
        .sheet(isPresented: $showPortForm) {
            PortFormSheet(
                mixedPort: $settingsStore.mixedPort,
                socksPort: $settingsStore.socksPort,
                httpPort: $httpPort,
                redirPort: $redirPort,
                tproxyPort: $tproxyPort,
                onSave: {
                    settingsStore.save()
                    // v0.2.219: live-apply — the overlay ports take
                    // effect on the next config re-apply, so apply
                    // now instead of waiting for the next VPN start.
                    Task { await settingsStore.applyGeneralToCore() }
                }
            )
        }
    }

    /// One pack-info value row inside the 图标源 card: 17pt title,
    /// 11pt semibold grey trailing value.
    private func iconPackValueRow(title: String, value: String) -> some View {
        HStack(spacing: 16) {
            Text(title)
                .font(.body)
                .foregroundStyle(Color(.label))
            Spacer()
            Text(value)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}

// MARK: - Port form sheet (FlClash: general/port_form.dart:26-76)
//
// Upstream presentation: one 端口 row (subtitle = mixed-port
// number) opening a form sheet with the same fields
// (mixed / HTTP / SOCKS / redir — tproxy is linux/android-only,
// port_form.dart:135-138, so iOS hides it), validation
// (port_form.dart:118-152: mixed required 1024–49151, the others
// allow 0 = disabled, no two enabled ports may share a value)
// and a reset (mixed 7890, the rest 0) behind a confirm dialog
// that applies and pops (port_form.dart:100-118). B-08: the
// title lives in the nav bar and ✓ saves from the toolbar
// (FormPage); the old bottom 重置/取消/保存 row is gone.

private struct PortFormSheet: View {
    @Binding var mixedPort: Int
    @Binding var socksPort: Int
    @Binding var httpPort: Int
    @Binding var redirPort: Int
    @Binding var tproxyPort: Int
    var onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mixedText: String
    @State private var httpText: String
    @State private var socksText: String
    @State private var redirText: String
    @State private var tproxyText: String
    @State private var showResetConfirm = false

    init(mixedPort: Binding<Int>, socksPort: Binding<Int>, httpPort: Binding<Int>, redirPort: Binding<Int>, tproxyPort: Binding<Int>, onSave: @escaping () -> Void) {
        _mixedPort = mixedPort
        _socksPort = socksPort
        _httpPort = httpPort
        _redirPort = redirPort
        _tproxyPort = tproxyPort
        self.onSave = onSave
        _mixedText = State(initialValue: "\(mixedPort.wrappedValue)")
        _httpText = State(initialValue: "\(httpPort.wrappedValue)")
        _socksText = State(initialValue: "\(socksPort.wrappedValue)")
        _redirText = State(initialValue: "\(redirPort.wrappedValue)")
        _tproxyText = State(initialValue: "\(tproxyPort.wrappedValue)")
    }

    /// Upstream field order: mixed, HTTP, SOCKS, redir.
    /// B-09: tproxy is linux/android-only (port_form.dart:135-138)
    /// — no field, no validation; the stored value is carried
    /// through untouched on save/reset.
    private var fieldTexts: [String] { [mixedText, httpText, socksText, redirText] }
    private var fieldLabels: [String] { ["settings.port.mixed".l10n, "HTTP", "SOCKS", "redir"] }
    private var fieldAllowDisabled: [Bool] { [false, true, true, true] }

    private func fieldIssue(text: String, label: String, allowDisabled: Bool) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let value = Int(trimmed) else { return "\(label)请输入数字" }
        if value == 0 {
            return allowDisabled ? nil : "settings.ports.mixedRequired".l10n
        }
        if value < 1024 || value > 49151 {
            return "\(label)\("settings.ports.rangeError".l10n)"
        }
        return nil
    }

    /// First validation problem across the five fields, or nil.
    private var issue: String? {
        var seen: [Int: String] = [:]
        for index in fieldTexts.indices {
            if let problem = fieldIssue(text: fieldTexts[index], label: fieldLabels[index], allowDisabled: fieldAllowDisabled[index]) {
                return problem
            }
            let value = Int(fieldTexts[index].trimmingCharacters(in: .whitespaces)) ?? 0
            if value != 0 {
                if let other = seen[value] {
                    return "\(fieldLabels[index])\("settings.ports.conflictWith".l10n)\(other)\("settings.ports.conflictSuffix".l10n)"
                }
                seen[value] = fieldLabels[index]
            }
        }
        return nil
    }

    /// Commits the four visible fields (plus the untouched
    /// tproxy value) and persists. Shared by the toolbar ✓ and
    /// the reset-confirm path.
    private func commit() {
        mixedPort = Int(mixedText.trimmingCharacters(in: .whitespaces)) ?? mixedPort
        httpPort = Int(httpText.trimmingCharacters(in: .whitespaces)) ?? httpPort
        socksPort = Int(socksText.trimmingCharacters(in: .whitespaces)) ?? socksPort
        redirPort = Int(redirText.trimmingCharacters(in: .whitespaces)) ?? redirPort
        tproxyPort = Int(tproxyText.trimmingCharacters(in: .whitespaces)) ?? tproxyPort
        onSave()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        UpstreamCardSection(header: nil) {
                            portField(label: fieldLabels[0], text: $mixedText)
                            UpstreamDivider(leading: 16)
                            portField(label: fieldLabels[1], text: $httpText)
                            UpstreamDivider(leading: 16)
                            portField(label: fieldLabels[2], text: $socksText)
                            UpstreamDivider(leading: 16)
                            portField(label: fieldLabels[3], text: $redirText)
                        }
                        if let issue {
                            Text(issue)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .padding(.horizontal, 16)
                        }
                        Text("端口 0 表示停用；启用的端口须在 1024–49151 之间且互不冲突。HTTP / redir 在 iOS 上一般用不到，FlClash 仍在 iOS 上提供这两项，这里同样提供。改动在下次启动 VPN 时生效；切换出站模式时也会立即应用。")
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            .padding(.horizontal, 16)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        UpstreamCardSection(header: nil) {
                            Button("重置为默认值") {
                                showResetConfirm = true
                            }
                            .font(.body)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                            // v0.2.219 (P4 F): upstream port_form.dart
                            // is FormRow(title: reset, onPressed:) —
                            // a tappable row, i.e. Ink.
                            .buttonStyle(UpstreamInkButtonStyle())
                        }
                        Text("重置后恢复为混合端口 7890，其余端口停用。")
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            .padding(.horizontal, 16)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 16)
            }
            .background(ConcordTheme.pageBackground)
            .navigationTitle("端口")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        // v0.2.219 (P4 F): toolbar text button — Tint.
                        .buttonStyle(UpstreamTintButtonStyle())
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        commit()
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 16))
                            .foregroundStyle(Color(.label))
                            .frame(width: 44, height: 44)
                            .accessibilityLabel("保存")
                    }
                    .buttonStyle(UpstreamTintButtonStyle())
                    .disabled(issue != nil)
                }
            }
            .alert("重置端口？", isPresented: $showResetConfirm) {
                Button("重置", role: .destructive) {
                    mixedText = "7890"
                    httpText = "0"
                    socksText = "0"
                    redirText = "0"
                    tproxyText = "0"
                    commit()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("恢复为混合端口 7890，其余端口停用。")
            }
        }
        .presentationDetents([.medium])
    }

    private func portField(label: String, text: Binding<String>) -> some View {
        HStack(spacing: 16) {
            Text(label)
                .font(.body)
                .foregroundStyle(Color(.label))
            Spacer()
            TextField("0", text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .font(.body)
                .frame(width: 100)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}

// MARK: - Providers (FlClash: providers view, lib/views/config/providers.dart)
//
// v0.2.159: title 规则集 (upstream ruleProviders, l10n_zh:963);
// rows per upstream providers.dart:329-348 — label + behavior chip,
// subtitle 远程/本地, trailing last-update time. The long dynamic
// list keeps its List structure (tap → edit/preview, long-press
// menu, import/sideload sections); only rows/fonts/nav-bar change. Import + sideload stay
// on the page (upstream: add menu; ours keeps the sections — the
// paste box is the nearest equivalent of blank-create, and moving
// them would orphan the sideload flow).

struct ProvidersView: View {
    @EnvironmentObject private var ruleStore: RuleStore
    @EnvironmentObject private var client: ConcordClient
    @EnvironmentObject private var profileStore: ProfileStore
    /// The shared ClashProvider records store (v0.2.157): the
    /// scheduled auto-update runs on this instance (ContentView
    /// timer) and its lastAutoUpdateError is shown below.
    @EnvironmentObject private var clashProviderStore: ClashProviderStore
    /// Custom subscriptions, loaded once — the delete swipe
    /// action maps a confined-path row back to its owning
    /// definition (v0.2.152).
    @StateObject private var customStore = CustomSubscriptionStore()
    /// A confined rule provider awaiting delete confirm.
    @State private var pendingRuleProviderDelete: PendingRuleProviderDelete?
    @State private var showRuleProviderDeleteAlert = false

    /// A confined rule provider awaiting delete confirm (v0.2.152).
    private struct PendingRuleProviderDelete {
        var sub: CustomSubscription
        var provider: CustomProvider
    }
    @State private var sideLoadName = ""
    @State private var sideLoadText = ""
    @State private var editingProvider: ConcordProviderInfo?
    /// Provider-detail page push (upstream providers.dart:226-250
    /// pushes an EditorPage — no detail sheet). Local state, NOT
    /// the shared ruleStore.providerDetail: opening Edit Provider
    /// makes EditProviderView.task load the detail into the store,
    /// which used to trip the old detail sheet while the edit
    /// sheet was open (P2 cross-trigger). A Bool + stored value,
    /// not navigationDestination(item:): ConcordProviderInfo is
    /// not Hashable (and its model file is outside this change).
    @State private var detailProvider: ConcordProviderInfo?
    @State private var showDetailPage = false
    /// Import from URL (FlClash providers.dart _handleImportFromUrl):
    /// one URL per line; the provider name comes from the URL file
    /// stem and is deduplicated against the existing names.
    @State private var importURLs = ""

    var body: some View {
        List {
            if client.mode == .sample {
                HStack {
                    SampleDataBadge()
                    Text("providers.sampleNotice".l10n)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }
            // v0.2.141 (C20-c1): this page is rule providers only
            // (upstream Advanced → 提供方, advanced.dart). Proxy
            // providers live in the profile-detail sheet
            // (dashboard profile card → ProfileDetailSheet).
            // B-14 (providers.dart:226-280): tap opens the editor
            // (editable) or the preview (otherwise); all row
            // actions live in the long-press menu — 编辑 (editable
            // only) / 预览 (non-text only) / 同步 (remote only) /
            // 选项 / 删除 (owned only). No swipe actions.
            ForEach(ruleStore.ruleProviders) { provider in
                Button {
                    openProvider(provider)
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(provider.name)
                                    .font(.body)
                                    .foregroundStyle(Color(.label))
                                    .lineLimit(1)
                                if let behavior = provider.behavior {
                                    Text(behavior)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color(.systemGray5), in: Capsule())
                                }
                            }
                            Text(provider.vehicleType.lowercased() == "http" ? "common.remote".l10n : "common.local".l10n)
                                .font(.subheadline)
                                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        }
                        Spacer()
                        if let updated = provider.updatedAt {
                            Text(Date(timeIntervalSince1970: TimeInterval(updated)).formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        }
                    }
                }
                // P2-5 (v0.2.218): a provider row is Ink, not Tint.
                .buttonStyle(UpstreamInkButtonStyle())
                .contextMenu {
                    providerMenu(provider)
                }
            }
            Section("providers.section.importLink".l10n) {
                TextEditor(text: $importURLs)
                    .frame(minHeight: 60)
                    .font(.system(.caption, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(ConcordTheme.softFill, in: RoundedRectangle(cornerRadius: 12))
                Button("common.import".l10n) {
                    Task { await importProvidersFromURLs() }
                }
                // v0.2.219 (P4 F): a List section row — Ink.
                .buttonStyle(UpstreamInkButtonStyle())
                .disabled(importURLs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Text("每行一个链接；下载到的内容按链接文件名作为提供方名称（重名时自动加后缀），通过 provider.sideLoad 存到核心。只下载文本内容，失败的链接会汇总在下面。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("providers.section.sideload".l10n) {
                TextField("providers.sideload.namePlaceholder".l10n, text: $sideLoadName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextEditor(text: $sideLoadText)
                    .frame(minHeight: 100)
                    .font(.system(.caption, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(ConcordTheme.softFill, in: RoundedRectangle(cornerRadius: 12))
                Button("providers.sideload.load".l10n) {
                    Task { await ruleStore.sideLoadProvider(name: sideLoadName, data: sideLoadText) }
                }
                // v0.2.219 (P4 F): a List section row — Ink.
                .buttonStyle(UpstreamInkButtonStyle())
                .disabled(sideLoadName.trimmingCharacters(in: .whitespaces).isEmpty || sideLoadText.isEmpty)
                // FlClash providers.dart _handleImportFromFile: pick
                // a file, read its bytes, side-load under the file
                // stem. Same core method as the paste box above.
                Button("providers.importFile".l10n) {
                    FileImportPresenter.shared.present { url in
                        handleProviderPickedFile(.success([url]))
                    }
                }
                // v0.2.219 (P4 F): a List section row — Ink.
                .buttonStyle(UpstreamInkButtonStyle())
                Text("把提供方文件内容（YAML / MRS / 文本）直接贴进来，核心会把它存到该名称下。只处理本地内容，不联网拉取；从文件导入时名称取文件主名。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let message = ruleStore.providerActionMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            if let error = ruleStore.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .listRowBackground(Color.clear)
            }
            // v0.2.157: scheduled provider auto-update failures
            // (same summary shape as the profile auto-update —
            // "自动更新失败（N 个）：…" — cleared on a clean run).
            if let error = clashProviderStore.lastAutoUpdateError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .listRowBackground(Color.clear)
            }
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.top, 16)
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        .listStyle(.insetGrouped)
        .upstreamNavBar(title: "规则集")
        .concordNavBarBackground()
        .toolbar {
            // B-11 (providers.dart:390-420): upstream's toolbar has
            // a single bare addCircle; there is no refresh button
            // (pull-to-refresh below covers refresh).
            // v0.2.198: tonal pill via tonal: true (painted
            // inside the label — a background on the Menu
            // container does not render in a toolbar).
            // User request, IMG_1509.
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButtonMenu(systemName: "plus", label: "添加", tonal: true) {
                    // B-12 (providers.dart:390-420): the three menu
                    // items are always enabled upstream. The icons
                    // were already present (Label glyphs); the
                    // gates on the inline import/sideload fields
                    // are removed. "新建" still saves through the
                    // inline sideload fields — pushing a blank
                    // editor needs new plumbing (EditProviderView
                    // requires a ConcordProviderInfo; no blank
                    // provider exists), so it is NOT done here:
                    // with empty fields it now explains that
                    // instead of being disabled (see impl-B1.md).
                    Button {
                        if sideLoadName.trimmingCharacters(in: .whitespaces).isEmpty || sideLoadText.isEmpty {
                            ruleStore.providerActionMessage = "请先在下方「侧载」区填写名称和内容，再点「新建」保存为提供方。"
                            return
                        }
                        Task { await ruleStore.sideLoadProvider(name: sideLoadName, data: sideLoadText) }
                    } label: {
                        Label("新建", systemImage: "plus")
                    }
                    Button {
                        Task { await importProvidersFromURLs() }
                    } label: {
                        Label("从链接导入", systemImage: "link")
                    }
                    Button {
                        FileImportPresenter.shared.present { url in
                            handleProviderPickedFile(.success([url]))
                        }
                    } label: {
                        Label("从文件导入", systemImage: "doc.badge.plus")
                    }
                }
            }
        }
        .refreshable { await ruleStore.refresh() }
        // v0.2.152: referenced-provider delete confirm (see
        // requestDeleteRuleProvider) — the message names the
        // RULE-SET rules stripped along with the provider.
        .alert("删除提供方？", isPresented: $showRuleProviderDeleteAlert) {
            Button("common.delete".l10n, role: .destructive) {
                if let pending = pendingRuleProviderDelete {
                    deleteRuleProvider(sub: pending.sub, provider: pending.provider)
                }
                pendingRuleProviderDelete = nil
            }
            Button("取消", role: .cancel) { pendingRuleProviderDelete = nil }
        } message: {
            if let pending = pendingRuleProviderDelete {
                let users = ruleProviderDeleteUsers(sub: pending.sub, name: pending.provider.name)
                Text(users.isEmpty ? "删除后，提供方将从配置中移除。" : users.map { "「\(pending.provider.name)」正被\($0)使用" }.joined(separator: "\n") + "\n删除后，这些引用会一并移除。")
            } else {
                Text("")
            }
        }
        // v0.2.186: the provider file is picked through
        // FileImportPresenter (v0.2.177) — SwiftUI's .fileImporter
        // orphans its coordinator here, so the pick never fires.
        // handleProviderPickedFile is unchanged, see below.
        // Provider detail is a pushed page (upstream EditorPage),
        // not a sheet — and nothing here observes the shared
        // ruleStore.providerDetail any more, so EditProviderView's
        // own detail load can no longer trip a detail sheet.
        .navigationDestination(isPresented: $showDetailPage) {
            if let detail = detailProvider {
                ProviderDetailView(provider: detail)
                    .concordNavBarBackground()
            }
        }
        .sheet(item: $editingProvider) { provider in
            EditProviderView(provider: provider)
        }
    }

    // MARK: - B-14 row actions (providers.dart:226-280)

    /// Upstream `_isEditable`: not remote and text content.
    /// ConcordProviderInfo has no isRemote/isTextContent flags;
    /// remote is vehicleType http, and binary (mrs) content is
    /// the only non-text format the core reports — an
    /// approximation, noted here rather than hidden.
    private func isProviderEditable(_ provider: ConcordProviderInfo) -> Bool {
        provider.vehicleType.lowercased() != "http"
            && provider.format?.lowercased() != "mrs"
    }

    private func isProviderText(_ provider: ConcordProviderInfo) -> Bool {
        provider.format?.lowercased() != "mrs"
    }

    /// Tap: editor when editable, preview otherwise
    /// (providers.dart:226-250, 300-320).
    private func openProvider(_ provider: ConcordProviderInfo) {
        if isProviderEditable(provider) {
            editingProvider = provider
        } else {
            openProviderPreview(provider)
        }
    }

    /// Preview = the existing detail page push (ProviderDetailView).
    private func openProviderPreview(_ provider: ConcordProviderInfo) {
        Task {
            await ruleStore.loadProviderDetail(provider)
            if let detail = ruleStore.providerDetail {
                detailProvider = detail
                ruleStore.providerDetail = nil
                showDetailPage = true
            }
        }
    }

    private func syncProvider(_ provider: ConcordProviderInfo) {
        Task {
            do {
                try await client.providerUpdate(name: provider.name)
                await ruleStore.refresh()
            } catch {
                ruleStore.lastError = error.localizedDescription
            }
        }
    }

    /// Long-press menu (providers.dart:273-320): 编辑 (editable
    /// only) / 预览 (non-text only) / 同步 (remote only) / 选项 /
    /// 删除 (owned only). 选项 opens EditProviderView — our
    /// provider form (name / link / rename), the equivalent of
    /// upstream's _ProviderForm options sheet.
    @ViewBuilder
    private func providerMenu(_ provider: ConcordProviderInfo) -> some View {
        if isProviderEditable(provider) {
            Button {
                editingProvider = provider
            } label: {
                Label("common.edit".l10n, systemImage: "square.and.pencil")
            }
        }
        if !isProviderText(provider) {
            Button {
                openProviderPreview(provider)
            } label: {
                Label("预览", systemImage: "eye")
            }
        }
        if provider.vehicleType.lowercased() == "http" {
            Button {
                syncProvider(provider)
            } label: {
                Label("common.update".l10n, systemImage: "arrow.clockwise")
            }
        }
        Button {
            editingProvider = provider
        } label: {
            Label("选项", systemImage: "gearshape")
        }
        // v0.2.152 (C20-b3): delete, only for rows this app owns —
        // a rule provider baked from a custom subscription via a
        // confined file (path <home>/providers/<subID>/rules/
        // <token>). All other rows are profile-defined / http-cache
        // providers with no delete here.
        if let owned = CustomSubscriptionStore.ownerOfConfinedRuleProvider(path: provider.path, in: customStore.subscriptions) {
            Button(role: .destructive) {
                requestDeleteRuleProvider(sub: owned.sub, provider: owned.provider)
            } label: {
                Label("common.delete".l10n, systemImage: "trash")
            }
        }
    }

    /// Provider file import (v0.2.186): the old .fileImporter
    /// handler, unchanged — only the delivery changed (see the
    /// FileImportPresenter calls at the two trigger buttons).
    private func handleProviderPickedFile(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), !data.isEmpty else {
                ruleStore.lastError = "providers.import.readFailed".l10n
                return
            }
            let name = uniqueProviderName(url.deletingPathExtension().lastPathComponent)
            Task { await ruleStore.sideLoadProvider(name: name, data: String(decoding: data, as: UTF8.self)) }
        case .failure(let error):
            ruleStore.lastError = "\("providers.import.pickFileFailed".l10n)\(error.localizedDescription)"
        }
    }

    /// A provider name not already in the list (FlClash's
    /// _uniqueLabel): the base name, or base-2, base-3, …
    private func uniqueProviderName(_ base: String) -> String {
        let clean = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = clean.isEmpty ? "provider" : clean
        let existing = Set(ruleStore.providers.map(\.name))
        guard existing.contains(stem) else { return stem }
        var index = 2
        while existing.contains("\(stem)-\(index)") { index += 1 }
        return "\(stem)-\(index)"
    }

    /// Downloads each URL (one per line) and side-loads its content
    /// under the URL file stem (FlClash providers.dart
    /// _handleImportFromUrl). Non-2xx and HTML error pages are
    /// reported as failures instead of being stored as providers;
    /// one summary message covers the whole batch.
    private func importProvidersFromURLs() async {
        let lines = importURLs.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else {
            ruleStore.providerActionMessage = "providers.import.enterLinksFirst".l10n
            return
        }
        var imported: [String] = []
        var failures: [String] = []
        for raw in lines {
            guard let url = URL(string: raw),
                  url.scheme?.hasPrefix("http") == true, url.host != nil else {
                failures.append(raw)
                continue
            }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode), !data.isEmpty else {
                    failures.append(raw)
                    continue
                }
                if let contentType = http.value(forHTTPHeaderField: "Content-Type"),
                   contentType.lowercased().contains("text/html") {
                    failures.append(raw)
                    continue
                }
                let name = uniqueProviderName(url.deletingPathExtension().lastPathComponent)
                try await client.providerSideLoad(name: name, data: String(decoding: data, as: UTF8.self))
                imported.append(name)
            } catch {
                failures.append(raw)
            }
        }
        await ruleStore.refresh()
        if failures.isEmpty {
            ruleStore.providerActionMessage = "\("providers.import.imported".l10n)\(imported.joined(separator: "common.listSeparator".l10n))"
        } else if imported.isEmpty {
            ruleStore.lastError = "\("providers.import.failed".l10n)\(failures.joined(separator: "common.listSeparator".l10n))"
        } else {
            ruleStore.providerActionMessage = "\("providers.import.imported".l10n)\(imported.joined(separator: "common.listSeparator".l10n))\("providers.import.failedSuffix".l10n)\(failures.joined(separator: "common.listSeparator".l10n))"
        }
    }

    // MARK: - Confined rule-provider delete (v0.2.152, C20-b3)

    /// RULE-SET rules naming a rule provider inside its owning
    /// subscription (groups never use rule providers).
    private func ruleProviderDeleteUsers(sub: CustomSubscription, name: String) -> [String] {
        var users = sub.rules.filter { $0.type == "RULE-SET" && $0.content == name }.map { "规则「\($0.text)」" }
        // v0.2.157: the delete also strips the scoped DNS /
        // sniffer `rule-set:` references (see deleteRuleProvider),
        // so they count in the confirm too.
        users.append(contentsOf: CustomSubscriptionStore.ruleSetPolicyReferenceLabels(in: sub, name: name))
        return users
    }

    /// Delete swipe action: an unreferenced provider goes
    /// straight away; a referenced one asks first, because the
    /// delete also strips the RULE-SET rules naming it.
    private func requestDeleteRuleProvider(sub: CustomSubscription, provider: CustomProvider) {
        if ruleProviderDeleteUsers(sub: sub, name: provider.name).isEmpty {
            deleteRuleProvider(sub: sub, provider: provider)
        } else {
            pendingRuleProviderDelete = PendingRuleProviderDelete(sub: sub, provider: provider)
            showRuleProviderDeleteAlert = true
        }
    }

    /// Removes the definition + its RULE-SET rules, persists,
    /// then cleans up the map entry / confined file /
    /// ClashProvider record and re-applies the active profile
    /// when it bakes this subscription — the same path as the
    /// editor's saveDraft. The row is refreshed afterwards; a
    /// re-apply failure surfaces in ruleStore.lastError (only
    /// read when a re-apply actually ran — see
    /// reapplyActiveForSubscription) so the provider does not
    /// silently survive.
    private func deleteRuleProvider(sub: CustomSubscription, provider: CustomProvider) {
        var copy = sub
        copy.ruleProviders.removeAll { $0.name == provider.name }
        copy.rules.removeAll { $0.type == "RULE-SET" && $0.content == provider.name }
        // v0.2.157: strip the scoped DNS / sniffer `rule-set:`
        // references (the 152 gap). No same-named survivor can
        // exist here — removeAll above took every provider of
        // this name — so no twin guard is needed.
        CustomSubscriptionStore.stripRuleSetPolicyReferences(in: &copy, deletedName: provider.name)
        let store = CustomSubscriptionStore()
        store.update(copy)
        _ = CustomSubscriptionStore.cleanupDeletedProviders(old: sub, new: copy)
        customStore.load()
        Task {
            let reapplied = await profileStore.reapplyActiveForSubscription(id: sub.id)
            // Capture the re-apply failure BEFORE refresh():
            // refresh() clears lastError on success, which would
            // wipe the failure message (audit g). Restore it
            // afterwards, combined with a refresh failure when
            // both happened.
            let reapplyError = reapplied ? profileStore.lastError : nil
            await ruleStore.refresh()
            if let error = reapplyError {
                if let refreshError = ruleStore.lastError {
                    ruleStore.lastError = "删除「\(provider.name)」后重新应用配置失败：\(error)；刷新列表失败：\(refreshError)"
                } else {
                    ruleStore.lastError = "删除「\(provider.name)」后重新应用配置失败：\(error)"
                }
            }
        }
    }
}

// MARK: - Resources (FlClash: ResourcesView, lib/views/resources.dart)
//
// v0.2.159: upstream order — 自动更新 (+ 更新间隔 tap row) /
// Geo 资源 / 图标集 / 规则集 / 脚本 / MITM 模块; update-all is the
// toolbar sync icon (resources.dart:184-193), not a button; every
// row is title + last-update-or-未知 subtitle + size/count chip
// with a per-row menu (同步 / 编辑 URL / 复制链接,
// _ResourceItem). Removed: the 可更新 button section, the Geo file
// list + three Geo update buttons (now per-row menu sync), the
// inline Geo URL fields (now per-row 编辑 URL dialog), the builtin
// icon-set row ("默认" — upstream has none), the MITM 脚本
// total-count row (now one row per script), the 刷新 button section,
// and the toolbar Geo menu.

struct ResourcesView: View {
    @EnvironmentObject private var trafficStore: TrafficStore
    @EnvironmentObject private var ruleStore: RuleStore
    @EnvironmentObject private var mitmModuleStore: MitmModuleStore
    @EnvironmentObject private var client: ConcordClient
    @EnvironmentObject private var settingsStore: SettingsStore
    @ObservedObject private var iconSetStore = IconSetStore.shared
    /// Standalone MITM scripts (MitmScriptStore — ScriptsView owns
    /// its own instance the same way; this one only reads the
    /// registry + syncs remote scripts).
    @StateObject private var scriptStore = MitmScriptStore()
    @State private var geoFiles: [GeoFileInfo] = []
    /// Update-interval dialog draft (FlClash resources.dart
    /// _updateInterval: a free number input in hours, digits only,
    /// max 6 digits, must be > 0). Set from the stored hours when
    /// the dialog opens; the stored value updates on save.
    @State private var showIntervalDialog = false
    @State private var intervalDraft = ""
    @State private var geoIntervalIssue: String?
    /// Per-row Geo URL edit dialog (upstream UpdateGeoUrlFormDialog):
    /// which kind is being edited + its draft URL. Empty = core default.
    @State private var urlEditKind: GeoResourceKind?
    @State private var urlEditText = ""
    @State private var geoURLIssue: String?
    /// Per-item update state (FlClash ResourcesView): the names of
    /// the items currently updating, plus the update-all result.
    @State private var updatingItems: Set<String> = []
    @State private var isUpdatingAll = false
    @State private var updateAllMessage: String?
    // C3: default on, 24 h — upstream FlClash 1b2ea11 flipped the
    // geo auto-update default false -> true; an explicitly saved
    // false stays off (@AppStorage only supplies the default when
    // the key is absent). ContentView.swift:57 still declares
    // false for the same key — see the C3 report; it only gates
    // the redundant app-side manual loop, not the core's own
    // auto-update.
    @AppStorage("ConcordiOS.geoAutoUpdate") private var geoAutoUpdate = true
    @AppStorage("ConcordiOS.geoAutoUpdateHours") private var geoAutoUpdateHours = 24.0
    // Custom Geo download URLs (FlClash resources.dart:661
    // UpdateGeoUrlFormDialog, with its reset-to-default). Stored per
    // kind; the URLs ARE used since v0.2.119 —
    // SettingsStore.resolvedGeoURLs() feeds them as the `geox-url`
    // map into config apply and the live patch (C21-c2: the old
    // comment claiming they were recorded-but-unused was stale).
    @AppStorage("ConcordiOS.geoURL.MMDB") private var geoURLMMDB = ""
    @AppStorage("ConcordiOS.geoURL.ASN") private var geoURLASN = ""
    @AppStorage("ConcordiOS.geoURL.GEOSITE") private var geoURLGeosite = ""

    /// One Geo file found in the App Group container.
    struct GeoFileInfo: Identifiable {
        var id: String { name }
        let name: String
        let size: Int64
        let modified: Date?
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // 自动更新 (upstream: untitled first section) —
                // toggle + [if on] 更新间隔 row, subtitle "N 小时",
                // tap → number input dialog.
                VStack(alignment: .leading, spacing: 8) {
                    UpstreamCardSection(header: nil) {
                        UpstreamToggleRow(title: "resources.geo.autoUpdate".l10n, isOn: $geoAutoUpdate)
                            // C3: the toggle writes general-overlay.json
                            // (via settingsStore.save) so the tunnel core
                            // picks the change up at the next VPN start /
                            // live re-apply — the same pattern as the port
                            // steppers. Without this the file would keep
                            // the old value until an unrelated settings save.
                            .onChange(of: geoAutoUpdate) { _, _ in settingsStore.save() }
                        if geoAutoUpdate {
                            UpstreamDivider(leading: 16)
                            Button {
                                intervalDraft = "\(Int(geoAutoUpdateHours))"
                                showIntervalDialog = true
                            } label: {
                                // v0.2.219: upstream ListItem is
                                // title + subtitle only — no leading
                                // icon, no chevron (resources.dart
                                // _updateInterval row; reference
                                // 1000086799). ResourceMenuRow with
                                // showMenu false renders exactly
                                // that (title/subtitle, 16/10,
                                // minHeight 56).
                                ResourceMenuRow(
                                    title: "resources.geo.interval".l10n,
                                    subtitle: "\(Int(geoAutoUpdateHours)) \("resources.geo.hours".l10n)",
                                    showMenu: false
                                ) {
                                    EmptyView()
                                }
                            }
                            .buttonStyle(UpstreamInkButtonStyle())
                        }
                    }
                    // v0.2.219: upstream has no footnote under this
                    // card (resources.dart, reference 1000086799) —
                    // the explainer line is removed. The switch
                    // itself still drives the same setting.
                    if let geoIntervalIssue {
                        Text(geoIntervalIssue)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 16)
                    }
                    if let message = updateAllMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            .padding(.horizontal, 16)
                    }
                }

                // Geo 资源 (upstream _GeoResourceItem per GeoResource):
                // title = type name, subtitle = last-update or 未知,
                // trailing chip = file size, menu: 同步 / 编辑 URL /
                // 复制链接.
                VStack(alignment: .leading, spacing: 8) {
                    UpstreamCardSection(header: "resources.section.geo".l10n) {
                        ForEach(Array(GeoResourceKind.allCases.enumerated()), id: \.element) { index, kind in
                            if index > 0 { UpstreamDivider(leading: 16) }
                            geoRow(kind: kind)
                        }
                    }
                    // v0.2.219: upstream has no footnote under the
                    // Geo card either (resources.dart, reference
                    // 1000086799) — the explainer line is removed.
                    if let geoURLIssue {
                        Text(geoURLIssue)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 16)
                    }
                }

                // 图标集 (upstream _IconSetItem): imported sets only.
                // Remote sets get a sync menu; local (file-imported)
                // packs have no source URL and no update action.
                VStack(alignment: .leading, spacing: 8) {
                    // v0.2.219: upstream generateSliverSection
                    // returns an empty sliver for an empty list —
                    // the section (header included) is hidden, no
                    // "暂无" empty state (reference 1000086799
                    // shows only 自动更新 + Geo).
                    if !iconSetStore.importedPacks.isEmpty {
                        UpstreamCardSection(header: "resources.section.iconSets".l10n) {
                            ForEach(Array(iconSetStore.importedPacks.enumerated()), id: \.element.id) { index, pack in
                                if index > 0 { UpstreamDivider(leading: 16) }
                                ResourceMenuRow(
                                    title: pack.name,
                                    subtitle: updatedSubtitle(Int64(pack.lastUpdate.timeIntervalSince1970)),
                                    chip: String(format: "common.count.icons".l10n, "\(pack.icons.count)"),
                                    isUpdating: updatingItems.contains("iconset:\(pack.id)"),
                                    showMenu: pack.isRemote
                                ) {
                                    Button("同步") {
                                        Task {
                                            updatingItems.insert("iconset:\(pack.id)")
                                            await iconSetStore.syncPack(pack)
                                            updatingItems.remove("iconset:\(pack.id)")
                                        }
                                    }
                                    // P2-9 (v0.2.218): Tint (menu items;
                                    // the system menu ignores the style,
                                    // but the style is specified per audit).
                                    .buttonStyle(UpstreamTintButtonStyle())
                                    if !pack.url.isEmpty {
                                        Button("复制链接") {
                                            UIPasteboard.general.string = pack.url
                                        }
                                        .buttonStyle(UpstreamTintButtonStyle())
                                    }
                                }
                            }
                        }
                    }
                    if let message = iconSetStore.actionMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            .padding(.horizontal, 16)
                    }
                    if let error = iconSetStore.lastError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 16)
                    }
                }

                // 规则集 (upstream _RuleProviderItem): title, subtitle
                // = last-update or 未知, trailing chip = entry count,
                // menu: 同步.
                VStack(alignment: .leading, spacing: 8) {
                    // v0.2.219: empty section hidden, like upstream
                    // generateSliverSection (see iconSets above).
                    if !ruleStore.ruleProviders.isEmpty {
                        UpstreamCardSection(header: "规则集") {
                            ForEach(Array(ruleStore.ruleProviders.enumerated()), id: \.element.id) { index, provider in
                                if index > 0 { UpstreamDivider(leading: 16) }
                                ResourceMenuRow(
                                    title: provider.name,
                                    subtitle: updatedSubtitle(provider.updatedAt),
                                    chip: String(format: "common.count.entries".l10n, "\(provider.count)"),
                                    isUpdating: updatingItems.contains("provider:\(provider.name)")
                                ) {
                                    Button("同步") {
                                        Task {
                                            updatingItems.insert("provider:\(provider.name)")
                                            await updateProvider(provider)
                                            updatingItems.remove("provider:\(provider.name)")
                                        }
                                    }
                                    // P2-9 (v0.2.218): Tint (menu item).
                                    .buttonStyle(UpstreamTintButtonStyle())
                                }
                            }
                        }
                    }
                    if let message = ruleStore.providerActionMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            .padding(.horizontal, 16)
                    }
                    if let error = ruleStore.lastError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 16)
                    }
                }

                // 脚本 (upstream _ScriptItem): one row per script,
                // not a total-count row. Remote scripts get a sync
                // menu; local scripts are plain rows.
                VStack(alignment: .leading, spacing: 8) {
                    // v0.2.219: empty section hidden, like upstream
                    // generateSliverSection (see iconSets above).
                    if !scriptStore.scripts.isEmpty {
                        UpstreamCardSection(header: "脚本") {
                            ForEach(Array(scriptStore.scripts.enumerated()), id: \.element.id) { index, script in
                                if index > 0 { UpstreamDivider(leading: 16) }
                                ResourceMenuRow(
                                    title: script.label,
                                    subtitle: updatedSubtitle(Int64(script.lastUpdateTime.timeIntervalSince1970)),
                                    isUpdating: scriptStore.updatingIds.contains(script.id),
                                    showMenu: script.isRemote
                                ) {
                                    Button("同步") {
                                        Task { await scriptStore.update(script) }
                                    }
                                    // P2-9 (v0.2.218): Tint (menu items).
                                    .buttonStyle(UpstreamTintButtonStyle())
                                    if let url = script.url, !url.isEmpty {
                                        Button("复制链接") {
                                            UIPasteboard.general.string = url
                                        }
                                        .buttonStyle(UpstreamTintButtonStyle())
                                    }
                                }
                            }
                        }
                    }
                    if let error = scriptStore.lastError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 16)
                    }
                }

                // MITM 模块 (upstream _ModuleItem): title, subtitle =
                // last-update or 未知, menu: 同步 / 复制链接.
                VStack(alignment: .leading, spacing: 8) {
                    // v0.2.219: empty section hidden, like upstream
                    // generateSliverSection (see iconSets above).
                    if !mitmModuleStore.modules.isEmpty {
                        UpstreamCardSection(header: "resources.section.mitmModules".l10n) {
                            ForEach(Array(mitmModuleStore.modules.enumerated()), id: \.element.id) { index, module in
                                if index > 0 { UpstreamDivider(leading: 16) }
                                ResourceMenuRow(
                                    title: module.name,
                                    subtitle: updatedSubtitle(Int64(module.lastUpdateTime.timeIntervalSince1970)),
                                    isUpdating: updatingItems.contains("module:\(module.id)")
                                ) {
                                    Button("同步") {
                                        Task {
                                            updatingItems.insert("module:\(module.id)")
                                            await mitmModuleStore.update(module)
                                            updatingItems.remove("module:\(module.id)")
                                        }
                                    }
                                    // P2-9 (v0.2.218): Tint (menu items).
                                    .buttonStyle(UpstreamTintButtonStyle())
                                    if let url = module.url, !url.isEmpty {
                                        Button("复制链接") {
                                            UIPasteboard.general.string = url
                                        }
                                        .buttonStyle(UpstreamTintButtonStyle())
                                    }
                                }
                            }
                        }
                    }
                    if let error = mitmModuleStore.lastError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "tools.resources".l10n)
        .concordNavBarBackground()
        .toolbar {
            // Update-all is the app-bar sync icon upstream
            // (resources.dart:184-193), not a button on the page.
            ToolbarItem(placement: .topBarTrailing) {
                if isUpdatingAll {
                    // v0.2.192 (B-16): upstream spins the sync
                    // icon itself while updating — a bare spinner,
                    // no white circle (matches the bare sync
                    // button below).
                    ProgressView()
                        .frame(width: 44, height: 44)
                } else {
                    UpstreamBarButton(systemName: "arrow.clockwise", label: "全部更新") {
                        Task { await updateAllResources() }
                    }
                }
            }
        }
        .task {
            scanGeoFiles()
        }
        .alert("resources.geo.interval".l10n, isPresented: $showIntervalDialog) {
            TextField("24", text: $intervalDraft)
                .keyboardType(.numberPad)
            Button("保存") { saveInterval() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("更新间隔（小时），须大于 0。")
        }
        .alert("编辑下载地址", isPresented: Binding(
            get: { urlEditKind != nil },
            set: { if !$0 { urlEditKind = nil } }
        )) {
            TextField("https://…", text: $urlEditText)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("保存") { saveGeoURL() }
            Button("恢复默认") {
                if let kind = urlEditKind {
                    var binding = geoURLBinding(for: kind)
                    binding.wrappedValue = ""
                }
                geoURLIssue = nil
                urlEditKind = nil
            }
            Button("取消", role: .cancel) { urlEditKind = nil }
        } message: {
            Text("留空使用核心默认地址。")
        }
    }

    /// Upstream _ResourceItem subtitle (v0.2.219): RELATIVE
    /// last-update time — LastUpdateTimeText /
    /// getLastUpdateTimeDesc (刚刚 / N 分钟前 / N 小时前 /
    /// N 天前 / N 个月前 / N 年前), or 未知 when there is none
    /// (epoch ≤ 0 counts as none). The old absolute "更新于
    /// <date>" matched neither upstream nor the reference
    /// (10 小时前 / 1 天前 / 未知). Upstream re-ticks every
    /// minute; ours is computed per render (zh only — the
    /// l10n yearsAgo/monthsAgo strings are not wired here).
    private func updatedSubtitle(_ updatedAt: Int64?) -> String {
        guard let updatedAt, updatedAt > 0 else { return "common.unknown".l10n }
        let seconds = Int(Date().timeIntervalSince(Date(timeIntervalSince1970: TimeInterval(updatedAt))))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(seconds / 60) 分钟前" }
        if seconds < 86_400 { return "\(seconds / 3600) 小时前" }
        let days = seconds / 86_400
        if days < 30 { return "\(days) 天前" }
        if days < 365 { return "\(days / 30) 个月前" }
        return "\(days / 365) 年前"
    }

    /// Upstream TrafficShow (`'$value$unit'`, no space):
    /// `8.1MB`, `4.2MB` (reference) — ConcordFormat.bytes
    /// inserts a space (`8.1 MB`).
    private func noSpaceTraffic(_ value: Int64) -> String {
        let split = ConcordBytes.split(value)
        return "\(split.number)\(split.unit)"
    }

    /// The Geo file on disk for one kind, matched by filename
    /// heuristic (mihomo names: Country.mmdb / GeoIP.dat for MMDB,
    /// ASN.mmdb for ASN, geosite.dat for GeoSite). "ASN.mmdb"
    /// contains "mmdb" too, so the MMDB match excludes "asn".
    private func geoFile(for kind: GeoResourceKind) -> GeoFileInfo? {
        geoFiles.first { file in
            let lower = file.name.lowercased()
            switch kind {
            case .mmdb:
                return (lower.contains("mmdb") || lower.contains("geoip") || lower.contains("country")) && !lower.contains("asn")
            case .asn:
                return lower.contains("asn")
            case .geosite:
                return lower.contains("geosite")
            }
        }
    }

    private func geoURLBinding(for kind: GeoResourceKind) -> Binding<String> {
        switch kind {
        case .mmdb: return $geoURLMMDB
        case .asn: return $geoURLASN
        case .geosite: return $geoURLGeosite
        }
    }

    /// One Geo row: title = type name, subtitle = last-update or
    /// 未知, trailing chip = file size, menu: 同步 / 编辑 URL /
    /// 复制链接 (upstream _GeoResourceItem + _ResourceItem menu).
    private func geoRow(kind: GeoResourceKind) -> some View {
        let file = geoFile(for: kind)
        let url = geoURLBinding(for: kind).wrappedValue
        return ResourceMenuRow(
            title: kind.title,
            subtitle: updatedSubtitle(file?.modified.map { Int64($0.timeIntervalSince1970) }),
            chip: file.map { noSpaceTraffic($0.size) },
            isUpdating: updatingItems.contains("geo:\(kind.rawValue)")
        ) {
            Button("同步") {
                Task {
                    updatingItems.insert("geo:\(kind.rawValue)")
                    await ruleStore.geoUpdate(kind: kind.rawValue)
                    scanGeoFiles()
                    updatingItems.remove("geo:\(kind.rawValue)")
                }
            }
            // P2-9 (v0.2.218): Tint (menu items; the system menu
            // ignores the style, but the style is specified per audit).
            .buttonStyle(UpstreamTintButtonStyle())
            Button("编辑 URL") {
                urlEditText = url
                urlEditKind = kind
            }
            .buttonStyle(UpstreamTintButtonStyle())
            // B-18 (resources.dart:321-327): 复制链接 is offered
            // whenever the resource has a URL. A custom URL is
            // copied when set; otherwise the resolved core-default
            // URL (SettingsStore.resolvedGeoURLs) is copied — the
            // row always has an effective download URL.
            Button("复制链接") {
                UIPasteboard.general.string = url.isEmpty
                    ? (SettingsStore.resolvedGeoURLs()[kind.rawValue.lowercased()] ?? url)
                    : url
            }
            .buttonStyle(UpstreamTintButtonStyle())
        }
    }

    /// Interval dialog save (FlClash input_limits.dart
    /// geoUpdateInterval: digits only, max 6 chars, must be > 0).
    private func saveInterval() {
        let digits = intervalDraft.filter(\.isNumber)
        guard !digits.isEmpty, digits.count <= 6, let hours = Int(digits), hours > 0 else {
            geoIntervalIssue = "resources.geo.intervalInvalid".l10n
            return
        }
        geoAutoUpdateHours = Double(hours)
        geoIntervalIssue = nil
        settingsStore.save()
    }

    /// Geo URL dialog save (upstream UpdateGeoUrlFormDialog):
    /// empty = core default; otherwise must be an http(s) URL.
    private func saveGeoURL() {
        guard let kind = urlEditKind else { return }
        var binding = geoURLBinding(for: kind)
        let value = urlEditText.trimmingCharacters(in: .whitespaces)
        if value.isEmpty {
            binding.wrappedValue = ""
            geoURLIssue = nil
            urlEditKind = nil
            return
        }
        guard let parsed = URL(string: value),
              parsed.scheme?.hasPrefix("http") == true,
              parsed.host != nil else {
            geoURLIssue = "resources.geo.invalidUrl".l10n
            urlEditKind = nil
            return
        }
        binding.wrappedValue = value
        geoURLIssue = nil
        urlEditKind = nil
    }

    /// Updates one provider and refreshes the provider list so the
    /// new time/count show up (upstream proxies.dart updateProvider
    /// via RuleStore.updateProvider: a remote-backed rule set is
    /// re-downloaded + side-loaded, HTTP providers pull from their
    /// URL, File providers are re-read by the core, and with the
    /// VPN off the in-app core runs it. The direct
    /// client.providerUpdate call this replaced did none of that:
    /// a remote-backed rule set's 同步 only re-read its stale local
    /// file, and it failed outright with the VPN off).
    private func updateProvider(_ provider: ConcordProviderInfo) async {
        do {
            try await ruleStore.updateProviderThrowing(provider)
            await ruleStore.refresh()
        } catch {
            ruleStore.lastError = error.localizedDescription
        }
    }

    /// Updates every updatable resource, one after another, and
    /// reports how many failed instead of stopping at the first
    /// (upstream resources.dart ResourcesAction.updateAll: the
    /// three Geo files, remote icon sets, remote rule providers,
    /// scripts with a URL, remote MITM modules — failures
    /// collected, never aborting the rest. v0.2.219 wiring fix:
    /// this loop used to cover only providers + modules + Geo —
    /// icon sets and scripts were never updated by 全部更新 even
    /// though their rows each have a working 同步 menu — and the
    /// provider loop called client.providerUpdate directly,
    /// bypassing RuleStore (see updateProvider). Modules are
    /// remote-only here, like upstream; a local module has
    /// nothing to fetch).
    private func updateAllResources() async {
        isUpdatingAll = true
        defer { isUpdatingAll = false }
        var failures: [String] = []
        for provider in ruleStore.providers {
            do {
                try await ruleStore.updateProviderThrowing(provider)
            } catch {
                failures.append(provider.name)
            }
        }
        for pack in iconSetStore.importedPacks where pack.isRemote {
            let before = iconSetStore.lastError
            await iconSetStore.syncPack(pack)
            if iconSetStore.lastError != nil && iconSetStore.lastError != before {
                failures.append(pack.name)
            }
        }
        for script in scriptStore.scripts where script.isRemote {
            let before = scriptStore.lastError
            await scriptStore.update(script)
            if scriptStore.lastError != nil && scriptStore.lastError != before {
                failures.append(script.label)
            }
        }
        for module in mitmModuleStore.modules where module.isRemote {
            let before = mitmModuleStore.lastError
            await mitmModuleStore.update(module)
            if mitmModuleStore.lastError != nil && mitmModuleStore.lastError != before {
                failures.append(module.name)
            }
        }
        for kind in ["MMDB", "ASN", "GEOSITE"] {
            do {
                try await client.geoUpdate(kind: kind)
            } catch {
                failures.append("Geo \(kind)")
            }
        }
        await ruleStore.refresh()
        await trafficStore.refreshMemory()
        scanGeoFiles()
        updateAllMessage = failures.isEmpty
            ? "resources.updateAll.done".l10n
            : "\("resources.updateAll.donePrefix".l10n)\(failures.count) \("resources.updateAll.failedSuffix".l10n)\(failures.joined(separator: "common.listSeparator".l10n))"
    }

    /// Scan the App Group container root for Geo database files.
    /// The core's home is the container itself, so its MMDB / ASN /
    /// GeoSite files land here; the names are matched loosely
    /// because the core does not publish them through the API.
    private func scanGeoFiles() {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: ConfigStore.appGroupID),
              let names = try? FileManager.default.contentsOfDirectory(atPath: container.path) else {
            geoFiles = []
            return
        }
        geoFiles = names.compactMap { name in
            let lower = name.lowercased()
            guard lower.contains("mmdb") || lower.contains("geo") || lower.contains("asn")
                    || lower.contains("country") || lower.hasSuffix(".dat") else {
                return nil
            }
            let url = container.appendingPathComponent(name)
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
            let modified = attributes?[.modificationDate] as? Date
            return GeoFileInfo(name: name, size: size, modified: modified)
        }.sorted { $0.name < $1.name }
    }
}

/// One Geo resource kind (upstream GeoResource: MMDB / ASN / GEOSITE).
private enum GeoResourceKind: String, CaseIterable {
    case mmdb = "MMDB"
    case asn = "ASN"
    case geosite = "GEOSITE"

    var title: String {
        switch self {
        case .mmdb: return "GeoIP（MMDB）"
        case .asn: return "ASN"
        case .geosite: return "GeoSite"
        }
    }
}

/// One upstream resource row (FlClash resources.dart _ResourceItem):
/// 17pt title, 15pt grey last-update subtitle, trailing size/count
/// chip (or spinner while updating), per-row menu (同步 / 编辑 URL /
/// 复制链接). Local items pass showMenu: false and render plain.
private struct ResourceMenuRow<MenuContent: View>: View {
    let title: String
    let subtitle: String
    var chip: String? = nil
    var isUpdating: Bool = false
    var showMenu: Bool = true
    @ViewBuilder let menuContent: () -> MenuContent

    var body: some View {
        // B-17 (resources.dart:308-335): the row menu is long-press
        // only — no visible ⋯ button (P4). Local rows (showMenu
        // false) render plain with no menu at all.
        Group {
            if showMenu {
                rowContent
                    .contextMenu {
                        menuContent()
                    }
            } else {
                rowContent
            }
        }
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Color(.label))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
            Spacer()
            if isUpdating {
                ProgressView()
                    .controlSize(.small)
            } else if let chip {
                Text(chip)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(.systemGray5), in: Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}
