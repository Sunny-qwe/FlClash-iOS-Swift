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
                    // v0.2.245: upstream ConfigOptionsItem shows the
                    // value in default text, not accent — a menu
                    // picker's label follows the page tint (accent)
                    // otherwise, so pin this picker's tint to the
                    // label colour.
                    .tint(Color(.label))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        }
        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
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
                    Button("common.cancel".l10n) {
                        UpstreamHaptics.tap()
                        onCancel()
                    }
                    .font(.body)
                    .foregroundStyle(Color(.label))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(ConcordTheme.softFill, in: Capsule())
                    .buttonStyle(UpstreamTintButtonStyle())
                    Button("common.submit".l10n) { submit() }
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
                .accessibilityLabel("common.close".l10n)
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
// v0.2.159: upstream FlClash general.dart order + wording.
// v0.2.245: exactly upstream's 6 sections now (启动与后台 /
// 请求 / 入站 / 连接 / 核心 / 日志与诊断) — 出站 / 配置 /
// 图标源 / 更多工具 removed (see the per-section notes below;
// the per-page table in scratch/v0.2.159/reports/
// settings-cluster.md predates this and still lists the old
// kept sections).

struct SettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var profileStore: ProfileStore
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
    // 自动运行 + 按需运行. The other two
    // upstream rows, exclude(hidden) / showNotificationStopAction,
    // are gated `if (system.isAndroid)` in general.dart and do
    // nothing on iOS; v0.2.245 user decision ("没用的直接去掉"):
    // not added at all. 退出时最小化 (minimizeOnExit) was removed
    // in v0.2.249 (S-N6): iOS has no minimize-to-tray behaviour,
    // nothing ever read the preference, and the backup writer
    // hardcoded it to true — the row, the stored field and the
    // backup line are all gone.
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
            Text("settings.autorunHint".l10n)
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
            UpstreamCardSection(header: "settings.section.request".l10n) {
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
            Text("settings.checkCertHint".l10n)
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
                    GeneralNavRowContent(title: "settings.port.title".l10n, subtitle: "\(settingsStore.mixedPort)", showChevron: false)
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
                UpstreamToggleRow(title: "settings.externalController".l10n, isOn: externalControllerBinding)
                if settingsStore.externalControllerEnabled {
                    UpstreamDivider(leading: 16)
                    HStack(spacing: 16) {
                        Text("settings.externalControllerSecret".l10n)
                            .font(.body)
                            .foregroundStyle(Color(.label))
                        // Upstream ExternalControllerSecretItem is
                        // a plain ConfigTextItem, not obscured.
                        TextField("settings.externalControllerSecret".l10n, text: $settingsStore.externalControllerSecret)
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
                    UpstreamToggleRow(title: "settings.externalControllerCors".l10n, isOn: $settingsStore.externalControllerCors)
                }
                UpstreamDivider(leading: 16)
                // general.dart:119-186 AuthenticationItem:
                // enabling auth with empty fields auto-generates
                // a random 8-char account + 16-char password.
                UpstreamToggleRow(title: "settings.auth".l10n, isOn: authBinding)
                if settingsStore.authEnabled {
                    UpstreamDivider(leading: 16)
                    HStack(spacing: 16) {
                        Text("settings.authUsername".l10n)
                            .font(.body)
                            .foregroundStyle(Color(.label))
                        TextField("settings.authUsername".l10n, text: $settingsStore.authUsername)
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
                        Text("settings.authPassword".l10n)
                            .font(.body)
                            .foregroundStyle(Color(.label))
                        // Upstream AuthenticationPasswordItem is
                        // a plain ConfigTextItem, not obscured.
                        TextField("settings.authPassword".l10n, text: $settingsStore.authPassword)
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
            Text("settings.externalController.hint.base".l10n + (settingsStore.externalControllerEnabled ? "\n" + "settings.externalController.hint.cors".l10n : ""))
                .font(.footnote)
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                .padding(.horizontal, 16)
        }
    }

    // 出站 — REMOVED in v0.2.245 (upstream parity): upstream has
    // no 出站 section on any platform (keep-alive UI lives in
    // desktop-only outboundItems, IPv6 is one of the 4 内核
    // override keys). The core fields + bake logic stay
    // (SettingsStore keepAliveIdle / keepAliveInterval /
    // disableKeepAlive / ipv6 — values frozen at stored defaults,
    // still written to general-overlay.json); IPv6 stays settable
    // via 内核 → 添加覆写项. Only this section's UI is gone.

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
                UpstreamToggleRow(title: "settings.findProcess".l10n, isOn: Binding(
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
            Text("settings.override.hint".l10n)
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
                // hidden (ToolsView gates on openLogs) AND LogStore
                // stops collecting (v0.2.249 S-P18: refresh() returns
                // early and drops retained entries — the old
                // behaviour collected either way).
                UpstreamToggleRow(title: "settings.openLogs".l10n, isOn: $settingsStore.openLogs)
            }
            Text("settings.openLogs.hint".l10n)
                .font(.footnote)
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                .padding(.horizontal, 16)
        }
    }

    // 配置 — REMOVED in v0.2.245 (upstream parity): upstream has
    // NTP / 嗅探 per-profile only (custom.dart). The per-profile
    // overrides stay reachable in the profile editor
    // (CustomSubscriptionEditorView NTP / 嗅探 sections). v0.2.249
    // (S-N2/S-N3): the global ntp.json / sniffer.json pages
    // (NtpSettingsView / SnifferSettingsView) are deleted outright
    // — upstream has no global editor — and the global 流量嗅探
    // master gate is removed (SnifferStore.effectiveEnable is the
    // page state only), so no value can lock forever. The stored
    // global ntp.json / sniffer.json files keep merging with their
    // last-saved values until a future cleanup deletes them; only
    // per-profile overrides can change sniffer/NTP now.

    // 图标源 — REMOVED in v0.2.245 (upstream parity): the iBL3ND
    // JSON link + 导入 has no upstream counterpart (zero matches
    // in upstream lib/). IconPackStore stays — the live pack keeps
    // resolving group icons (IconPackStore.shared.iconURL);
    // only this section's UI is gone.
    // 更多工具 — REMOVED in v0.2.245 (upstream parity): upstream
    // has no such section. 附加规则 stays reachable from
    // 进阶配置 (Tools → 进阶配置 → 附加规则) + ExtendConfigView;
    // MITM settings stay reachable from 进阶配置 (MITM card).
    // Orphaned by this removal (no other entry point — see the
    // v0.2.245 report). v0.2.249 (S-N1) resolved them: RulesView
    // (rules-in-force viewer) and MitmCaptureListView
    // (all-connections capture list; per-connection MitmView
    // survives from Requests) are deleted — upstream has neither
    // page; ShortcutsView (in-app explainer page; AppIntents +
    // concord:// handling unaffected) is restored from Tools →
    // 其他 instead, because it documents working iOS
    // functionality.
    // v0.2.219 fixup 4: the body below used to hold all ten
    // sections inline (now six, after v0.2.245 removed four); the
    // compiler could not type-check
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

            AnyView(connectionSection)

            AnyView(coreSection)

            AnyView(logsSection)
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
        // (v0.2.245: the steppers are gone — upstream has no such
        // UI; the stored values still apply at the next start /
        // next apply via general-overlay.json).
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
    private var fieldLabels: [String] { ["settings.port.mixedPort".l10n, "settings.port.title".l10n, "settings.port.socksPort".l10n, "settings.port.redirPort".l10n] }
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
        if trimmed.isEmpty { return String(format: "settings.port.empty".l10n, label) }
        guard let value = Int(trimmed) else { return String(format: "settings.port.notNumber".l10n, label) }
        if fieldAllowDisabled[index] && value == 0 { return nil }
        if value < 1024 || value > 49151 { return String(format: "settings.port.range".l10n, label) }
        for other in fieldTexts.indices where other != index {
            if Int(fieldTexts[other].trimmingCharacters(in: .whitespaces)) == value {
                return "settings.port.clash".l10n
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
            .navigationTitle("settings.port.title".l10n)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // v0.2.234: × white circle (swell-only —
                    // Part 3: top-bar icon buttons are swell).
                    UpstreamWhiteCircleBarButton(systemName: "xmark", label: "common.cancel".l10n) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // v0.2.234: ✓ white circle, swell-only
                    // (Part 3: UpstreamTintButtonStyle was the
                    // reversed mechanism). Always tappable — an
                    // invalid tap just stays open (the top
                    // banner already shows the first issue).
                    UpstreamWhiteCircleBarButton(systemName: "checkmark", label: "common.save".l10n) {
                        guard issue == nil else { return }
                        commit()
                        dismiss()
                    }
                }
            }
            .alert("common.notice".l10n, isPresented: $showResetConfirm) {
                Button("settings.port.reset".l10n, role: .destructive) {
                    mixedText = "7890"
                    httpText = "0"
                    socksText = "0"
                    redirText = "0"
                    tproxyText = "0"
                    commit()
                    dismiss()
                }
                Button("common.cancel".l10n, role: .cancel) {}
            } message: {
                // Upstream resetTip.
                Text("settings.port.resetConfirm".l10n)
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
            TextField("settings.port.required".l10n, text: text)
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

// MARK: - Providers (rule-set library; ToolsView.advancedProviders)

struct ProvidersView: View {
    @EnvironmentObject private var ruleStore: RuleStore
    @EnvironmentObject private var client: ConcordClient
    @EnvironmentObject private var profileStore: ProfileStore
    @EnvironmentObject private var clashProviderStore: ClashProviderStore
    @ObservedObject private var customProfileStore = CustomProfileStore.shared
    @AppStorage("ConcordiOS.ruleSetLibrary.order") private var savedOrder = "[]"
    @AppStorage("ConcordiOS.ruleSetLibrary.sort") private var sortOrder = "manual"
    @State private var editorDraft: RulesetEditorDraft?
    @State private var showEditor = false
    @State private var showURLImport = false
    @State private var optionsItem: RulesetLibraryItem?
    @State private var previewItem: RulesetLibraryItem?
    @State private var legacyOptions: ConcordProviderInfo?
    @State private var detailProvider: ConcordProviderInfo?
    @State private var showDetailPage = false
    @State private var selectedIDs: Set<String> = []
    @State private var isSelecting = false
    @State private var isWorking = false
    @State private var banner: String?
    @State private var pendingDeletes: [RulesetLibraryItem] = []
    @State private var showDeleteConfirmation = false
    // A deleted record may still be present in the running core until config reapply.
    // Hide only rows explicitly deleted here, never other real sideloads/providers.
    @State private var removedCoreNames: Set<String> = []

    private var items: [RulesetLibraryItem] {
        let records = clashProviderStore.providers
        var result = records.map { record in
            RulesetLibraryItem(record: record, provider: ruleStore.ruleProviders.first {
                $0.name == record.label || $0.path.hasSuffix("clash-providers/\(record.fileName)")
            })
        }
        result += ruleStore.ruleProviders.filter { provider in
            !removedCoreNames.contains(provider.name) && !records.contains {
                $0.label == provider.name || provider.path.hasSuffix("clash-providers/\($0.fileName)")
            }
        }.map { RulesetLibraryItem(record: nil, provider: $0) }
        switch sortOrder {
        case "name": return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case "updated": return result.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
        default:
            let order = (try? JSONDecoder().decode([String].self, from: Data(savedOrder.utf8))) ?? []
            let positions = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            return result.enumerated().sorted {
                (positions[$0.element.id] ?? (order.count + $0.offset)) < (positions[$1.element.id] ?? (order.count + $1.offset))
            }.map(\.element)
        }
    }

    var body: some View {
        ZStack {
            ConcordTheme.pageBackground.ignoresSafeArea()
            if items.isEmpty {
                GeometryReader { geometry in
                    RulesetEmptyState()
                        .position(x: geometry.size.width / 2, y: geometry.size.height * 0.35)
                }
            } else {
                providerList
            }
            if isWorking {
                ProgressView().padding(16).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let banner {
                UpstreamErrorBanner(message: banner) { self.banner = nil }
                    .padding(.horizontal, 16).padding(.top, 8)
            }
        }
        .upstreamNavBar(title: "规则集")
        .concordNavBarBackground()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 4) {
                    if !items.isEmpty {
                        libraryMenu
                    }
                    UpstreamBarButtonMenu(systemName: "plus.circle", label: "添加规则集", whiteCircle: true) {
                        Button {
                            editorDraft = RulesetEditorDraft(item: nil, text: "")
                            showEditor = true
                        } label: { Label("从零开始", systemImage: "square.and.pencil") }
                        Button { showURLImport = true } label: { Label("通过URL导入", systemImage: "icloud.and.arrow.down") }
                        Button(action: presentFileImport) { Label("通过文件导入", systemImage: "doc.badge.arrow.up") }
                    }
                }
            }
        }
        .task { clashProviderStore.load() }
        .navigationDestination(isPresented: $showEditor) {
            if let draft = editorDraft {
                LibraryTextEditorPage(initialName: draft.item?.name ?? "", initialText: draft.text,
                                      nameEditable: draft.item == nil || draft.item?.record != nil) { name, text in
                    await saveEditor(name: name, text: text, draft: draft)
                }
            }
        }
        .navigationDestination(isPresented: $showDetailPage) {
            if let detailProvider { ProviderDetailView(provider: detailProvider).concordNavBarBackground() }
        }
        .sheet(isPresented: $showURLImport) {
            RulesetURLImportSheet(existingNames: Set(items.map(\.name))) { urls, name, batch in
                await importProvidersFromURLs(urls, optionalName: name, batch: batch)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
            .presentationBackground(ConcordTheme.pageBackground)
        }
        .sheet(item: $optionsItem) { item in
            if let record = item.record {
                RulesetRecordOptionsSheet(record: record) { name, behavior, format in
                    await saveOptions(record: record, name: name, behavior: behavior, format: format)
                }
            }
        }
        .sheet(item: $previewItem) { item in RulesetStoredPreview(item: item) }
        .sheet(item: $legacyOptions, onDismiss: { clashProviderStore.load() }) { provider in
            // Retain the original provider metadata / subscription / URL options.
            EditProviderView(provider: provider)
        }
        .alert("删除规则集？", isPresented: $showDeleteConfirmation) {
            Button("删除", role: .destructive) {
                let deleting = pendingDeletes
                pendingDeletes = []
                Task { await deleteItems(deleting) }
            }
            Button("取消", role: .cancel) { pendingDeletes = [] }
        } message: {
            Text(deleteMessage)
        }
    }

    private var providerList: some View {
        List {
            if client.mode == .sample {
                HStack { SampleDataBadge(); Text("providers.sampleNotice".l10n).font(.footnote).foregroundStyle(.secondary) }
                    .listRowBackground(Color.clear)
            }
            ForEach(items) { item in
                Button {
                    if isSelecting {
                        if !selectedIDs.insert(item.id).inserted { selectedIDs.remove(item.id) }
                    } else { openProvider(item) }
                } label: {
                    HStack(spacing: 12) {
                        if isSelecting {
                            Image(systemName: selectedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(ConcordTheme.accent)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(item.name).font(.body).foregroundStyle(Color(.label)).lineLimit(1)
                                if let behavior = item.record?.behavior ?? item.provider?.behavior {
                                    Text(behavior).font(.caption2).padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Color(.systemGray5), in: Capsule())
                                }
                            }
                            Text(item.isRemote ? "远程" : "本地").font(.subheadline).foregroundStyle(ConcordTheme.onSurfaceVariant)
                        }
                        Spacer()
                        if let updated = item.updatedAt {
                            Text(updated.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2).foregroundStyle(ConcordTheme.onSurfaceVariant)
                        }
                    }
                }
                .buttonStyle(UpstreamInkButtonStyle())
                .contextMenu { providerMenu(item) }
                .moveDisabled(!isSelecting || sortOrder != "manual")
            }
            .onMove { source, destination in
                var ids = items.map(\.id)
                ids.move(fromOffsets: source, toOffset: destination)
                if let data = try? JSONEncoder().encode(ids), let encoded = String(data: data, encoding: .utf8) { savedOrder = encoded }
                sortOrder = "manual"
            }
            if let error = clashProviderStore.lastAutoUpdateError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
        }
        .environment(\.editMode, .constant(isSelecting ? .active : .inactive))
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 16)
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .refreshable { await refreshLibrary() }
    }

    private var libraryMenu: some View {
        UpstreamBarButtonMenu(systemName: "ellipsis", label: "规则集操作", glyphRotation: 90) {
            Button(isSelecting ? "完成" : "多选与排序", systemImage: "checklist") {
                isSelecting.toggle(); selectedIDs = []; if isSelecting { sortOrder = "manual" }
            }
            Picker("排序", selection: $sortOrder) {
                Text("手动排序").tag("manual"); Text("名称").tag("name"); Text("更新时间").tag("updated")
            }
            Button("全部更新", systemImage: "arrow.clockwise") {
                Task { await syncItems(items.filter(\.isRemote)) }
            }
            if isSelecting {
                Button("全选", systemImage: "checkmark.circle") { selectedIDs = Set(items.map(\.id)) }
                Button("更新所选", systemImage: "arrow.clockwise") {
                    Task { await syncItems(items.filter { selectedIDs.contains($0.id) }) }
                }
                Button("删除所选", systemImage: "trash", role: .destructive) {
                    requestDelete(items.filter { selectedIDs.contains($0.id) && $0.record != nil })
                }.disabled(!items.contains { selectedIDs.contains($0.id) && $0.record != nil })
            }
        }
    }

    @ViewBuilder private func providerMenu(_ item: RulesetLibraryItem) -> some View {
        if !item.isBinary && !item.isRemote {
            Button("编辑", systemImage: "square.and.pencil") { openProvider(item) }
        }
        Button("预览", systemImage: "eye") { openProviderPreview(item) }
        if item.isRemote { Button("更新", systemImage: "arrow.clockwise") { Task { await syncItems([item]) } } }
        Button("选项", systemImage: "gearshape") {
            if item.record != nil { optionsItem = item } else { legacyOptions = item.provider }
        }
        if let record = item.record {
            if !customProfileStore.profiles.isEmpty {
                Menu("添加到配置") {
                    ForEach(customProfileStore.profiles) { profile in
                        Button(profile.name) { Task { await linkRecord(record, to: profile.id) } }
                    }
                }
            }
            Button("删除", systemImage: "trash", role: .destructive) { requestDelete([item]) }
        }
    }

    @MainActor private func linkRecord(_ record: ClashProvider, to profileID: UUID) async {
        guard var profile = customProfileStore.profile(id: profileID),
              let current = clashProviderStore.provider(id: record.id),
              let contentURL = ClashProviderStore.contentFileURL(for: current),
              FileManager.default.fileExists(atPath: contentURL.path) else {
            banner = "规则集记录或文件已不存在"; return
        }
        if current.format?.lowercased() == "mrs", !["domain", "ipcidr"].contains(current.behavior ?? "") {
            banner = "MRS原始文件已保存。请先在选项中选择与原文件匹配的domain或ipcidr行为，再添加到配置"; return
        }
        if !profile.ruleProviders.contains(where: { $0.linkedClashProviderId == current.id }) {
            guard !profile.ruleProviders.contains(where: { $0.name == current.label }) else {
                banner = "配置「\(profile.name)」已有同名提供方，请先在配置中处理冲突"; return
            }
            profile.ruleProviders.append(CustomProfileProviderRef(name: current.label, kind: .file,
                behavior: current.behavior, format: current.format, linkedClashProviderId: current.id))
            customProfileStore.updateProfile(profile)
            guard CustomProfileStore().profile(id: profileID)?.ruleProviders.contains(where: { $0.linkedClashProviderId == current.id }) == true else {
                banner = "配置引用未能保存到磁盘"; return
            }
        }
        // Linking defines the provider; it deliberately does not invent a routing
        // rule/target or activate another profile behind the user's back.
        profileStore.lastError = nil
        await profileStore.reapplyActiveForRuleProviderRecord(id: current.id, label: current.label)
        banner = profileStore.lastError.map { "引用已保存，但应用失败：\($0)" }
        await refreshLibrary()
    }

    @MainActor private func refreshLibrary() async {
        clashProviderStore.load()
        await ruleStore.refresh()
        // Initial/offline inventory failures are not an editing prerequisite.
        // Explicit user operations below report their own real failures.
    }

    private func openProvider(_ item: RulesetLibraryItem) {
        guard !item.isBinary, !item.isRemote else { openProviderPreview(item); return }
        isWorking = true
        Task { @MainActor in
            defer { isWorking = false }
            do {
                let text = try readText(item)
                editorDraft = RulesetEditorDraft(item: item, text: text)
                showEditor = true
            } catch {
                // Older sideloads can have only a core-readable path.
                if let provider = item.provider, TunnelManager.shared.isRunning || client.mode == .sample {
                    ruleStore.dumpedRuleSetText = nil
                    ruleStore.dumpedRuleSetName = nil
                    await ruleStore.dumpRuleSet(provider)
                    if ruleStore.dumpedRuleSetName == provider.name, let text = ruleStore.dumpedRuleSetText {
                        editorDraft = RulesetEditorDraft(item: item, text: text)
                        showEditor = true
                        return
                    }
                }
                banner = "读取规则集失败：\(error.localizedDescription)"
            }
        }
    }

    private func openProviderPreview(_ item: RulesetLibraryItem) {
        if let provider = item.provider, TunnelManager.shared.isRunning || client.mode == .sample {
            Task { @MainActor in
                await ruleStore.loadProviderDetail(provider)
                if let detail = ruleStore.providerDetail {
                    detailProvider = detail; ruleStore.providerDetail = nil; showDetailPage = true
                } else { previewItem = item }
            }
        } else { previewItem = item }
    }

    private func readText(_ item: RulesetLibraryItem) throws -> String {
        guard let url = item.contentURL else { throw RulesetLibraryError.message("规则集文件路径不可用") }
        let data = try Data(contentsOf: url)
        guard !RulesetContentFiles.isBinary(data), let text = String(data: data, encoding: .utf8) else {
            throw RulesetLibraryError.message("二进制规则集不能作为文本编辑，请使用预览或选项")
        }
        return text
    }

    @MainActor private func saveEditor(name: String, text: String, draft: RulesetEditorDraft) async -> String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let savedRecord = clashProviderStore.provider(id: draft.item?.record?.id ?? draft.creationID)
        if let issue = RulesetImportValidation.nameIssue(clean, existing: Set(items.map(\.name)), excluding: savedRecord?.label ?? draft.item?.name) { return issue }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "规则集内容不能为空" }
        var wroteExistingFile = false
        do {
            if let item = draft.item, item.record == nil, let provider = item.provider {
                // Profile-defined / historical sideload: keep its real source file and
                // name, rather than silently converting it to an unrelated app record.
                guard clean == provider.name, let url = item.contentURL else { return "该提供方的名称由配置定义，请在配置中重命名" }
                try RulesetContentFiles.writeExisting(Data(text.utf8), to: url)
                wroteExistingFile = true
                if client.mode == .sample || TunnelManager.shared.isRunning {
                    try await client.providerSideLoad(name: clean, data: text)
                } else {
                    try await AppCore.shared.ensureStarted()
                    try await AppCore.shared.providerUpdate(name: clean)
                }
                await ruleStore.refresh()
                return nil
            }
            let record = savedRecord ?? draft.item?.record ?? ClashProvider(id: draft.creationID, label: clean, behavior: "classical", format: RulesetContentFiles.textFormat(text))
            return await persistRecord(record, name: clean, bytes: Data(text.utf8), loadText: true)
        } catch { return wroteExistingFile ? "规则集文件已保存，但应用失败：\(error.localizedDescription)" : "保存规则集失败：\(error.localizedDescription)" }
    }

    /// Disk first, then the existing record/reference/config + provider.sideLoad chain.
    /// Binary payloads NEVER pass through UTF-8 replacement decoding or a text RPC.
    @MainActor private func persistRecord(_ original: ClashProvider, name: String, bytes: Data, loadText: Bool) async -> String? {
        guard !bytes.isEmpty else { return "规则集文件为空" }
        let current = clashProviderStore.provider(id: original.id) ?? original
        if current.label != name {
            for profile in profileStore.profiles where profile.kind != .custom {
                guard let path = profileStore.absolutePathForPreflight(profile),
                      let text = try? String(contentsOfFile: path, encoding: .utf8),
                      let parsed = try? YamlParser.parse(text), case .object(let top) = parsed,
                      case .object(let providers) = top["rule-providers"], providers[current.label] != nil else { continue }
                return "配置「\(profile.name)」直接定义了此名称，请先在该配置中修改引用后再重命名规则集"
            }
        }
        if let issue = RulesetRecordReferences.renameIssue(record: current, newName: name, records: clashProviderStore.providers) { return issue }
        var record = original
        let oldName = current.label
        record.label = name
        record.updatedAt = Date()
        do {
            try RulesetContentFiles.persist(bytes, record: record, store: clashProviderStore)
            if oldName != name {
                do {
                    try RulesetRecordReferences.rename(recordID: record.id, oldLabel: oldName, newName: name)
                } catch {
                    // Keep the old record label retryable if a profile could not
                    // persist; linked IDs allow the next attempt to heal any refs
                    // already written before the I/O failure.
                    try? clashProviderStore.saveContent(bytes, for: current)
                    throw error
                }
                removedCoreNames.insert(oldName)
            }
            removedCoreNames.remove(name)
            // Catch even an identical repeated apply failure, not just changed strings.
            profileStore.lastError = nil
            await profileStore.reapplyActiveForRuleProviderRecord(id: record.id, label: name)
            let applyError = profileStore.lastError
            var loadError: String?
            // sideLoad updates a core provider; it is not the library's create API.
            // New/unreferenced records are saved locally and become active when a
            // configuration links them. Never claim an unlinked record was applied.
            let existsInCore = ruleStore.ruleProviders.contains { $0.name == name }
            if loadText, existsInCore, !RulesetContentFiles.isBinary(bytes), let text = String(data: bytes, encoding: .utf8),
               client.mode == .sample || TunnelManager.shared.isRunning {
                do { try await client.providerSideLoad(name: name, data: text) }
                catch { loadError = error.localizedDescription }
            }
            await refreshLibrary()
            if let error = applyError ?? loadError { return "规则集已保存，但应用失败：\(error)" }
            return nil
        } catch { return "保存规则集失败：\(error.localizedDescription)" }
    }

    @MainActor private func saveOptions(record: ClashProvider, name: String, behavior: String, format: String) async -> String? {
        let current = clashProviderStore.provider(id: record.id) ?? record
        if let issue = RulesetImportValidation.nameIssue(name, existing: Set(items.map(\.name)), excluding: current.label) { return issue }
        if format == "mrs" && !["domain", "ipcidr"].contains(behavior) { return "MRS规则集请选择匹配原文件的domain或ipcidr行为" }
        if format == "domain-set" && behavior != "domain" { return "domain-set格式需要domain行为" }
        guard let url = ClashProviderStore.contentFileURL(for: current) else { return "App Group 容器不可用" }
        do {
            let bytes = try Data(contentsOf: url)
            var updated = current
            updated.behavior = behavior.isEmpty ? nil : behavior
            updated.format = format.isEmpty ? nil : format
            return await persistRecord(updated, name: name, bytes: bytes, loadText: false)
        } catch { return "读取规则集失败：\(error.localizedDescription)" }
    }

    private func presentFileImport() {
        FileImportPresenter.shared.present { url in handleProviderPickedFile(.success([url])) }
    }

    private func handleProviderPickedFile(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            // Read before leaving the security-scoped lifetime; keep original bytes.
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                guard !data.isEmpty else { throw RulesetLibraryError.message("规则集文件为空") }
                let name = RulesetImportValidation.uniqueName(url.deletingPathExtension().lastPathComponent, existing: Set(items.map(\.name)))
                let binary = RulesetContentFiles.isBinary(data) || url.pathExtension.lowercased() == "mrs"
                let format = binary ? "mrs" : RulesetContentFiles.textFormat(String(data: data, encoding: .utf8) ?? "")
                let record = ClashProvider(label: name, behavior: binary ? nil : "classical", format: format)
                Task { @MainActor in
                    isWorking = true
                    defer { isWorking = false }
                    banner = await persistRecord(record, name: name, bytes: data, loadText: !binary)
                }
            } catch { banner = "读取规则集文件失败：\(error.localizedDescription)" }
        case .failure(let error): banner = "选择规则集文件失败：\(error.localizedDescription)"
        }
    }

    @MainActor private func importProvidersFromURLs(_ urls: [URL], optionalName: String, batch: Bool) async -> RulesetURLImportResult {
        var failures: [String] = []
        var failedURLs: [URL] = []
        for url in urls {
            do {
                var request = URLRequest(url: url, timeoutInterval: 30)
                request.setValue("ConcordiOS", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                try RulesetContentStorage.validateDownload(data,
                    statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0,
                    contentType: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type"))
                // Re-import/retry the same URL updates its real record, never creates
                // duplicate rows after a successful disk save + failed live apply.
                let existing = clashProviderStore.providers.first { $0.url == url.absoluteString }
                let names = Set(items.map(\.name)).subtracting(existing.map { [$0.label] } ?? [])
                let requested = !batch && !optionalName.isEmpty ? optionalName : (existing?.label ?? url.deletingPathExtension().lastPathComponent)
                let name = RulesetImportValidation.uniqueName(requested, existing: names)
                let binary = RulesetContentFiles.isBinary(data) || url.pathExtension.lowercased() == "mrs"
                var record = existing ?? ClashProvider(label: name, url: url.absoluteString)
                if record.format == nil { record.format = binary ? "mrs" : RulesetContentFiles.textFormat(String(data: data, encoding: .utf8) ?? "") }
                if record.behavior == nil && !binary { record.behavior = "classical" }
                if let error = await persistRecord(record, name: name, bytes: data, loadText: !binary) {
                    throw RulesetLibraryError.message(error)
                }
            } catch {
                failedURLs.append(url)
                failures.append("\(url.lastPathComponent.isEmpty ? url.host ?? url.absoluteString : url.lastPathComponent)：\(error.localizedDescription)")
            }
        }
        return RulesetURLImportResult(error: failures.isEmpty ? nil : failures.joined(separator: "\n"), failedURLs: failedURLs)
    }

    @MainActor private func syncItems(_ selected: [RulesetLibraryItem]) async {
        isWorking = true
        defer { isWorking = false }
        var errors: [String] = []
        for item in selected {
            if let record = item.record, !record.url.isEmpty {
                do {
                    guard let updated = try await clashProviderStore.downloadContentIfStillExists(for: record) else { continue }
                    profileStore.lastError = nil
                    await profileStore.reapplyActiveForRuleProviderRecord(id: updated.id, label: updated.label)
                    if let error = profileStore.lastError { errors.append("\(item.name)：\(error)") }
                } catch { errors.append("\(item.name)：\(error.localizedDescription)") }
            } else if let provider = item.provider {
                do { try await ruleStore.updateProviderThrowing(provider) }
                catch { errors.append("\(item.name)：\(error.localizedDescription)") }
            }
        }
        await refreshLibrary()
        banner = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }

    private func ruleProviderUsers(record: ClashProvider) -> [String] {
        var users = customProfileStore.profiles.filter { custom in
            custom.rules.contains { $0.action == .ruleSet && $0.ruleProvider == record.label }
                || custom.ruleProviders.contains { $0.name == record.label || $0.linkedClashProviderId == record.id }
        }.map(\.name)
        for profile in profileStore.profiles {
            guard let path = profileStore.absolutePathForPreflight(profile),
                  let text = try? String(contentsOfFile: path, encoding: .utf8),
                  let doc = try? YamlParser.parse(text), case .object(let top) = doc,
                  case .object(let providers) = top["rule-providers"], providers[record.label] != nil else { continue }
            users.append(profile.name)
        }
        return users
    }

    private var deleteMessage: String {
        let names = pendingDeletes.map(\.name).joined(separator: "、")
        let users = Set(pendingDeletes.compactMap(\.record).flatMap { ruleProviderUsers(record: $0) }).sorted()
        return users.isEmpty ? "删除「\(names)」及其本地内容？" : "「\(names)」仍被\(users.joined(separator: "、"))使用。删除后这些配置会异常，引用不会被静默移除。确定删除吗？"
    }

    private func requestDelete(_ deleting: [RulesetLibraryItem]) {
        guard !deleting.isEmpty else { return }
        pendingDeletes = deleting
        showDeleteConfirmation = true
    }

    @MainActor private func deleteItems(_ deleting: [RulesetLibraryItem]) async {
        isWorking = true
        defer { isWorking = false }
        var errors: [String] = []
        for item in deleting {
            guard let record = item.record else { continue }
            clashProviderStore.delete(record)
            // The model's API is nonthrowing: verify its persisted result.
            if ClashProviderStore().provider(id: record.id) != nil {
                errors.append("删除「\(record.label)」失败：记录未能写入磁盘")
                continue
            }
            removedCoreNames.insert(record.label)
            if let provider = item.provider { removedCoreNames.insert(provider.name) }
            profileStore.lastError = nil
            await profileStore.reapplyActiveForRuleProviderRecord(id: record.id, label: record.label)
            if let error = profileStore.lastError { errors.append("删除「\(record.label)」后重新应用配置失败：\(error)") }
            selectedIDs.remove(item.id)
        }
        await refreshLibrary()
        banner = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }
}

private struct RulesetEditorDraft {
    let item: RulesetLibraryItem?
    let text: String
    let creationID = UUID()
}

private struct RulesetLibraryItem: Identifiable {
    let record: ClashProvider?
    let provider: ConcordProviderInfo?
    var id: String { record.map { "record:\($0.id.uuidString)" } ?? "core:\(provider?.name ?? "")" }
    var name: String { record?.label ?? provider?.name ?? "" }
    var isRemote: Bool { !(record?.url ?? "").isEmpty || provider?.vehicleType.lowercased() == "http" }
    var isBinary: Bool { (record?.format ?? provider?.format)?.lowercased() == "mrs" }
    var updatedAt: Date? { record?.updatedAt ?? provider?.updatedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) } }
    var contentURL: URL? {
        if let record { return ClashProviderStore.contentFileURL(for: record) }
        guard let path = provider?.path, !path.isEmpty else { return nil }
        return path.hasPrefix("/") ? URL(fileURLWithPath: path) : ConfigStore.sharedFileURL(name: path)
    }
}

