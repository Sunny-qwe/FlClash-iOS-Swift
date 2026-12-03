import SwiftUI

// MARK: - About (FlClash: AboutView)

struct AboutView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.openURL) private var openURL
    @State private var logoTaps = 0
    /// A-M6: the 5-tap developer-mode count resets when taps are
    /// more than 1 s apart (upstream _logoTapTimer).
    @State private var lastLogoTap: Date?
    /// A-M5 (v0.2.136): upstream shows a success banner on
    /// entering developer mode (about.dart onEnterDeveloperMode →
    /// dialogs.showBanner(developerModeEnableTip, success)). The
    /// token supersedes a stale auto-hide when the banner is
    /// re-triggered before the previous hide fires.
    @State private var showDevModeBanner = false
    @State private var devModeBannerToken = 0

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.24"
    }

    /// A-M1: the real app icon from the bundle's CFBundlePrimaryIcon
    /// files (largest first); nil when the bundle carries no icon
    /// (the globe placeholder is the fallback).
    private var appIconImage: UIImage? {
        guard let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
              let files = primary["CFBundleIconFiles"] as? [String] else { return nil }
        for name in files.reversed() {
            if let image = UIImage(named: name) { return image }
        }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Hero (upstream _AboutHero): logo / name / version
                // pill / GPL-3.0 pill / desc. (v0.2.249: the
                // 检查更新 button and the 更新 section are deleted
                // with the whole update check, per user decision
                // 2026-12-03 — no update checking in this app.)
                VStack(spacing: 12) {
                    Button {
                        // A-M6: taps more than 1 s apart restart the
                        // count instead of accumulating across the
                        // whole session.
                        let now = Date()
                        if let last = lastLogoTap, now.timeIntervalSince(last) > 1 {
                            logoTaps = 1
                        } else {
                            logoTaps += 1
                        }
                        lastLogoTap = now
                        if logoTaps >= 5 {
                            // v0.2.136 (A-M5): upstream shows a
                            // success banner here, not silence
                            // (about.dart: dialogs.showBanner
                            // (developerModeEnableTip, success)).
                            settingsStore.developerMode = true
                            settingsStore.save()
                            logoTaps = 0
                            devModeBannerToken += 1
                            let token = devModeBannerToken
                            showDevModeBanner = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                guard token == self.devModeBannerToken else { return }
                                self.showDevModeBanner = false
                            }
                        }
                    } label: {
                        // A-M1: upstream hero logo is the full 96pt
                        // icon (about.dart:152-157, _logoSize = 96);
                        // the globe placeholder only when the
                        // bundle has no icon.
                        ZStack {
                            if let icon = appIconImage {
                                // v0.2.192 (A4): upstream about.dart
                                // :152-157 — the hero logo is the
                                // full 96pt icon, not 68pt inside
                                // a 96pt frame.
                                Image(uiImage: icon)
                                    .resizable()
                                    .frame(width: 96, height: 96)
                                    .clipShape(RoundedRectangle(cornerRadius: 22))
                            } else {
                                RoundedRectangle(cornerRadius: 22)
                                    .fill(ConcordTheme.accent)
                                    .frame(width: 96, height: 96)
                                Image(systemName: "globe")
                                    .font(.system(size: 44, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 96, height: 96)
                    }
                    // v0.2.218 P2-7: upstream's logo is a bare
                    // GestureDetector — no visual feedback on tap,
                    // only the 5-tap count into developer mode.
                    // .plain keeps the Button (same action, same
                    // 96pt hit area) with zero press feedback; the
                    // counting logic above is untouched.
                    .buttonStyle(.plain)
                    Text("Lumen")
                        .font(.title2.bold())
                    HStack(spacing: 8) {
                        // A-D3: the version pill is the primary
                        // colour with on-primary text; the GPL pill
                        // is the raised card surface.
                        Text("v\(version)")
                            .font(.footnote.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(ConcordTheme.accent, in: Capsule())
                            .foregroundStyle(.white)
                        Text("GPL-3.0")
                            .font(.footnote.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(ConcordTheme.cardBackground, in: Capsule())
                            .shadow(color: .black.opacity(0.06), radius: 2, x: 0, y: 1)
                    }
                    // A-D5 (v0.2.136): upstream uses the localised
                    // desc string (about.dart _AboutHero), not a
                    // hardcoded sentence.
                    Text("about.desc".l10n)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 40)

                // v0.2.138 (user decision 2026-11-26): the
                // contributor section is GONE — no original-developer
                // info, no contributor rows. The app's author is the
                // user themself: name + GitHub only, no email or other
                // contact detail. This 开发者 section replaces
                // upstream's 其他贡献者 section.
                UpstreamCardSection(header: "开发者") {
                    aboutLink(
                        title: "樹小沢",
                        urlString: "https://github.com/Sunny-qwe",
                        icon: "person"
                    )
                }
                UpstreamCardSection(header: "更多") {
                    aboutLink(
                        title: "项目主页",
                        urlString: "https://github.com/Sunny-qwe/FlClash-iOS-Swift",
                        icon: "chevron.left.forwardslash.chevron.right"
                    )
                    UpstreamDivider()
                    aboutLink(
                        title: "核心仓库 (chen08209/concord)",
                        urlString: "https://github.com/chen08209/concord",
                        icon: "cpu"
                    )
                    UpstreamDivider()
                    aboutLink(
                        title: "FlClash Telegram 频道",
                        urlString: "https://t.me/FlClash",
                        icon: "paperplane"
                    )
                }
            }
            .padding(.horizontal, 16)
            // v0.2.66: tab-bar clearance for pushed pages.
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "关于")
        // A-M5 (v0.2.136): the developer-mode success banner —
        // a transient top toast, auto-hidden after 2 s.
        .overlay(alignment: .top) {
            if showDevModeBanner {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("developerModeEnableTip".l10n)
                        .font(.footnote)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
                .shadow(radius: 8)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: showDevModeBanner)
    }

    /// A-M4: a link row with a 40x40 raised badge tile leading,
    /// the URL (without scheme, as upstream's label) as subtitle,
    /// and the external-link glyph (upstream AboutView's link
    /// rows, about.dart:236-257 _LinkBadge: 40pt tile, raised
    /// surface, 20pt glyph in onSurfaceVariant). v0.2.192 (A3)
    /// restores the badge tile the v0.2.159 restyle replaced
    /// with a plain row icon.
    private func aboutLink(title: String, urlString: String, icon: String) -> some View {
        // v0.2.216 P1-11: the whole row is a Button with Ink (was
        // a Link — same destination, opened through the SwiftUI
        // openURL environment so no UIKit import is needed).
        Button {
            if let url = URL(string: urlString) {
                _ = openURL(url)
            }
        } label: {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(ConcordTheme.tonalFill)
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(Color(.label))
                    Text(urlString.replacingOccurrences(of: "https://", with: ""))
                        .font(.subheadline)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(UpstreamInkButtonStyle())
    }
}

