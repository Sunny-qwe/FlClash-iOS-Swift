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
/// v0.2.234: minHeight is 51 on the Resources page (the video
/// measures ~51dp for the 自动更新 row); 56 everywhere else.
struct UpstreamToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var minHeight: CGFloat = 56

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
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
    }
}

/// One 56pt upstream options row: 17pt title, optional 15pt grey
/// subtitle, menu Picker showing the current value.
/// v0.2.234 (press audit): the whole row is a Button with Ink
/// (revealDelay 150ms in lists, cornerRadius 24 for the card) —
/// the menu is still opened by the Picker inside; the Button's
/// action is intentionally empty (the OverrideView .options-row
/// pattern). Before, only the trailing Picker value was tappable.
struct UpstreamPickerRow<Value: Hashable, Options: View>: View {
    let title: String
    var subtitle: String? = nil
    @Binding var selection: Value
    @ViewBuilder let options: () -> Options

    var body: some View {
        Button {} label: {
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
        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
    }
}

/// One 56pt upstream stepper row: 17pt title, 15pt grey value
/// subtitle, − / + stepper.
/// v0.2.234 (press audit): the native Stepper's −/+ fire a haptic
/// on each tap (onIncrement/onDecrement); the control itself keeps
/// its system press highlight (a ButtonStyle cannot reach the
/// Stepper's internal buttons, so no Tint is applied).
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
            Stepper("", onIncrement: {
                if value + step <= range.upperBound {
                    value += step
                    UpstreamHaptics.tap()
                }
            }, onDecrement: {
                if value - step >= range.lowerBound {
                    value -= step
                    UpstreamHaptics.tap()
                }
            })
            .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}

// MARK: - Shared upstream atoms (v0.2.234)
// Defined here — not in DesignSystem.swift (coordinator-owned):
// the three-shape loading indicator, the centred InputDialog, the
// top error banner, the swell-only white-circle bar button and the
// icon-less nav row. Used by SettingsView, ResourcesView,
// HostsView, OnDemandView and UserAgentsView.

/// The three-shape loading indicator (upstream
/// ActivityIndicator.page): circle / gear / rounded square, each
/// jumping 30pt on a 1200ms loop, staggered 1/6, with a 44×6 bar
/// under each (primary 40%). The whole indicator scales in over
/// 240ms. Twin of ScriptsView's ScriptsLoadingIndicator (private
/// there); this one is shared by the Resources entry animation
/// and the Hosts quick editor.
struct ThreeShapeLoadingIndicator: View {
    @State private var bounce = false

    // v0.2.239 (R2): video-measured (reaudit-v3 frame_06) —
    // shapes ~28pt, gap ~14pt, total ~112pt, bar ~28×5, gap
    // shape→bar ~10pt. The old 40pt shapes / 52pt gaps made
    // it ~224pt wide, nearly twice the video. (Shared with
    // the Hosts page — same upstream component everywhere.)
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(0..<3) { index in
                VStack(spacing: 10) {
                    shape(for: index)
                        .offset(y: bounce ? -21 : 0)
                        .animation(
                            .timingCurve(0.3, 0, 0.3, 1, duration: 1.2).repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.2),
                            value: bounce
                        )
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(ConcordTheme.accent.opacity(0.4))
                        .frame(width: 28, height: 5)
                }
            }
        }
        .frame(width: 120, height: 80)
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
                .frame(width: 28, height: 28)
        case 1:
            Cookie12Shape()
                .fill(ConcordTheme.accent)
                .frame(width: 28, height: 28)
        default:
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(ConcordTheme.accent)
                .frame(width: 28, height: 28)
        }
    }
}

/// Centred input dialog (upstream dialogs.showCommonDialog →
/// InputDialog): a floating card over a dim scrim, title centred,
/// one filled field (optional suffix, optional label placeholder),
/// inline red error under the field, [取消 grey pill | 提交 blue
/// pill]. Submit is ALWAYS tappable; an invalid submit shows the
/// inline error and keeps the dialog open (upstream autovalidates
/// on user interaction). A scrim tap cancels. Present with
/// `.overlay { if shown { UpstreamInputDialog(...) } }` on the
/// page root (the AboutView update-dialog pattern).
struct UpstreamInputDialog: View {
    let title: String
    var fieldLabel: String? = nil
    var suffixText: String? = nil
    var keyboardType: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .never
    var maxLength: Int? = nil
    /// When non-nil, a small reset button is shown under the field.
    var resetTitle: String? = nil
    @Binding var text: String
    /// Inline error for the current text, or nil when valid.
    /// Called on submit and (after the first attempt) live.
    var validate: (String) -> String?
    /// Digits-only / length filtering, applied on every edit.
    var textFilter: ((String) -> String)? = nil
    var onReset: (() -> Void)? = nil
    var onSubmit: (String) -> Void
    var onCancel: () -> Void
    @State private var attempted = false
    @FocusState private var fieldFocused: Bool

    private var error: String? {
        attempted ? validate(text) : nil
    }