private enum RulesetLibraryError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
}

private enum RulesetContentFiles {
    static func isBinary(_ bytes: Data) -> Bool {
        Array(bytes.prefix(4)) == [0x28, 0xb5, 0x2f, 0xfd] || bytes.contains(0) || String(data: bytes, encoding: .utf8) == nil
    }
    static func textFormat(_ text: String) -> String {
        text.range(of: "(?m)^\\s*payload\\s*:", options: .regularExpression) != nil ? "yaml" : "text"
    }
    static func persist(_ bytes: Data, record: ClashProvider, store: ClashProviderStore) throws {
        try store.saveContent(bytes, for: record)
    }
    static func writeExisting(_ bytes: Data, to url: URL) throws {
        guard let root = ConfigStore.sharedFileURL(name: "") else {
            throw RulesetLibraryError.message("App Group 容器不可用")
        }
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(prefix) else {
            throw RulesetLibraryError.message("规则集文件不在共享容器内，不能覆盖此路径")
        }
        try bytes.write(to: url, options: .atomic)
    }
}

// RULESET_VALIDATION_BEGIN
// Pure Foundation production code. Tests compile this explicitly delimited block,
// not a guessed substring ending at the first closing brace.
private enum RulesetImportValidation {
    struct InvalidInput: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    static func url(_ raw: String) throws -> URL {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw InvalidInput(message: "URL不能为空") }
        guard !value.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.union(.controlCharacters).contains($0) }),
              let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let result = components.url else { throw InvalidInput(message: "请输入有效的HTTP或HTTPS URL") }
        if let port = components.port, !(1...65535).contains(port) { throw InvalidInput(message: "URL端口无效") }
        return result
    }
    static func urls(_ text: String, batch: Bool) throws -> [URL] {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !lines.isEmpty else { throw InvalidInput(message: batch ? "请输入URL，每行一个" : "URL不能为空") }
        guard batch || lines.count == 1 else { throw InvalidInput(message: "多个URL请使用批量模式") }
        var result: [URL] = []
        var seen: Set<String> = []
        for (index, line) in lines.enumerated() {
            do {
                let value = try url(line)
                if seen.insert(value.absoluteString).inserted { result.append(value) }
            } catch { throw InvalidInput(message: batch ? "第\(index + 1)行：\(error.localizedDescription)" : error.localizedDescription) }
        }
        return result
    }
    static func nameIssue(_ raw: String, existing: Set<String>, excluding: String? = nil) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "请输入规则集名称" }
        if name.count > 128 { return "名称不能超过128个字符" }
        if name == "." || name == ".." || name.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) || "/\\,".unicodeScalars.contains($0)
        }) { return "名称不能包含斜杠、逗号或控制字符" }
        if name != excluding && existing.contains(name) { return "已存在同名规则集" }
        return nil
    }
    static func uniqueName(_ raw: String, existing: Set<String>) -> String {
        let stripped = raw.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !"/\\,".unicodeScalars.contains($0)
        }.map { String($0) }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = stripped.isEmpty || stripped == "." || stripped == ".." ? "ruleset" : String(stripped.prefix(120))
        if !existing.contains(stem) { return stem }
        var suffix = 2
        while existing.contains("\(stem)-\(suffix)") { suffix += 1 }
        return "\(stem)-\(suffix)"
    }
}
// RULESET_VALIDATION_END

