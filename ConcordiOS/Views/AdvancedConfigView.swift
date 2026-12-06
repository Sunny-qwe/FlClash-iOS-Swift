import SwiftUI

// MARK: - Advanced config hub (FlClash: Tools -> 进阶配置)
// Upstream advanced.dart, v0.2.159: THREE cards, no per-row
// subtitles except the MITM counts:
//   [网络 / DNS / 附加规则 / 脚本]            (no header)
//   自定义 [代理 / 规则集 / 筛选 / 图标集]
//   MITM [HTTPS 解密 toggle / 模块 / 主机名 / 选项]
// 模块 / 主机名 show "无" as the SUBTITLE when empty (upstream
// mitm_modules.dart:182 / mitm.dart:600), "N 项" as the subtitle
// otherwise; 主机名 shows "N 条中 M 条无效" when some are invalid
// (mitm.dart:600-604). There is NO "编辑配置 (YAML)" row upstream —
// the editor opens from profile edit/preview, provider and script
// edit (profiles/edit.dart:215 etc.), which our app already has —
// so the row is gone from this page (v0.2.159).

struct AdvancedConfigView: View {
    /// Navigate through the Tools page's single NavigationStack —
    /// no nested stacks. Used for the rows whose destinations are
    /// ToolsDestination cases; the MITM rows navigate directly
    /// with NavigationLink (same stack).
    let navigate: (ToolsDestination) -> Void

    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var moduleStore: MitmModuleStore

    private var moduleSubtitle: String {
        moduleStore.modules.isEmpty ? "common.none".l10n : String(format: "common.count.rows".l10n, "\(moduleStore.modules.count)")
    }

    private var hostnameSubtitle: String {
        let names = settingsStore.mitmHostnames
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if names.isEmpty { return "common.none".l10n }
        let invalid = names.filter { !MitmHostnameEditorView.isValidHostname($0) }.count
        if invalid > 0 { return String(format: "advanced.hostnames.invalid".l10n, "\(names.count)", "\(invalid)") }
        return String(format: "common.count.rows".l10n, "\(names.count)")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                UpstreamCardSection(header: nil) {
                    UpstreamNavRow(icon: "key", title: "advanced.network".l10n) { navigate(.advancedNetwork) }
                    UpstreamDivider()
                    UpstreamNavRow(icon: "server.rack", title: "DNS") { navigate(.advancedDns) }
                    UpstreamDivider()
                    UpstreamNavRow(icon: "list.bullet.rectangle", title: "advanced.rules".l10n) { navigate(.advancedRules) }
                    UpstreamDivider()
                    UpstreamNavRow(icon: "chevron.left.forwardslash.chevron.right", title: "advanced.scripts".l10n) { navigate(.advancedScripts) }
                }
                UpstreamCardSection(header: "advanced.custom".l10n) {
                    UpstreamNavRow(icon: "globe", title: "advanced.proxies".l10n) { navigate(.advancedProxies) }
                    UpstreamDivider()
                    UpstreamNavRow(icon: "archivebox", title: "settings.ruleProviders".l10n) { navigate(.advancedProviders) }
                    UpstreamDivider()
                    UpstreamNavRow(icon: "line.3.horizontal.decrease", title: "advanced.filters".l10n) { navigate(.advancedFilters) }
                    UpstreamDivider()
                    UpstreamNavRow(icon: "photo.on.rectangle.angled", title: "advanced.iconSets".l10n) { navigate(.iconSets) }
                }
                UpstreamCardSection(header: "MITM") {
                    HStack(spacing: 16) {
                        UpstreamRowIcon(systemName: "lock.open")
                        // FlClash MitmEnableItem (mitm.dart:538-581):
                        // enabling asks for confirmation and
                        // auto-generates a CA when none exists — the
                        // shared toggle, same as the certificate page.
                        MitmEnableToggle()
                            .disabled(!settingsStore.mitmAvailable)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 56)
                    UpstreamDivider()
                    NavigationLink {
                        MitmModulesView().concordNavBarBackground().modifier(FullScreenDragBack())
                    } label: {
                        UpstreamNavRowContent(icon: "puzzlepiece", title: "advanced.modules".l10n, subtitle: moduleSubtitle)
                    }
                    .buttonStyle(RowOpenMorphButtonStyle())
                    UpstreamDivider()
                    NavigationLink {
                        MitmHostnameEditorView().concordNavBarBackground().modifier(FullScreenDragBack())
                    } label: {
                        UpstreamNavRowContent(icon: "scope", title: "advanced.hostnames".l10n, subtitle: hostnameSubtitle)
                    }
                    .buttonStyle(RowOpenMorphButtonStyle())
                    UpstreamDivider()
                    NavigationLink {
                        MitmOptionsView().concordNavBarBackground().modifier(FullScreenDragBack())
                    } label: {
                        UpstreamNavRowContent(icon: "slider.horizontal.3", title: "advanced.options".l10n)
                    }
                    .buttonStyle(RowOpenMorphButtonStyle())
                }
                // v0.2.246: upstream's MITM footer
                // (mitmAndroidRootDesc) is Android-only —
                // advanced.dart sets the footer to `isAndroid ?
                // mitmAndroidRootDesc : null`, so iOS shows no
                // footer under this card.
            }
            .padding(.horizontal, 16)
            // Native navigation owns the top safe area. Keep a small
            // content gap, not a 40pt fake extension of the old bar;
            // never scroll the first row beneath the navigation title.
            .padding(.top, 12)
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "tools.advanced".l10n)
    }
}