    private func submit() {
        attempted = true
        guard validate(text) == nil else { return }
        UpstreamHaptics.tap()
        onSubmit(text)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture {
                    UpstreamHaptics.tap()
                    onCancel()
                }
            VStack(spacing: 16) {
                Text(title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        TextField(fieldLabel ?? "", text: $text)
                            .keyboardType(keyboardType)
                            .textInputAutocapitalization(autocapitalization)
                            .autocorrectionDisabled()
                            .font(.body)
                            .focused($fieldFocused)
                            .onChange(of: text) { _, newValue in
                                var filtered = newValue
                                if let textFilter { filtered = textFilter(filtered) }
                                if let maxLength, filtered.count > maxLength {
                                    filtered = String(filtered.prefix(maxLength))
                                }
                                if filtered != newValue { text = filtered }
                            }
                            .onSubmit { submit() }
                        if let suffixText {
                            Text(suffixText)
                                .font(.body)
                                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 52)
                    .background(ConcordTheme.softFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    if let resetTitle {
                        HStack {
                            Spacer()
                            Button(resetTitle) {
                                UpstreamHaptics.tap()
                                onReset?()
                            }
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.accent)
                            .buttonStyle(UpstreamTintButtonStyle())
                        }
                    }
                }
                HStack(spacing: 12) {
                    Button("取消") {
                        UpstreamHaptics.tap()
                        onCancel()
                    }
                    .font(.body)
                    .foregroundStyle(Color(.label))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(ConcordTheme.softFill, in: Capsule())
                    .buttonStyle(UpstreamTintButtonStyle())
                    Button("提交") { submit() }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(ConcordTheme.accent, in: Capsule())
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
            .padding(20)
            .frame(maxWidth: 320)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(radius: 16)
            .padding(.horizontal, 32)
        }
        .onAppear { fieldFocused = true }
    }
}

/// Top error banner (upstream dialogs.showFailures → BannerHost,
/// error level): a pink bar with a ⚠ glyph, the message and an ×
/// to dismiss. Also the FormPage error banner in form sheets
/// (Port, Hosts entry form), where it has no × and clears itself
/// when the validation passes.
struct UpstreamErrorBanner: View {
    let message: String
    var onDismiss: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.red)
                .multilineTextAlignment(.leading)
            Spacer()
            if let onDismiss {
                Button {
                    UpstreamHaptics.tap()
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.red)
                }
                .buttonStyle(UpstreamTintButtonStyle())
                .accessibilityLabel("关闭")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// White-circle top-bar icon button with a SWELL-ONLY press
/// (upstream top-bar icon buttons are ElasticPress only — the
/// port form ✓ used Tint, which is reversed). NOT
/// UpstreamBarButton (SwellTint): G0-3 leaves the tint component
/// of top-bar buttons open, and this button is the one place the
/// press audit pins swell-only.
struct UpstreamWhiteCircleBarButton: View {
    let systemName: String
    let label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16))
                .foregroundStyle(Color(.label))
                .frame(width: 44, height: 44)
                .background(ConcordTheme.cardBackground, in: Circle())
                .accessibilityLabel(label)
        }
        .buttonStyle(UpstreamSwellButtonStyle())
    }
}

/// A nav row with NO leading icon (Android 常规 has none on any
/// row) and an optional trailing chevron. Layout otherwise
/// identical to UpstreamNavRowContent (16pt insets, 56pt min
/// height, title + optional subtitle/value).
struct GeneralNavRowContent: View {
    let title: String
    var subtitle: String? = nil
    var value: String? = nil
    var showChevron: Bool = true

    var body: some View {
        HStack(spacing: 16) {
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
            if let value {
                Text(value)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
            if showChevron {
                UpstreamChevron()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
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
    /// user has no hosts.json entries, else "N 项" (upstream
    /// itemsCount). Read from the shared hosts.json (same file
    /// HostsView edits).
    private static func readHostsSummary() -> String {
        guard let url = ConfigStore.sharedFileURL(name: ConfigStore.hostsFileName),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
            return "common.none".l10n
        }
        return json.isEmpty ? "common.none".l10n : "\(json.count) 项"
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

    /// B-02 (general.dart:119-186, same logic as
    /// GeneralAuthView): enabling auth with empty fields
    /// auto-generates a random 8-char account + 16-char
    /// password. Persists on every flip; the page's onChange
    /// watcher live-applies (applyGeneralToCore).
    private var authBinding: Binding<Bool> {
        Binding(
            get: { settingsStore.authEnabled },
            set: { newValue in
                settingsStore.authEnabled = newValue
                if newValue, settingsStore.authUsername.isEmpty {
                    settingsStore.authUsername = GeneralAuthView.randomSecret(length: 8)
                    settingsStore.authPassword = GeneralAuthView.randomSecret(length: 16)
                }
                settingsStore.save()
            }
        )
    }

    // 启动与后台 (upstream general.dart _startupItems):
    // 自动运行 + 按需运行。上游另三行 minimizeOnExit /
    // exclude(hidden) / showNotificationStopAction 是
    // Android/桌面专属，iOS 没有底层实现，v0.2.219
    // 用户决定：直接删掉，不留置灰摆设。
    private var startupSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpstreamCardSection(header: "settings.section.startup".l10n) {
                UpstreamToggleRow(title: "settings.autorun".l10n, isOn: $settingsStore.autoRun)
                UpstreamDivider(leading: 16)
                NavigationLink {
                    OnDemandView().modifier(FullScreenDragBack())
                } label: {
                    GeneralNavRowContent(title: "settings.ondemand".l10n)
                }
                .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
            }
            Text("自动运行会在打开应用时启动代理。")
                .font(.footnote)
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                .padding(.horizontal, 16)
        }
    }

    // 请求 (upstream _requestItems): 用户代理 + 校验 TLS
    // 证书. The 自动检查更新 toggle lived here until
    // v0.2.159 — upstream puts it in About → 更新
    // (about.dart:89-102); removed here, to be added
    // there by the About agent (AboutView has no 更新
    // section yet). Behaviour/default unchanged.
    private var requestSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpstreamCardSection(header: "请求") {
                NavigationLink {
                    UserAgentsView().modifier(FullScreenDragBack())
                } label: {
                    GeneralNavRowContent(
                        title: "settings.userAgent".l10n,
                        subtitle: settingsStore.globalUa.isEmpty ? "common.default".l10n : settingsStore.globalUa
                    )
                }
                .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
                UpstreamDivider(leading: 16)
                UpstreamToggleRow(title: "settings.checkCertificate".l10n, isOn: $settingsStore.checkCertificate)
            }
            Text("关闭证书校验后，订阅和备份可能遭中间人攻击。")
                .font(.footnote)
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                .padding(.horizontal, 16)
        }
    }