private struct RulesetURLImportResult {
    let error: String?
    let failedURLs: [URL]
}

private struct RulesetURLImportSheet: View {
    let existingNames: Set<String>
    let onImport: ([URL], String, Bool) async -> RulesetURLImportResult
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var singleURL = ""
    @State private var batchURLs = ""
    @State private var batch = false
    @State private var error: String?
    @State private var invalidURL = false
    @State private var invalidName = false
    @State private var importing = false
    @FocusState private var focus: Field?
    private enum Field { case name, url, batch }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                UpstreamBarButton(systemName: "xmark", label: "关闭", whiteCircle: true) { dismiss() }.disabled(importing)
                Spacer(minLength: 0)
                Text(batch ? "批量导入" : "通过URL导入").font(.headline)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    Button(action: toggleMode) {
                        Image(systemName: batch ? "line.3.horizontal.decrease" : "text.badge.plus")
                            .frame(width: 40, height: 44)
                    }.accessibilityLabel(batch ? "切换单个URL导入" : "切换批量导入")
                    Button { Task { await submit() } } label: {
                        Group { if importing { ProgressView() } else { Image(systemName: "checkmark") } }
                            .frame(width: 40, height: 44)
                    }.accessibilityLabel("导入").disabled(importing)
                }
                .foregroundStyle(Color(.label))
                .background(ConcordTheme.cardBackground, in: Capsule())
                .disabled(importing)
            }
            if let error {
                UpstreamErrorBanner(message: error) { self.error = nil }
                    .accessibilityIdentifier("rulesetImportError")
            }
            if batch {
                ZStack(alignment: .topLeading) {
                    if batchURLs.isEmpty { Text("每行一个URL").foregroundStyle(.secondary).padding(.horizontal, 16).padding(.top, 14).allowsHitTesting(false) }
                    TextEditor(text: $batchURLs)
                        .scrollContentBackground(.hidden)
                        .focused($focus, equals: .batch)
                        .padding(10).frame(minHeight: 110, maxHeight: 160)
                        .accessibilityLabel("每行一个URL")
                        .accessibilityIdentifier("rulesetBatchURLs")
                }
                .background(invalidURL ? Color.red.opacity(0.14) : ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 26))
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Text("名称")
                        TextField("可选", text: $name).multilineTextAlignment(.trailing).focused($focus, equals: .name)
                            .accessibilityLabel("名称，可选")
                    }
                    .padding(.horizontal, 16).frame(minHeight: 52)
                    .background(invalidName ? Color.red.opacity(0.14) : Color.clear)
                    Divider().padding(.horizontal, 16)
                    HStack(spacing: 12) {
                        Text("URL")
                        TextField("必填", text: $singleURL).keyboardType(.URL).submitLabel(.go)
                            .multilineTextAlignment(.trailing).focused($focus, equals: .url)
                            .accessibilityLabel("URL，必填").accessibilityIdentifier("rulesetSingleURL")
                            .onSubmit { Task { await submit() } }
                    }
                    .padding(.horizontal, 16).frame(minHeight: 52)
                    .background(invalidURL ? Color.red.opacity(0.14) : Color.clear)
                }
                .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 26))
                .clipShape(RoundedRectangle(cornerRadius: 26))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 24)
        .background(ConcordTheme.pageBackground.ignoresSafeArea())
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .interactiveDismissDisabled(importing)
        .task { await Task.yield(); focus = .url }
        .onChange(of: singleURL) { _, _ in invalidURL = false }
        .onChange(of: batchURLs) { _, _ in invalidURL = false }
        .onChange(of: name) { _, _ in invalidName = false }
    }

    private func toggleMode() {
        if !batch && batchURLs.isEmpty { batchURLs = singleURL }
        if batch && singleURL.isEmpty { singleURL = batchURLs.components(separatedBy: .newlines).first ?? "" }
        batch.toggle(); error = nil; invalidURL = false; invalidName = false
        focus = batch ? .batch : .url
    }

    @MainActor private func submit() async {
        guard !importing else { return }
        error = nil; invalidURL = false; invalidName = false
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !batch && !cleanName.isEmpty, let issue = RulesetImportValidation.nameIssue(cleanName, existing: existingNames) {
            error = issue; invalidName = true; focus = .name; return
        }
        let urls: [URL]
        do { urls = try RulesetImportValidation.urls(batch ? batchURLs : singleURL, batch: batch) }
        catch { self.error = error.localizedDescription; invalidURL = true; focus = batch ? .batch : .url; return }
        importing = true
        let result = await onImport(urls, cleanName, batch)
        importing = false
        if let failure = result.error {
            error = failure
            if batch { batchURLs = result.failedURLs.map(\.absoluteString).joined(separator: "\n") }
        } else { dismiss() }
    }
}

private struct RulesetEmptyState: View {
    private let blue = Color(red: 0, green: 0.47, blue: 1)
    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle().fill(blue.opacity(0.13)).frame(width: 120, height: 120)
                RoundedRectangle(cornerRadius: 7).fill(blue.opacity(0.38))
                    .frame(width: 18, height: 18).rotationEffect(.degrees(18)).offset(x: 63, y: -61)
                Circle().fill(blue).frame(width: 8, height: 8).offset(x: -70, y: -47)
                RulesetEmptyWave().stroke(blue.opacity(0.38), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .frame(width: 28, height: 14).offset(x: -60, y: 65)
                RoundedRectangle(cornerRadius: 12).fill(blue).frame(width: 55, height: 49)
                VStack(spacing: 5) {
                    ForEach(0..<3) { _ in
                        HStack(spacing: 5) {
                            Circle().fill(Color.white.opacity(0.8)).frame(width: 5, height: 5)
                            Capsule().fill(Color.white.opacity(0.8)).frame(width: 22, height: 4)
                        }
                    }
                }
            }
            .frame(width: 168, height: 160)
            .accessibilityHidden(true)
            Text("暂无规则集").font(.system(size: 17, weight: .medium)).foregroundStyle(Color(.label))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("rulesetsEmptyState")
    }
}