    // 入站 (upstream _inboundItems): 端口 row (subtitle
    // = mixed-port number, no chevron) → form sheet with the
    // same fields (general/port_form.dart:26-76);
    // 局域网代理; 外部控制器 toggle + 密钥行（仅开启
    // 时， plain text field upstream）+ CORS toggle（仅开启
    // 时，general.dart:303-321）inline; 认证 toggle +
    // 账号/密码 inline rows（仅开启时，general.dart:119-186 —
    // v0.2.234: the GeneralAuthView sub-page link is deleted,
    // the rows live here now; the store logic + randomSecret
    // stay in GeneralAuthView/SettingsStore).
    private var inboundSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpstreamCardSection(header: "settings.section.inbound".l10n) {
                Button { showPortForm = true } label: {
                    GeneralNavRowContent(title: "端口", subtitle: "\(settingsStore.mixedPort)", showChevron: false)
                }
                .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
                UpstreamDivider(leading: 16)
                UpstreamToggleRow(title: "settings.allowLan".l10n, isOn: $settingsStore.allowLan)
                UpstreamDivider(leading: 16)
                // B-02 (general.dart:303-321): the external
                // controller toggle lives inline on this
                // page upstream, with the secret row and
                // the CORS toggle only while it is on.
                // v0.2.234: label "开启外部控制器"→"外部控制器"
                // (upstream externalController).
                UpstreamToggleRow(title: "外部控制器", isOn: externalControllerBinding)
                if settingsStore.externalControllerEnabled {
                    UpstreamDivider(leading: 16)
                    HStack(spacing: 16) {
                        Text("外部控制器密钥")
                            .font(.body)
                            .foregroundStyle(Color(.label))
                        // Upstream ExternalControllerSecretItem is
                        // a plain ConfigTextItem, not obscured.
                        TextField("外部控制器密钥", text: $settingsStore.externalControllerSecret)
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
                    UpstreamToggleRow(title: "允许跨域访问", isOn: $settingsStore.externalControllerCors)
                }
                UpstreamDivider(leading: 16)
                // general.dart:119-186 AuthenticationItem:
                // enabling auth with empty fields auto-generates
                // a random 8-char account + 16-char password.
                UpstreamToggleRow(title: "settings.auth".l10n, isOn: authBinding)
                if settingsStore.authEnabled {
                    UpstreamDivider(leading: 16)
                    HStack(spacing: 16) {
                        Text("账号")
                            .font(.body)
                            .foregroundStyle(Color(.label))
                        TextField("账号", text: $settingsStore.authUsername)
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
                    HStack(spacing: 16) {
                        Text("密码")
                            .font(.body)
                            .foregroundStyle(Color(.label))
                        // Upstream AuthenticationPasswordItem is
                        // a plain ConfigTextItem, not obscured.
                        TextField("密码", text: $settingsStore.authPassword)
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
                }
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
    }

    // 出站 — KEPT functional (restyle only): upstream
    // has keep-alive in desktop-only outboundItems
    // (network.dart:396-425) and IPv6 in the
    // Android-only VpnSections, but the three
    // keep-alive keys + IPv6 are real core behaviour
    // with no other UI in our app, so they stay here.
    private var outboundSection: some View {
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
    private var connectionSection: some View {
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
                // Upstream _connectionItems (general.dart:330-352):
                // 始终查找进程 is a TOGGLE (on = always, off =
                // strict). A stored "off" reads as off → strict on
                // the next save; the core default is strict.
                UpstreamToggleRow(title: "始终查找进程", isOn: Binding(
                    get: { settingsStore.findProcessModeSetting == "always" },
                    set: { newValue in
                        settingsStore.findProcessModeSetting = newValue ? "always" : "strict"
                        settingsStore.save()
                    }
                ))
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
    }

    // 核心 (upstream OverrideSection, title
    // appLocalizations.core = '内核'; the old hardcoded
    // "核心" was wrong — use the l10n key).
    // v0.2.234: upstream is ONE card — _coreItems (Hosts,
    // 追加系统DNS) + the enabled override rows + the ⊕
    // 添加覆写项 row — with the generalOverrideDesc footer.
    // The separate "添加覆写项" nav row and the second
    // card (whose "暂无已启用的覆盖项" empty state was
    // misplaced from the standalone OverrideView pattern)
    // are deleted; the override rows embed via
    // OverrideSectionEditorCard(embedded:).
    private var coreSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpstreamCardSection(header: "settings.section.core".l10n) {
                NavigationLink {
                    HostsView().modifier(FullScreenDragBack())
                } label: {
                    GeneralNavRowContent(title: "Hosts", subtitle: hostsSummary)
                }
                .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
                UpstreamDivider(leading: 16)
                // FlClash general.dart:360 _coreItems:
                // appendSystemDns — append the system DNS
                // servers to dns.nameserver at config build
                // (task.dart:314). Wired in SettingsStore:
                // the servers are read from /etc/resolv.conf
                // and appended to dns.json's nameserver list.
                UpstreamToggleRow(title: "settings.appendSystemDns".l10n, isOn: $settingsStore.appendSystemDns)
                UpstreamDivider(leading: 16)
                OverrideSectionEditorCard(section: .general, scope: .constant(nil), embedded: true)
            }
            // v0.2.219: upstream override-section footer is
            // generalOverrideDesc (l10n_zh:2932). The old
            // 追加系统 DNS explainer is deleted — upstream
            // has no note for it on this page.
            Text("添加的项覆写所有配置的对应设置。")
                .font(.footnote)
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                .padding(.horizontal, 16)
        }
    }

    // 日志与诊断 (upstream _logItems): 日志捕获 only.
    // The 日志级别 picker lived here until v0.2.159 —
    // upstream sets the level in the Logs page menu
    // (logs.dart:76-100); LogsView already has that
    // submenu (Picker "日志等级" writing
    // SettingsStore.logLevel), so nothing else to move.
    // v0.2.219: the missing upstream footer logcatDesc
    // is added (was absent).
    private var logsSection: some View {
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
    }

    // 配置 — KEPT (restyle only): the only entry to the
    // global NTP / 嗅探 pages. Upstream has NTP/Sniffer
    // per-profile only, but our global pages are the
    // only UI for those settings.
    private var configSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpstreamCardSection(header: "settings.section.config".l10n) {
                NavigationLink {
                    NtpSettingsView().modifier(FullScreenDragBack())
                } label: {
                    GeneralNavRowContent(title: "NTP")
                }
                .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
                UpstreamDivider(leading: 16)
                NavigationLink {
                    SnifferSettingsView().modifier(FullScreenDragBack())
                } label: {
                    GeneralNavRowContent(title: "settings.sniff".l10n)
                }
                .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
            }
            Text("settings.sniff.hint".l10n)
                .font(.footnote)
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                .padding(.horizontal, 16)
        }
    }