private struct RulesetEmptyWave: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: rect.height))
            p.addCurve(to: CGPoint(x: rect.width, y: 0), control1: CGPoint(x: rect.width * 0.24, y: -rect.height), control2: CGPoint(x: rect.width * 0.6, y: rect.height * 2))
        }
    }
}

private struct RulesetRecordOptionsSheet: View {
    let record: ClashProvider
    let onSave: (String, String, String) async -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var behavior = ""
    @State private var format = ""
    @State private var error: String?
    @State private var saving = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称", text: $name)
                    LabeledContent("状态", value: "已保存到规则集库")
                    Text("保存不会自动创建路由规则。可在规则集长按菜单中选择“添加到配置”，再在配置中添加RULE-SET规则及目标。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !record.url.isEmpty {
                        LabeledContent("URL", value: record.url)
                        ShareLink(item: record.url) { Label("分享链接", systemImage: "square.and.arrow.up") }
                    }
                    Picker("行为", selection: $behavior) {
                        Text("自动").tag(""); Text("classical").tag("classical"); Text("domain").tag("domain"); Text("ipcidr").tag("ipcidr")
                    }
                    Picker("格式", selection: $format) {
                        Text("自动").tag(""); Text("YAML").tag("yaml"); Text("文本").tag("text"); Text("MRS").tag("mrs"); Text("domain-set").tag("domain-set")
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .scrollContentBackground(.hidden).background(ConcordTheme.pageBackground)
            .navigationTitle("规则集选项").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        guard !saving else { return }
                        saving = true
                        Task { @MainActor in
                            error = await onSave(name.trimmingCharacters(in: .whitespacesAndNewlines), behavior, format)
                            saving = false
                            if error == nil { dismiss() }
                        }
                    } label: { if saving { ProgressView() } else { Image(systemName: "checkmark") } }.disabled(saving)
                }
            }
            .task { name = record.label; behavior = record.behavior ?? ""; format = record.format ?? "" }
        }
        .interactiveDismissDisabled(saving)
    }
}

private struct RulesetStoredPreview: View {
    let item: RulesetLibraryItem
    @Environment(\.dismiss) private var dismiss
    @State private var text: String?
    @State private var details = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(details).font(.footnote).foregroundStyle(.secondary)
                    if let text { Text(text).font(.system(.footnote, design: .monospaced)).textSelection(.enabled) }
                    if let url = item.contentURL { ShareLink(item: url) { Label("导出原始文件", systemImage: "square.and.arrow.up") } }
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(ConcordTheme.pageBackground)
            .navigationTitle(item.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .task {
                do {
                    guard let url = item.contentURL else { throw RulesetLibraryError.message("文件路径不可用") }
                    let bytes = try Data(contentsOf: url)
                    let binary = item.isBinary || RulesetContentFiles.isBinary(bytes)
                    details = "\(binary ? "二进制规则集" : "文本规则集") · \(ByteCountFormatter.string(fromByteCount: Int64(bytes.count), countStyle: .file))"
                    if !binary { text = String(data: bytes, encoding: .utf8) }
                } catch { details = "读取规则集失败：\(error.localizedDescription)" }
            }
        }
    }
}

// Keep record identity, linked provider refs, RULE-SET rules and both DNS policy
// maps together on rename. A label collision must fail BEFORE any disk mutation.
private enum RulesetRecordReferences {
    static func renameIssue(record: ClashProvider, newName: String, records: [ClashProvider]) -> String? {
        if let issue = RulesetImportValidation.nameIssue(newName, existing: Set(records.filter { $0.id != record.id }.map(\.label))) { return issue }
        guard newName != record.label else { return nil }
        for custom in CustomProfileStore.shared.profiles {
            let localNames = custom.ruleProviders.filter { $0.linkedClashProviderId == record.id }.map(\.name)
            guard let localName = localNames.first else { continue }
            if Set(localNames).count > 1 { return "配置「\(custom.name)」以多个名称引用此规则集，请先统一名称" }
            if custom.ruleProviders.contains(where: { $0.name == newName && $0.name != localName }) {
                return "配置「\(custom.name)」已存在规则集「\(newName)」"
            }
            let healsOldLabel = record.label != localName && !custom.ruleProviders.contains { $0.name == record.label }
            let oldNames = healsOldLabel ? [localName, record.label] : [localName]
            for policy in [custom.overrides.dns.nameserverPolicy, custom.overrides.dns.proxyServerNameserverPolicy].compactMap({ $0 }) {
                var plannedKeys: Set<String> = []
                for key in policy.keys {
                    var renamedKey = key
                    for old in oldNames { renamedKey = renamedList(renamedKey, oldName: old, newName: newName) }
                    if !plannedKeys.insert(renamedKey).inserted { return "配置「\(custom.name)」重命名后DNS策略键会冲突" }
                    for old in oldNames {
                        let renamed = renamedList(key, oldName: old, newName: newName)
                        if renamed != key, policy[renamed] != nil { return "配置「\(custom.name)」的DNS策略已存在「\(renamed)」" }
                    }
                }
            }
            if let proposed = RulesetReferenceMutation.renamed(custom, recordID: record.id, oldLabel: record.label, newName: newName),
               let issue = RulesetReferenceMutation.newValidationIssues(before: custom, after: proposed).first {
                return "配置「\(custom.name)」重命名校验失败：\(issue.message)"
            }
        }
        return nil
    }