    // 图标源 — KEPT (restyle only): NOT a duplicate of
    // Advanced → 图标集. Evidence: IconPackStore is the
    // single app-wide name→URL pack that ProxiesView /
    // Dashboard actually resolve group icons from
    // (IconPackStore.shared.iconURL); IconSetStore
    // manages multiple imported packs + a picker whose
    // selectedPack has no consumer outside IconSetsView.
    // Removing this section would orphan the live pack.
    private var iconSourceSection: some View {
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
    private var moreToolsSection: some View {
        UpstreamCardSection(header: "更多工具") {
            NavigationLink {
                RulesView().modifier(FullScreenDragBack())
            } label: {
                GeneralNavRowContent(title: "规则")
            }
            .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
            UpstreamDivider(leading: 16)
            NavigationLink {
                ShortcutsView().modifier(FullScreenDragBack())
            } label: {
                GeneralNavRowContent(title: "快捷指令")
            }
            .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
            UpstreamDivider(leading: 16)
            NavigationLink {
                MitmCaptureListView().modifier(FullScreenDragBack())
            } label: {
                GeneralNavRowContent(title: "MITM 拦截记录")
            }
            .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
        }
    }

    // v0.2.219 fixup 4: the body below used to hold all ten
    // sections inline; the compiler could not type-check
    // that one expression in reasonable time, so each
    // section is a separate computed property now.
    // v0.2.219 fixup 5: the ScrollView is its own property so
    // `body` is only this view + the modifier chain; the
    // section vars inside are AnyView-wrapped (see below).
    private var settingsScrollView: some View {
    ScrollView {
        // v0.2.234: outer group spacing 24→35 (Android 1:1).
        VStack(alignment: .leading, spacing: 35) {
            AnyView(startupSection)

            AnyView(requestSection)

            AnyView(inboundSection)

            AnyView(outboundSection)

            AnyView(connectionSection)

            AnyView(coreSection)

            AnyView(logsSection)

            AnyView(configSection)

            AnyView(iconSourceSection)

            AnyView(moreToolsSection)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }
    }

    private var settingsBodyBase: some View {
        // No NavigationStack here on purpose: this page is pushed
        // from the Tools tab, whose stack provides the navigation
        // bar.
        settingsScrollView
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .background(ConcordTheme.pageBackground)
        .tint(ConcordTheme.accent)
        .upstreamNavBar(title: "title.settings".l10n)
        .concordNavBarBackground()
    }

    private var settingsBodySaveWatchers1: some View {
        settingsBodyBase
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
    }

    private var settingsBodySaveWatchers2: some View {
        settingsBodySaveWatchers1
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
    }

    var body: some View {
        settingsBodySaveWatchers2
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
    /// Upstream labels (l10n_zh: mixedPort / port / socksPort /
    /// redirPort) — the old "混合" came from the wrong key.
    private var fieldLabels: [String] { ["混合端口", "端口", "Socks端口", "Redir端口"] }
    private var fieldAllowDisabled: [Bool] { [false, true, true, true] }

    /// One field's validation problem (upstream _PortFormState
    /// validatePort, port_form.dart:118-152) — the four texts:
    /// empty → "X不能为空", non-numeric → "X必须为数字", out of
    /// range → "X 必须在 1024 到 49151 之间", clash with another
    /// enabled port → "请输入不同的端口". A 0 mixed port is a
    /// range error (there is no separate mixed-required text).
    private func fieldIssue(index: Int) -> String? {
        let label = fieldLabels[index]
        let trimmed = fieldTexts[index].trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "\(label)不能为空" }
        guard let value = Int(trimmed) else { return "\(label)必须为数字" }
        if fieldAllowDisabled[index] && value == 0 { return nil }
        if value < 1024 || value > 49151 { return "\(label) 必须在 1024 到 49151 之间" }
        for other in fieldTexts.indices where other != index {
            if Int(fieldTexts[other].trimmingCharacters(in: .whitespaces)) == value {
                return "请输入不同的端口"
            }
        }
        return nil
    }

    /// Per-field issues, in field order; the first is the top
    /// error banner (upstream FormPage error).
    private var fieldIssues: [String?] { fieldTexts.indices.map { fieldIssue(index: $0) } }

    /// First validation problem across the four fields, or nil.
    private var issue: String? {
        fieldIssues.compactMap { $0 }.first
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
                    // v0.2.234: upstream FormPage error is a top
                    // banner (the first issue, live) — the old
                    // red line under card 1 is deleted, and the
                    // two footers (port explainer + reset
                    // explainer) are deleted: upstream has none.
                    if let issue {
                        UpstreamErrorBanner(message: issue)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        UpstreamCardSection(header: nil) {
                            portField(label: fieldLabels[0], text: $mixedText, invalid: fieldIssues[0] != nil, roundTop: true)
                            UpstreamDivider(leading: 16)
                            portField(label: fieldLabels[1], text: $httpText, invalid: fieldIssues[1] != nil)
                            UpstreamDivider(leading: 16)
                            portField(label: fieldLabels[2], text: $socksText, invalid: fieldIssues[2] != nil)
                            UpstreamDivider(leading: 16)
                            portField(label: fieldLabels[3], text: $redirText, invalid: fieldIssues[3] != nil, roundBottom: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        UpstreamCardSection(header: nil) {
                            // v0.2.234: reset is a plain FormRow
                            // (upstream port_form.dart reset) —
                            // NOT red.
                            Button("重置") {
                                showResetConfirm = true
                            }
                            .font(.body)
                            .foregroundStyle(Color(.label))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                            .buttonStyle(UpstreamInkButtonStyle())
                        }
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
                    // v0.2.234: × white circle (swell-only —
                    // Part 3: top-bar icon buttons are swell).
                    UpstreamWhiteCircleBarButton(systemName: "xmark", label: "取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // v0.2.234: ✓ white circle, swell-only
                    // (Part 3: UpstreamTintButtonStyle was the
                    // reversed mechanism). Always tappable — an
                    // invalid tap just stays open (the top
                    // banner already shows the first issue).
                    UpstreamWhiteCircleBarButton(systemName: "checkmark", label: "保存") {
                        guard issue == nil else { return }
                        commit()
                        dismiss()
                    }
                }
            }
            .alert("提示", isPresented: $showResetConfirm) {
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
                // Upstream resetTip.
                Text("确定要重置吗？")
            }
        }
        .formSheetChrome()
    }

    /// One port row. An invalid row is pink-tinted (upstream
    /// FormRow invalid fill); the card's rounded corners are
    /// kept by rounding only the outer row edges.
    private func portField(label: String, text: Binding<String>, invalid: Bool = false, roundTop: Bool = false, roundBottom: Bool = false) -> some View {
        HStack(spacing: 16) {
            Text(label)
                .font(.body)
                .foregroundStyle(Color(.label))
            Spacer()
            TextField("必填", text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .font(.body)
                .frame(width: 100)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(
            invalid ? Color.red.opacity(0.08) : Color.clear,
            in: UnevenRoundedRectangle(
                topLeadingRadius: roundTop ? 24 : 0,
                bottomLeadingRadius: roundBottom ? 24 : 0,
                bottomTrailingRadius: roundBottom ? 24 : 0,
                topTrailingRadius: roundTop ? 24 : 0,
                style: .continuous
            )
        )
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
                // v0.2.234 (Part 3): haptics in alert-button
                // actions, where no ButtonStyle can provide them.
                UpstreamHaptics.tap()
                if let pending = pendingRuleProviderDelete {
                    deleteRuleProvider(sub: pending.sub, provider: pending.provider)
                }
                pendingRuleProviderDelete = nil
            }
            Button("取消", role: .cancel) {
                UpstreamHaptics.tap()
                pendingRuleProviderDelete = nil
            }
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
    /// Per-row Geo URL edit dialog (upstream UpdateGeoUrlFormDialog):
    /// which kind is being edited + its draft URL. The draft opens
    /// with the effective URL (custom, else the resolved core
    /// default); empty is not allowed — the dialog validates.
    @State private var urlEditKind: GeoResourceKind?
    @State private var urlEditText = ""
    /// Per-item update state (FlClash ResourcesView): the names of
    /// the items currently updating.
    @State private var updatingItems: Set<String> = []
    @State private var isUpdatingAll = false
    /// Update-all failures, shown as a top error banner (upstream
    /// _updateAll shows NOTHING on success — no "已更新…" line).
    @State private var updateAllBanner: String?
    /// Entry phase (upstream NullStatusSwitcher(isLoading:
    /// resources == null, holdsArrival: true)): the page pushes in
    /// with the three-shape indicator ~1s, then content fades in.
    /// NO auto-update on entry — the spinning in the video was an
    /// update already in progress.
    private enum ResourcesLoadPhase { case loading, content }
    @State private var resourcesPhase: ResourcesLoadPhase = .loading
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
                // v0.2.234: update-all failures go to a top error
                // banner (upstream showFailures); success shows
                // nothing — the "已更新…" line is deleted.
                if let updateAllBanner {
                    UpstreamErrorBanner(message: updateAllBanner) {
                        self.updateAllBanner = nil
                    }
                }
                autoUpdateSection

                geoSection

                iconSetsSection

                ruleSetsSection

                scriptsSection

                mitmModulesSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        // v0.2.239 (X2): the page background lives at the END
        // of this chain now (opaque, ignoresSafeArea) — the
        // background here faded with the entry opacity, which
        // is what let the white window show through.
        .upstreamNavBar(title: "tools.resources".l10n)
        .concordNavBarBackground()
        .toolbar {
            // Update-all is the app-bar sync icon upstream
            // (resources.dart:184-193), not a button on the page.
            ToolbarItem(placement: .topBarTrailing) {
                // v0.2.239 (R3): the spinner also shows during
                // the ~1 s entry loading phase (reaudit-v3
                // frame_05/06: the top-right button is a spinner
                // while the indicator runs, not a static ↻).
                // v0.2.239 (R6): the spinner is ~18dp in the
                // video, not 24pt (scaleEffect 1.2 on the 20pt
                // default).
                if isUpdatingAll || resourcesPhase == .loading {
                    // v0.2.234: the button STAYS a white circle
                    // while updating, with the blue spinner inside
                    // (reaudit-v3 frame_06/10). The bare
                    // ProgressView was wrong — the video proves
                    // the circle is kept.
                    ZStack {
                        Circle()
                            .fill(ConcordTheme.cardBackground)
                            .frame(width: 44, height: 44)
                        ProgressView()
                            .tint(ConcordTheme.accent)
                            .scaleEffect(0.9)
                    }
                } else {
                    // v0.2.233: white circle (Android 1:1) — the
                    // bare icon does not match the target.
                    UpstreamBarButton(systemName: "arrow.clockwise", label: "全部更新", whiteCircle: true) {
                        Task { await updateAllResources() }
                    }
                }
            }
        }
        // v0.2.234: entry animation (upstream
        // NullStatusSwitcher): three-shape indicator ~1s on
        // push, then the content fades + scales in.
        .opacity(resourcesPhase == .content ? 1 : 0)
        .scaleEffect(resourcesPhase == .content ? 1 : 0.92)
        .overlay {
            if resourcesPhase == .loading {
                ZStack {
                    ConcordTheme.pageBackground
                    ThreeShapeLoadingIndicator()
                }
                .transition(.opacity)
            }
        }
        // v0.2.239 (X2): the animation is attached AFTER the
        // loading overlay now, so the overlay's fade is
        // animated too (it was attached before the overlay, so
        // the indicator vanished un-animated / lingered over
        // the content).
        .animation(.easeOut(duration: 0.25), value: resourcesPhase)
        .task {
            scanGeoFiles()
            try? await Task.sleep(for: .seconds(1))
            // v0.2.239 (X1): flip even if the task was
            // cancelled — a cancelled .task must not leave the
            // page stuck on the indicator forever (the old
            // `if !Task.isCancelled` guard did exactly that:
            // the sleep throws on cancel, the guard skipped
            // the flip, and nothing ever retried it).
            resourcesPhase = .content
        }
        .overlay {
            if showIntervalDialog {
                // v0.2.234: centred InputDialog (upstream
                // _updateInterval) — title, "小时" suffix, digits
                // only, 6-char limit, inline red errors. The old
                // system .alert + under-card error line are gone.
                UpstreamInputDialog(
                    title: "自动更新间隔",
                    suffixText: "小时",
                    keyboardType: .numberPad,
                    maxLength: 6,
                    text: $intervalDraft,
                    validate: { value in
                        if value.isEmpty { return "自动更新间隔不能为空" }
                        guard let hours = Int(value) else { return "自动更新间隔必须为数字" }
                        return hours > 0 ? nil : "自动更新间隔必须大于0"
                    },
                    textFilter: { $0.filter(\.isNumber) },
                    onSubmit: { value in
                        geoAutoUpdateHours = Double(Int(value) ?? 24)
                        settingsStore.save()
                        showIntervalDialog = false
                    },
                    onCancel: { showIntervalDialog = false }
                )
            }
        }
        .overlay {
            if let kind = urlEditKind {
                // v0.2.234: centred InputDialog (upstream
                // UpdateGeoUrlFormDialog), titled with the type
                // name, with a restore-default button and inline
                // errors. The old .alert titled "编辑下载地址"
                // + under-card error line are gone.
                UpstreamInputDialog(
                    title: kind.title,
                    fieldLabel: SettingsStore.resolvedGeoURLs()[kind.rawValue.lowercased()],
                    keyboardType: .URL,
                    resetTitle: "恢复默认",
                    text: $urlEditText,
                    validate: { value in
                        let trimmed = value.trimmingCharacters(in: .whitespaces)
                        if trimmed.isEmpty { return "值不能为空" }
                        guard let parsed = URL(string: trimmed),
                              parsed.scheme?.hasPrefix("http") == true,
                              parsed.host != nil else { return "值必须为URL" }
                        return nil
                    },
                    onReset: {
                        urlEditText = SettingsStore.resolvedGeoURLs()[kind.rawValue.lowercased()] ?? ""
                    },
                    onSubmit: { value in
                        var binding = geoURLBinding(for: kind)
                        binding.wrappedValue = value.trimmingCharacters(in: .whitespaces)
                        urlEditKind = nil
                    },
                    onCancel: { urlEditKind = nil }
                )
            }
        }
        // v0.2.239 (X2/X3): opaque page background for the
        // WHOLE screen, outside the entry animation. The
        // ScrollView's own background faded with the content
        // opacity, so during the cross-fade the white window
        // showed through (white bar on entry + white flash);
        // the translucent nav bar over the white window is
        // what made the bar white and the refresh white circle
        // invisible. This layer is applied AFTER the opacity,
        // so it stays opaque grey the whole time, and
        // .ignoresSafeArea extends it under the nav bar.
        .background(ConcordTheme.pageBackground.ignoresSafeArea())
    }

    private var autoUpdateSection: some View {
            // 自动更新 (upstream: untitled first section) —
            // toggle + [if on] 更新间隔 row, subtitle "N 小时",
            // tap → number input dialog.
            VStack(alignment: .leading, spacing: 8) {
                UpstreamCardSection(header: nil) {
                    // v0.2.234: toggle row 56→51 (video
                    // measures ~51dp, not 56).
                    UpstreamToggleRow(title: "resources.geo.autoUpdate".l10n, isOn: $geoAutoUpdate, minHeight: 51)
                        // C3: the toggle writes general-overlay.json
                        // (via settingsStore.save) so the tunnel core
                        // picks the change up at the next VPN start /
                        // live re-apply — the same pattern as the port
                        // steppers. Without this the file would keep
                        // the old value until an unrelated settings save.
                        .onChange(of: geoAutoUpdate) { _, _ in settingsStore.save() }
                    if geoAutoUpdate {
                        UpstreamDivider(leading: 16, trailing: 15)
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
                            // v0.2.239 (R5): this subtitle is 15pt
                            // in the video, not 13 (Geo rows stay 13).
                            subtitleFont: .subheadline,
                            showMenu: false,
                            onTap: {
                                intervalDraft = "\(Int(geoAutoUpdateHours))"
                                showIntervalDialog = true
                            }
                        ) {
                            EmptyView()
                        }
                    }
                }
                // v0.2.219: upstream has no footnote under this
                // card (resources.dart, reference 1000086799) —
                // the explainer line is removed. The switch
                // itself still drives the same setting.
            }
    }

    private var geoSection: some View {
            // Geo 资源 (upstream _GeoResourceItem per GeoResource):
            // title = type name, subtitle = last-update or 未知,
            // trailing chip = file size, menu: 同步 / 编辑 URL /
            // 复制链接.
            // v0.2.233: card1→Geo-header gap +11pt (Android
            // measures ~40pt from the card to the header glyph,
            // ours was ~29pt).
            VStack(alignment: .leading, spacing: 8) {
                UpstreamCardSection(header: "resources.section.geo".l10n) {
                    ForEach(Array(GeoResourceKind.allCases.enumerated()), id: \.element) { index, kind in
                        if index > 0 { UpstreamDivider(leading: 16, trailing: 15) }
                        geoRow(kind: kind)
                    }
                }
                // v0.2.219: upstream has no footnote under the
                // Geo card either (resources.dart, reference
                // 1000086799) — the explainer line is removed.
                // (v0.2.234: URL-dialog errors are inline in
                // the dialog now, not under this card.)
            }
            .padding(.top, 11)
    }

    private var iconSetsSection: some View {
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
                            if index > 0 { UpstreamDivider(leading: 16, trailing: 15) }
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
                // v0.2.239 (X4): the red error line only shows
                // when the section has rows — an empty section
                // hid itself but left this line floating under
                // Geo (video f_06: "VPN 隧道未运行…"). Upstream
                // has no such line; a failure in a populated
                // section still surfaces here.
                if !iconSetStore.importedPacks.isEmpty, let error = iconSetStore.lastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                }
            }
    }

    private var ruleSetsSection: some View {
            // 规则集 (upstream _RuleProviderItem): title, subtitle
            // = last-update or 未知, trailing chip = entry count,
            // menu: 同步.
            VStack(alignment: .leading, spacing: 8) {
                // v0.2.219: empty section hidden, like upstream
                // generateSliverSection (see iconSets above).
                if !ruleStore.ruleProviders.isEmpty {
                    UpstreamCardSection(header: "规则集") {
                        ForEach(Array(ruleStore.ruleProviders.enumerated()), id: \.element.id) { index, provider in
                            if index > 0 { UpstreamDivider(leading: 16, trailing: 15) }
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
                if !ruleStore.ruleProviders.isEmpty, let error = ruleStore.lastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                }
            }
    }

    private var scriptsSection: some View {
            // 脚本 (upstream _ScriptItem): one row per script,
            // not a total-count row. Remote scripts get a sync
            // menu; local scripts are plain rows.
            VStack(alignment: .leading, spacing: 8) {
                // v0.2.219: empty section hidden, like upstream
                // generateSliverSection (see iconSets above).
                if !scriptStore.scripts.isEmpty {
                    UpstreamCardSection(header: "脚本") {
                        ForEach(Array(scriptStore.scripts.enumerated()), id: \.element.id) { index, script in
                            if index > 0 { UpstreamDivider(leading: 16, trailing: 15) }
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
                if !scriptStore.scripts.isEmpty, let error = scriptStore.lastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                }
            }
    }

    private var mitmModulesSection: some View {
            // MITM 模块 (upstream _ModuleItem): title, subtitle =
            // last-update or 未知, menu: 同步 / 复制链接.
            VStack(alignment: .leading, spacing: 8) {
                // v0.2.219: empty section hidden, like upstream
                // generateSliverSection (see iconSets above).
                if !mitmModuleStore.modules.isEmpty {
                    UpstreamCardSection(header: "resources.section.mitmModules".l10n) {
                        ForEach(Array(mitmModuleStore.modules.enumerated()), id: \.element.id) { index, module in
                            if index > 0 { UpstreamDivider(leading: 16, trailing: 15) }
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
                if !mitmModuleStore.modules.isEmpty, let error = mitmModuleStore.lastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                }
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

    /// The URL the Geo edit dialog opens with: the custom URL
    /// when set, else the resolved core-default URL (upstream
    /// UpdateGeoUrlFormDialog shows the effective URL; its reset
    /// fills the same default).
    private func effectiveGeoURL(for kind: GeoResourceKind) -> String {
        let custom = geoURLBinding(for: kind).wrappedValue
        if !custom.isEmpty { return custom }
        return SettingsStore.resolvedGeoURLs()[kind.rawValue.lowercased()] ?? ""
    }

    /// One Geo row: title = type name, subtitle = last-update or
    /// 未知, trailing chip = file size, menu: 同步 / 编辑 URL /
    /// 复制链接 (upstream _GeoResourceItem + _ResourceItem menu).
    /// v0.2.234: tap opens the edit-URL dialog (upstream onEdit)
    /// — it was long-press-menu-only before.
    private func geoRow(kind: GeoResourceKind) -> some View {
        let file = geoFile(for: kind)
        let url = geoURLBinding(for: kind).wrappedValue
        return ResourceMenuRow(
            title: kind.title,
            subtitle: updatedSubtitle(file?.modified.map { Int64($0.timeIntervalSince1970) }),
            chip: file.map { noSpaceTraffic($0.size) },
            isUpdating: updatingItems.contains("geo:\(kind.rawValue)"),
            onTap: {
                urlEditText = effectiveGeoURL(for: kind)
                urlEditKind = kind
            }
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
                urlEditText = effectiveGeoURL(for: kind)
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
    /// reports failures instead of stopping at the first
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
    /// v0.2.234: every item's row spins while it updates
    /// (updatingItems — providers, icon sets, modules and Geo;
    /// scripts spin via scriptStore.updatingIds). Success shows
    /// nothing; failures go to the top error banner.
    /// v0.2.239 (R1): upstream runs every group CONCURRENTLY
    /// (resources.dart updateAll → Future.wait) — the video
    /// shows MMDB/ASN/GEOSITE spinning at once, each finishing
    /// on its own time. The old code awaited every item in
    /// turn, so only one row ever spun and Geo ran last. Same
    /// shape as ProxyStore's concurrent provider preload
    /// (TaskGroup, results collected first, then processed).
    /// Child tasks only return a failure name (or nil) — they
    /// never touch @State; the parent marks all items updating
    /// up front and clears each mark as its result lands.
    /// Failure signals: providers + Geo throw (precise);
    /// modules return nil on failure (MitmModuleStore.update
    /// returns the updated module, nil when it did not
    /// update); icon sets + scripts only report via a shared
    /// lastError, which cannot attribute a failure to one item
    /// under concurrency — so those two are checked once per
    /// group after the group lands (one "图标集"/"脚本" entry
    /// at most), not per item.
    private func updateAllResources() async {
        isUpdatingAll = true
        defer { isUpdatingAll = false }
        let remotePacks = iconSetStore.importedPacks.filter(\.isRemote)
        let remoteScripts = scriptStore.scripts.filter(\.isRemote)
        let remoteModules = mitmModuleStore.modules.filter(\.isRemote)
        let geoKinds = ["MMDB", "ASN", "GEOSITE"]
        for provider in ruleStore.providers { updatingItems.insert("provider:\(provider.name)") }
        for pack in remotePacks { updatingItems.insert("iconset:\(pack.id)") }
        for module in remoteModules { updatingItems.insert("module:\(module.id)") }
        for kind in geoKinds { updatingItems.insert("geo:\(kind)") }
        let iconErrorBefore = iconSetStore.lastError
        let scriptErrorBefore = scriptStore.lastError
        let updateFailures: [String] = await withTaskGroup(of: String?.self) { group in
            for provider in ruleStore.providers {
                group.addTask {
                    do {
                        try await ruleStore.updateProviderThrowing(provider)
                        return nil
                    } catch {
                        return provider.name
                    }
                }
            }
            for pack in remotePacks {
                group.addTask {
                    await iconSetStore.syncPack(pack)
                    return nil
                }
            }
            for script in remoteScripts {
                group.addTask {
                    await scriptStore.update(script)
                    return nil
                }
            }
            for module in remoteModules {
                group.addTask {
                    let updated = await mitmModuleStore.update(module)
                    return updated == nil ? module.name : nil
                }
            }
            for kind in geoKinds {
                group.addTask {
                    do {
                        try await client.geoUpdate(kind: kind)
                        return nil
                    } catch {
                        return "Geo \(kind)"
                    }
                }
            }
            var collected: [String] = []
            for await failure in group {
                if let failure { collected.append(failure) }
            }
            return collected
        }
        for provider in ruleStore.providers { updatingItems.remove("provider:\(provider.name)") }
        for pack in remotePacks { updatingItems.remove("iconset:\(pack.id)") }
        for module in remoteModules { updatingItems.remove("module:\(module.id)") }
        for kind in geoKinds { updatingItems.remove("geo:\(kind)") }
        var failures = updateFailures
        if iconSetStore.lastError != iconErrorBefore { failures.append("图标集") }
        if scriptStore.lastError != scriptErrorBefore { failures.append("脚本") }
        await ruleStore.refresh()
        await trafficStore.refreshMemory()
        scanGeoFiles()
        updateAllBanner = failures.isEmpty ? nil
            : failures.count == 1 ? "\(failures[0])：更新失败"
            : "\(failures.count) 项更新失败"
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
        case .mmdb: return "MMDB"
        case .asn: return "ASN"
        case .geosite: return "GEOSITE"
        }
    }
}

/// One upstream resource row (FlClash resources.dart _ResourceItem):
/// 17pt title, 13pt grey last-update subtitle (v0.2.233: was 15pt),
/// trailing size/count text (or spinner while updating), per-row menu
/// (同步 / 编辑 URL / 复制链接). Local items pass showMenu: false
/// and render plain.
/// v0.2.234 (Part 3 P0): every data row is tappable — the row is a
/// Button with Ink (150ms reveal) + haptics on tap. Geo rows pass
/// onTap → the edit-URL dialog (upstream onEdit); other rows pass
/// nil (upstream has no tap action for them) and get ink-only
/// feedback. The long-press menu is kept.
private struct ResourceMenuRow<MenuContent: View>: View {
    let title: String
    let subtitle: String
    /// v0.2.239 (R5): the auto-update interval row's subtitle
    /// is 15pt (.subheadline) in the video while Geo rows stay
    /// 13pt — upstream uses two styles here too.
    var subtitleFont: Font = .footnote
    var chip: String? = nil
    var isUpdating: Bool = false
    var showMenu: Bool = true
    var onTap: (() -> Void)? = nil
    @ViewBuilder let menuContent: () -> MenuContent

    var body: some View {
        // B-17 (resources.dart:308-335): the row menu is long-press
        // only — no visible ⋯ button (P4). Local rows (showMenu
        // false) render plain with no menu at all.
        Group {
            if showMenu {
                rowButton
                    .contextMenu {
                        menuContent()
                    }
            } else {
                rowButton
            }
        }
    }

    private var rowButton: some View {
        Button {
            if let onTap {
                UpstreamHaptics.tap()
                onTap()
            }
        } label: {
            rowContent
        }
        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Color(.label))
                    .lineLimit(1)
                // v0.2.233: subtitle 15→13 (Android 1:1).
                // v0.2.239 (R5): the interval row passes
                // .subheadline (15pt) via subtitleFont.
                Text(subtitle)
                    .font(subtitleFont)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
            Spacer()
            // v0.2.239 (R6): trailing spinner ~20dp — the
            // video measures ~19-20dp, not 24 (the old
            // scaleEffect 1.2 on the 20pt default). Upstream
            // resources.dart:335 says 24, video wins.
            // A fade swaps chip and spinner — the 16pt hard
            // switch is gone.
            ZStack {
                if let chip {
                    // v0.2.233: the size chip is plain 12pt grey text
                    // now, no capsule (Android 1:1).
                    Text(chip)
                        .font(.caption)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .opacity(isUpdating ? 0 : 1)
                }
                if isUpdating {
                    ProgressView()
                        .tint(ConcordTheme.accent)
                        .frame(width: 20, height: 20)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: isUpdating)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        // v0.2.234: row height 60→58 (video measures ~58dp).
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
    }
}