    static func rename(recordID: UUID, oldLabel: String, newName: String) throws {
        var planned: [CustomProfile] = []
        for custom in CustomProfileStore.shared.profiles {
            guard let proposed = RulesetReferenceMutation.renamed(custom, recordID: recordID, oldLabel: oldLabel, newName: newName) else { continue }
            if let issue = RulesetReferenceMutation.newValidationIssues(before: custom, after: proposed).first {
                throw RulesetLibraryError.message("配置「\(custom.name)」重命名校验失败：\(issue.message)")
            }
            planned.append(proposed)
        }
        // Validate ALL proposed profiles before the first profile write.
        for custom in planned {
            CustomProfileStore.shared.updateProfile(custom)
            guard CustomProfileStore().profile(id: custom.id) == CustomProfileStore.shared.profile(id: custom.id) else {
                throw RulesetLibraryError.message("规则集已保存，但配置「\(custom.name)」的重命名引用未能写入磁盘")
            }
        }
    }

    private static func renamedList(_ text: String, oldName: String, newName: String) -> String {
        RulesetReferenceMutation.renamedList(text, oldName: oldName, newName: newName)
    }
}

// RULESET_REFERENCE_MUTATION_BEGIN
// Uses the real Foundation model and its validate() API; no Store/App Group access.
private enum RulesetReferenceMutation {
    static func renamed(_ original: CustomProfile, recordID: UUID, oldLabel: String, newName: String) -> CustomProfile? {
        let localNames = original.ruleProviders.filter { $0.linkedClashProviderId == recordID }.map(\.name)
        guard Set(localNames).count <= 1, let localName = localNames.first else { return nil }
        var custom = original
        for index in custom.ruleProviders.indices where custom.ruleProviders[index].name == localName {
            custom.ruleProviders[index].name = newName
        }
        renameReferences(in: &custom, oldName: localName, newName: newName)
        if oldLabel != localName, !custom.ruleProviders.contains(where: { $0.name == oldLabel }) {
            renameReferences(in: &custom, oldName: oldLabel, newName: newName)
        }
        return custom
    }

    static func newValidationIssues(before: CustomProfile, after: CustomProfile) -> [CustomProfileIssue] {
        // Unrelated pre-existing problems must not prevent a safe rename.
        let existing = before.validate()
        return after.validate().filter { !existing.contains($0) }
    }

    private static func renameReferences(in custom: inout CustomProfile, oldName: String, newName: String) {
        for index in custom.rules.indices where custom.rules[index].action == .ruleSet && custom.rules[index].ruleProvider == oldName {
            custom.rules[index].ruleProvider = newName
        }
        for subIndex in custom.subRules.indices {
            for ruleIndex in custom.subRules[subIndex].rules.indices
            where custom.subRules[subIndex].rules[ruleIndex].action == .ruleSet
                && custom.subRules[subIndex].rules[ruleIndex].ruleProvider == oldName {
                custom.subRules[subIndex].rules[ruleIndex].ruleProvider = newName
            }
        }
        if let policy = custom.overrides.dns.nameserverPolicy {
            custom.overrides.dns.nameserverPolicy = Dictionary(policy.map { (renamedList($0.key, oldName: oldName, newName: newName), $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        if let policy = custom.overrides.dns.proxyServerNameserverPolicy {
            custom.overrides.dns.proxyServerNameserverPolicy = Dictionary(policy.map { (renamedList($0.key, oldName: oldName, newName: newName), $0.value) }, uniquingKeysWith: { first, _ in first })
        }
    }

    static func renamedList(_ text: String, oldName: String, newName: String) -> String {
        guard text.lowercased().hasPrefix("rule-set:") else { return text }
        let prefix = String(text.prefix("rule-set:".count))
        let parts = text.dropFirst("rule-set:".count).split(separator: ",", omittingEmptySubsequences: false).map { part -> String in
            guard part.trimmingCharacters(in: .whitespaces) == oldName else { return String(part) }
            return String(part.prefix(while: { $0.isWhitespace })) + newName + String(part.reversed().prefix(while: { $0.isWhitespace }).reversed())
        }
        return prefix + parts.joined(separator: ",")
    }
}

// RULESET_REFERENCE_MUTATION_END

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
                // v0.2.239 (X4): the red lastError line is DELETED
                // (all four sections) — upstream resources.dart has
                // no such line and the video shows none (user video
                // f_003/f_004: "VPN 隧道未运行…" under a loaded Geo
                // section; "全部帮我修复"). A sync failure still
                // surfaces via the grey actionMessage above and the
                // update-all banner, so nothing is lost silently.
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
                // v0.2.239 (X4): red lastError line deleted (see
                // iconSetsSection) — no such line upstream / in video.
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
                // v0.2.239 (X4): red lastError line deleted (see
                // iconSetsSection).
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
                // v0.2.239 (X4): red lastError line deleted (see
                // iconSetsSection).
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
