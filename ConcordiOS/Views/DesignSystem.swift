import SwiftUI
import UIKit

// MARK: - Design system (reference screenshots IMG_1082 / IMG_103)
// One visual language for the whole app, matching the reference
// dashboard: theme-tinted page and cards (FlClash Material 3 seeded
// scheme — surfaces are light tints of the accent colour), big
// rounded corners and a soft shadow, blue #007AFF accent by default,
// big bold numbers, pale capsule badges. Only the look changed here — no data logic lives
// in this file (except the local intranet-IP read, which is device
// info, not core data).
//
// Typography standard (v0.2.34 font unification; grounded in the
// four tab roots — Dashboard, Proxies, Config, Tools — and the
// screenshots IMG_1132–1135). The app root sets a 17pt body font
// (ConcordiOSApp: .environment(\.font, fontStore.rootFont)), so any
// Text without an explicit font renders at 17pt regular — that is
// why sub-pages built from plain List/Form/Section looked bigger
// than the first-level pages. Sub-pages fix it with a container
// font on their outermost List/Form — .font(.footnote.weight(.semibold))
// (v0.2.50: was .font(.system(size: 13, weight: .semibold)); the fixed
// size ignored the global text size, the footnote token is the same
// 13pt at default scale and scales with it) — which propagates to rows,
// TextFields, Buttons and section headers, while explicit fonts on
// individual elements override it:
//   - Pushed-page nav title: system .inline (17 semibold, default);
//     .largeTitle kept where already used (DNS 查询 mirrors Proxies).
//   - Section header: 13 semibold, secondary grey.
//   - Row label / primary text (settings row, nav row, Toggle /
//     Picker label, Button row, TextField input): 13 semibold.
//   - Row value / secondary text: 13 regular.
//   - Row icon (SF Symbol): 18 regular.
//   - Card title inside a card: 14 semibold (Proxies) / 12 semibold
//     (Dashboard CardTitleRow).
//   - Footnote / explainer / message / error: 10 (Diagnostics uses
//     .footnote = 13, also in range); section footers: explicit 13
//     regular (the root font would otherwise make them 17).
//   - Caption / badge / chip / timestamp: 10 (semibold for chips).
//   - Small secondary: 11.
//   - Named-entity primary: profile / group / provider / dialer
//     names 17 semibold (Profiles lineage); group names 15
//     (Proxies); node names 13 regular (Proxies); provider names 13
//     regular (ProvidersView).
//   - Mono / code text: keep .body / .caption mono.
//   - Large display numbers / titles: keep (Dashboard 21 bold,
//     Tools title 18 bold, hero titles 17 bold).
//   - Leave alone (system-styled): alert text, ContentUnavailableView,
//     Picker .tag option texts, Menu / context-menu items, toolbar
//     buttons, segmented Picker option labels.
//   - Known trade-off: LabeledContent label AND value both become
//     13 semibold under a container font (values ideally 13 regular,
//     but they cannot be separated without restructuring ~100 sites);
//     strictly closer to the first-level row style than 17 regular.

// MARK: - Pinned upstream default light palette
// FlClash deba70d / prism_ui cae9a43: #007AFF seed, vivid, light,
// no wallpaper tint or glass. Values are resolved upstream HCT roles,
// not approximations sampled from screenshots. Other accents/dark modes
// keep their existing behavior; changing the palette never rewrites settings.
enum UpstreamLightPalette {
    static let primary: UInt32 = 0x007AFF
    static let page: UInt32 = 0xEFEDF0
    static let surfaceBright: UInt32 = 0xFCF8F9
    static let onSurface: UInt32 = 0x181C23
    static let onSurfaceVariant: UInt32 = 0x414755
    static let surfaceContainerHighest: UInt32 = 0xE4E2E4
    static let outline: UInt32 = 0x717786

    static func color(_ rgb: UInt32) -> Color {
        Color(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255,
              green: Double((rgb >> 8) & 0xFF) / 255,
              blue: Double(rgb & 0xFF) / 255, opacity: 1)
    }
}

enum ConcordTheme {
    /// Only the pinned default seed/style uses these pre-resolved HCT roles.
    /// Do not apply blue-seed results to a user-selected custom colour/style.
    static var usesUpstreamDefaultPalette: Bool {
        isDefaultBlueTheme && ThemeStore.shared.colorStyle == .vivid
    }

    /// Upstream surfaceContainer in the default light scheme. Existing dark,
    /// pure-black and custom-colour behavior is intentionally retained.
    static var pageBackground: Color {
        if ThemeStore.shared.pureBlack && ThemeStore.shared.isDark { return .black }
        if ThemeStore.shared.isDark {
            return Color.black.mixed(with: accent, amount: 0.08)
        }
        if usesUpstreamDefaultPalette { return UpstreamLightPalette.color(UpstreamLightPalette.page) }
        if ThemeStore.shared.accent == .magenta {
            return Color.white.mixed(with: accent, amount: 0.16)
        }
        return Color(.systemGroupedBackground)
    }
    /// Upstream surfaceBright (#FCF8F9) for default light cards/menus.
    /// Existing custom-accent tinting and dark surfaces remain available.
    static var cardBackground: Color {
        if ThemeStore.shared.pureBlack && ThemeStore.shared.isDark {
            return Color(red: 0.11, green: 0.11, blue: 0.12)
        }
        if ThemeStore.shared.isDark {
            return Color(red: 0.11, green: 0.11, blue: 0.12).mixed(with: accent, amount: 0.08)
        }
        if usesUpstreamDefaultPalette { return UpstreamLightPalette.color(UpstreamLightPalette.surfaceBright) }
        if isDefaultBlueTheme { return Color.white }
        return Color.white.mixed(with: accent, amount: 0.05)
    }
    /// Form-sheet surface (v0.2.233): upstream's sheet colour
    /// #FCF8F9 in light mode (DNS video sheet audit); dark mode
    /// follows the dark card colour, like cardBackground.
    static var sheetBackground: Color {
        if ThemeStore.shared.isDark {
            return Color(red: 0.11, green: 0.11, blue: 0.12)
        }
        return UpstreamLightPalette.color(UpstreamLightPalette.surfaceBright)
    }
    /// Foreground on a filled primary button; white is intentional, not a surface.
    static let onPrimary: Color = .white
    /// Primary text/icon role. Keep native labels outside the pinned light theme.
    static var onSurface: Color {
        if !ThemeStore.shared.isDark && usesUpstreamDefaultPalette {
            return UpstreamLightPalette.color(UpstreamLightPalette.onSurface)
        }
        return Color(.label)
    }
    /// Editor chrome uses a theme role without coupling the reusable surface
    /// to theme preferences. Keep native secondaryLabel for other schemes.
    static var editorSecondaryLabel: Color {
        if !ThemeStore.shared.isDark && usesUpstreamDefaultPalette {
            return onSurfaceVariant
        }
        return Color(.secondaryLabel)
    }
    /// Disabled editor actions retain a visibly weaker foreground, not an
    /// enabled-looking secondary icon; other themes keep native disabled ink.
    static var editorDisabledForeground: Color {
        if !ThemeStore.shared.isDark && usesUpstreamDefaultPalette {
            return onSurface.opacity(0.38)
        }
        return Color(.secondaryLabel)
    }
    /// Main card corner radius.
    static let cardRadius: CGFloat = 28
    /// Inner panel corner radius (speed halves, mode pills).
    static let panelRadius: CGFloat = 20
    /// Primary accent — the theme's accent colour (default blue
    /// #007AFF). Read from ThemeStore so a theme change recolours
    /// every page that uses it.
    static var accent: Color { ThemeStore.shared.accentColor }
    /// Series 3 (v0.2.146, D-42/D-18): the memory bar's extension
    /// leg and any third chart series — MuYu style.dart
    /// series3 = tertiary at 45% alpha blended over the card.
    /// Tertiary = the accent hue shifted ~+30° (blue → teal,
    /// magenta → purple), so the third leg reads as a distinct
    /// family member of the theme rather than a fixed colour.
    /// The hue is read off the accent's UIColor; when it cannot
    /// be (greyscale monochrome style) it falls back to the
    /// accent itself at 45% — the same series2 value, still
    /// theme-following and never a hardcoded colour.
    static var series3: Color {
        let uiColor = UIColor(accent)
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        guard uiColor.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha),
              saturation > 0.05 else {
            return accent.opacity(0.45)
        }
        let shifted = UIColor(hue: (hue + 0.083).truncatingRemainder(dividingBy: 1),
                              saturation: saturation,
                              brightness: brightness,
                              alpha: 1)
        return Color(shifted).opacity(0.45)
    }
    /// The next surface below a bright card: surfaceContainer (#EFEDF0).
    /// Custom themes and dark mode retain their existing semantic fills.
    static var softFill: Color {
        if ThemeStore.shared.isDark {
            return Color(.secondarySystemFill)
        }
        if usesUpstreamDefaultPalette { return UpstreamLightPalette.color(UpstreamLightPalette.page) }
        if isDefaultBlueTheme { return Color.white }
        return Color.white.mixed(with: accent, amount: 0.08)
    }
    /// Upstream TonalButtonGroup uses raisedSurfaceLevel: surfaceContainer.
    static var tonalFill: Color {
        if ThemeStore.shared.isDark {
            return Color(.secondarySystemFill)
        }
        if usesUpstreamDefaultPalette { return UpstreamLightPalette.color(UpstreamLightPalette.page) }
        if isDefaultBlueTheme { return Color(.systemGray5) }
        return Color.white.mixed(with: accent, amount: 0.08)
    }
    /// Success container pair (v0.2.192, D4): upstream's
    /// `successContainer` / `onSuccessContainer` are tones 90/30
    /// (light) and 30/90 (dark) of a fixed green palette seeded
    /// from #4CAF50 (`color.dart:227,329-331`) — NOT the theme
    /// accent. Used by the Dashboard only-core-running button
    /// (`_RunningCoreButton`).
    static var successContainer: Color {
        if ThemeStore.shared.isDark {
            return Color(red: 0.11, green: 0.37, blue: 0.13)
        }
        return Color(red: 0.85, green: 0.95, blue: 0.87)
    }
    static var onSuccessContainer: Color {
        if ThemeStore.shared.isDark {
            return Color(red: 0.85, green: 0.95, blue: 0.87)
        }
        return Color(red: 0.11, green: 0.37, blue: 0.13)
    }
    /// v0.2.82: true when the theme is the DEFAULT blue (the blue
    /// the user starts on) with no custom accent hex. The MuYu
    /// light-tint designs (upload curve) apply to every OTHER
    /// accent colour; the default blue keeps its current look
    /// exactly. (The tab-bar capsule used to be in this list too,
    /// but v0.2.103 makes it light-tint in every theme — MuYu
    /// IMG_1281 shows a light pill with a blue icon even in the
    /// blue theme — so it no longer depends on this flag.)
    static var isDefaultBlueTheme: Bool {
        ThemeStore.shared.accent == .blue && ThemeStore.shared.customAccentHex == nil
    }
    /// Resting default light lens is the next surface, #EFEDF0.
    /// Non-default themes retain their previous neutral lens; dark stays visible.
    static var tabSelectedFill: Color {
        if !ThemeStore.shared.isDark && usesUpstreamDefaultPalette {
            return UpstreamLightPalette.color(UpstreamLightPalette.page)
        }
        return Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.tertiarySystemFill
                : UIColor(red: 237.0 / 255, green: 235.0 / 255, blue: 238.0 / 255, alpha: 1)
        })
    }
    /// Selected-tab icon/label colour in the floating bar
    /// (v0.2.103): ALWAYS the solid accent on the light-tint
    /// capsule, in every theme including the default blue — same
    /// MuYu IMG_1281 evidence as tabSelectedFill (the v0.2.82
    /// white-on-solid-capsule case for default blue is removed).
    static var tabSelectedForeground: Color {
        accent
    }
    /// Neutral unselected destinations remain legible in light/dark themes.
    static var tabUnselected: Color { onSurfaceVariant }
    /// Bottom content clearance for the floating tab bar (v0.2.59,
    /// IMG_1191): the total bottom padding every tab-page scroll
    /// view must carry so its last row can scroll fully above the
    /// bar. The ScrollViews' automatic bottom inset is only the
    /// 34pt home-indicator safe area — the root safeAreaInset does
    /// not reach them through the sliding container's
    /// GeometryReader — so at max scroll the content bottom sits
    /// at 844 − 34 = 810 and a last row ends at 810 − padding.
    /// v0.2.109: the bar is upstream's 62pt pill with its bottom
    /// at max(21, safe area) = 34pt above the screen bottom, so it
    /// spans y 748–810; 95pt of padding puts the last row at 715,
    /// i.e. 33pt above the bar top. (v0.2.108's overlay
    /// double-counted the bottom safe area — the root
    /// GeometryReader is already safe-area-bounded and the overlay
    /// added safeAreaInsets.bottom + 4 on top — so the bar really
    /// sat at y 711–772, bottom 72pt above the screen bottom, and
    /// the last row at 715 ended 4pt BEHIND the bar top while the
    /// watermark above the bar overlapped the card; that is the
    /// IMG_1294 Tools 关于 clip. The 95pt value itself was never
    /// the cause — it was computed for the intended bar top — so
    /// it stays.) The same value covers the shorter docked bar
    /// (49pt); on a no-home-indicator phone the bar bottom is
    /// upstream's 21pt and the last row still clears it by 12pt.
    /// It is a TOTAL bottom padding/margin, not an addition: each
    /// page replaces its old 12/16pt bottom value with this.
    /// v0.2.128 item 8: 95 was 1pt SHORT — the tab bar top is
    /// 96pt above the screen bottom (62pt pill + 34pt bottom
    /// margin) and slidingTabView ignores the bottom safe area,
    /// so page content runs to the screen bottom and the last
    /// Proxies row overlapped the tab bar by 1pt. 112 = 96 + a
    /// 16pt gap, fixing every page at once (all Proxies grids
    /// and the Dashboard already pad by this value).
    static let tabBarClearance: CGFloat = 112
    /// Bottom clearance for PUSHED pages (v0.2.167, B): the tab
    /// bar hides on pushed pages, so they only need to clear the
    /// home-indicator safe area with a small gap — 16pt above the
    /// safe-area boundary (the scroll views' content bottom sits
    /// at 844 − 34 = 810 on a notched phone, so this lands the
    /// last row 50pt above the screen bottom). Tab roots keep
    /// tabBarClearance (112) above.
    static let pushedPageClearance: CGFloat = 16
    /// Docked search pill bottom margin (v0.2.167, B): 16pt above
    /// the safe-area boundary — upstream FloatingFootBar
    /// (prism_ui foot_bar.dart) puts the bar at margin 16 +
    /// context.bottomInset, i.e. 50pt above the screen bottom on
    /// a notched phone, exactly what 16 above the boundary is.
    static let dockedSearchBottomMargin: CGFloat = 16
    /// Content bottom inset under a docked search pill (v0.2.167,
    /// B): 16 margin + 48 pill = 64, upstream
    /// BottomInsetScope.dockedSearchInset. The last row scrolls to
    /// exactly the pill's top edge, like upstream.
    static let dockedSearchContentInset: CGFloat = 64
    /// Soft card shadow.
    static let cardShadow = Color.black.opacity(0.05)
    /// Secondary text/icons: pinned light onSurfaceVariant #414755.
    /// Dark/custom themes retain their pre-existing native contrast.
    static var onSurfaceVariant: Color {
        if !ThemeStore.shared.isDark && usesUpstreamDefaultPalette {
            return UpstreamLightPalette.color(UpstreamLightPalette.onSurfaceVariant)
        }
        return Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.79, green: 0.77, blue: 0.82, alpha: 1)
                : UIColor(red: 0.27, green: 0.28, blue: 0.31, alpha: 1)
        })
    }
    /// Upstream Switch OFF track (v0.2.159, prism_ui switch.dart):
    /// surfaceContainerHighest — light #E4E2E4, dark #44474E.
    static var toggleTrackOff: Color {
        if !ThemeStore.shared.isDark && usesUpstreamDefaultPalette {
            return UpstreamLightPalette.color(UpstreamLightPalette.surfaceContainerHighest)
        }
        return Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.27, green: 0.28, blue: 0.31, alpha: 1)
                : UIColor(red: 0.89, green: 0.89, blue: 0.89, alpha: 1)
        })
    }
    /// Upstream Switch OFF thumb (v0.2.159): outline grey —
    /// light #717786, dark #938F99.
    static var toggleThumbOff: Color {
        if !ThemeStore.shared.isDark && usesUpstreamDefaultPalette {
            return UpstreamLightPalette.color(UpstreamLightPalette.outline)
        }
        return Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.58, green: 0.56, blue: 0.60, alpha: 1)
                : UIColor(red: 0.44, green: 0.47, blue: 0.53, alpha: 1)
        })
    }
}

/// Shared NavigationStack push depth (v0.2.167, B).
///
/// The floating/docked tab bar is a ContentView overlay, so it
/// floats over every pushed page too — upstream pushed pages
/// cover the dock entirely, and MuYu's log page shows only the
/// search pill at the bottom. Each tab root with a path-bound
/// NavigationStack (Profiles, Tools) reports its depth here via
/// .onChange(of: navPath.count) + .onAppear; ContentView hides
/// the bar while the selected tab's depth is > 0. Dashboard has
/// no root NavigationStack and Proxies' stack never pushes, so
/// neither reports (their depth is always 0).
/// Updates come only from .onChange/.onAppear, i.e. on the main
/// actor — never write depths from a background task.
final class NavDepthStore: ObservableObject {
    static let shared = NavDepthStore()

    /// Push depth per tab, keyed by AppTab.rawValue.
    @Published private(set) var depths: [Int: Int] = [:]

    func setDepth(_ depth: Int, forTab tab: Int) {
        guard depths[tab] != depth else { return }
        depths[tab] = depth
    }

    func isPushed(tab: Int) -> Bool { (depths[tab] ?? 0) > 0 }
}

extension Color {
    /// Linear RGB mix: amount 0 returns self, 1 returns `other`.
    /// Powers the theme-tinted surfaces (FlClash Material 3 seeded
    /// scheme): e.g. white mixed 10% toward the accent is the page
    /// background. Falls back to self for colours that cannot be
    /// resolved to RGB components.
    func mixed(with other: Color, amount: CGFloat) -> Color {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        guard UIColor(self).getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              UIColor(other).getRed(&r2, green: &g2, blue: &b2, alpha: &a2) else { return self }
        let t = min(max(amount, 0), 1)
        return Color(red: r1 + (r2 - r1) * t,
                     green: g1 + (g2 - g1) * t,
                     blue: b1 + (b2 - b1) * t,
                     opacity: a1 + (a2 - a1) * t)
    }
}

// MARK: - Card

struct ConcordCardModifier: ViewModifier {
    var padding: CGFloat = 16
    /// v0.2.219: card corner radius. Default 28 (ConcordTheme
    /// .cardRadius) — the radius the app's list/group cards use.
    /// Dashboard cards pass 34 (upstream DashboardCorner
    /// .mobileCard) via concordDashboardCard below.
    var radius: CGFloat = ConcordTheme.cardRadius

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: radius))
            .shadow(color: ConcordTheme.cardShadow, radius: 10, x: 0, y: 3)
    }
}

/// v0.2.219: same card, asymmetric padding — upstream cards do not
/// all share one inset (dashboard VpnCard is 20 horizontal /
/// 16 vertical, dashboardCardPadding). The uniform modifier above
/// stays the default; this one is only for cards whose upstream
/// padding is asymmetric.
struct ConcordCardInsetsModifier: ViewModifier {
    var insets: EdgeInsets
    /// v0.2.219: see ConcordCardModifier.radius.
    var radius: CGFloat = ConcordTheme.cardRadius

    func body(content: Content) -> some View {
        content
            .padding(insets)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: radius))
            .shadow(color: ConcordTheme.cardShadow, radius: 10, x: 0, y: 3)
    }
}

extension View {
    /// White card, corner radius 28, soft shadow.
    func concordCard(padding: CGFloat = 16) -> some View {
        modifier(ConcordCardModifier(padding: padding))
    }

    /// White card with asymmetric padding (v0.2.219, see
    /// ConcordCardInsetsModifier — upstream VpnCard padding).
    func concordCard(horizontal: CGFloat, vertical: CGFloat) -> some View {
        modifier(ConcordCardInsetsModifier(insets: EdgeInsets(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal)))
    }

    /// Dashboard card (v0.2.219): upstream DashboardCard radius is
    /// 34 on mobile (DashboardCorner.mobileCard, 32 desktop) — NOT
    /// the 28 the list/group cards use. Same padding/shadow as
    /// concordCard; only the radius differs.
    func concordDashboardCard(padding: CGFloat = 16) -> some View {
        modifier(ConcordCardModifier(padding: padding, radius: 34))
    }

    /// Dashboard card with asymmetric padding (upstream VpnCard).
    func concordDashboardCard(horizontal: CGFloat, vertical: CGFloat) -> some View {
        modifier(ConcordCardInsetsModifier(insets: EdgeInsets(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal), radius: 34))
    }

    /// The app-wide page background.
    func concordPageBackground() -> some View {
        background(ConcordTheme.pageBackground)
    }

    /// Same-colour, separator-free native chrome. This changes the
    /// background only: NavigationStack still owns the bar and safe area.
    func concordNavBarBackground() -> some View {
        modifier(NavigationChromeModifier())
    }

    /// Explicit opt-in for a native title/action owner, including modal roots.
    /// Never use this on a page-owned bar or a hidden editor. The background
    /// helper intentionally does NOT change navigation-bar visibility.
    func concordNativeNavigationChrome() -> some View {
        toolbar(.visible, for: .navigationBar)
            .concordNavBarBackground()
    }

    /// Opaque nav-bar background + theme re-apply in a single
    /// modifier (v0.2.228): ContentView's body chain is long
    /// enough that five separate onAppear/onChange calls tripped
    /// the type-checker (ContentView:551); one modifier keeps
    /// the call site to a single link.
    func applyOpaqueNavBarBackground() -> some View {
        modifier(OpaqueNavBarBackgroundModifier())
    }

    /// Reference-style native navigation chrome for pushed pages:
    /// 44pt icon-only back target and a regular, left-aligned title.
    /// Other toolbar items/actions remain owned by each page.
    func upstreamNavBar(title: String) -> some View {
        modifier(UpstreamNavBarModifier(title: title))
    }

    /// A pushed page whose entire bar travels with its content. Unlike a
    /// native ToolbarItem, these actions are explicit views and stay available
    /// while the native bar is hidden. Used by the Advanced hub and its
    /// first-level destinations; nested editors retain their own bar policy.
    func upstreamPageBar(title: String) -> some View {
        modifier(UpstreamPageBarModifier(title: title, actions: EmptyView()))
    }

    func upstreamPageBar<Actions: View>(title: String,
                                      @ViewBuilder actions: () -> Actions) -> some View {
        modifier(UpstreamPageBarModifier(title: title, actions: actions()))
    }

    /// Do not install native appearance preferences on page-owned chrome.
    @ViewBuilder
    func concordNavBarBackground(enabled: Bool) -> some View {
        if enabled { concordNavBarBackground() } else { self }
    }
}

/// Page-owned chrome avoids a native bar show/hide transition between the
/// Advanced hub and its destinations. Only BACKGROUNDS ignore safe areas;
/// content and the 56pt minimum bar continue to respect the real top inset.
/// This is not an appearance retry/timer, nor a screen-covering separator mask.
struct UpstreamPageBar<Actions: View>: View {
    let title: String
    let actions: Actions
    let pageBackground: Color
    let foreground: Color
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: 12) {
            UpstreamBackButton { dismiss() }
                .accessibilityLabel("返回")
                .accessibilityIdentifier("pageChrome.back")
            Text(title)
                .font(.body.weight(.regular))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            actions.fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .background(pageBackground.ignoresSafeArea(edges: .top))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pageChrome.bar")
    }
}

/// Evaluate semantic roles INSIDE the effective traits, not merely resolve a
/// UIColor created earlier: pageBackground itself branches on ThemeStore.isDark.
/// No preference is written; an explicit app scheme wins over the host traits.
private enum NavigationChromeColors {
    static func resolve(colorScheme: ColorScheme? = nil,
                        traits base: UITraitCollection = .current) -> (background: UIColor, foreground: UIColor) {
        let scheme = ThemeStore.shared.colorScheme ?? colorScheme
        let traits = scheme.map {
            UITraitCollection(traitsFrom: [base,
                UITraitCollection(userInterfaceStyle: $0 == .dark ? .dark : .light)])
        } ?? base
        var background = UIColor.clear
        var foreground = UIColor.clear
        traits.performAsCurrent {
            background = UIColor(ConcordTheme.pageBackground).resolvedColor(with: traits)
            foreground = UIColor(ConcordTheme.onSurface).resolvedColor(with: traits)
        }
        return (background, foreground)
    }
}

private struct UpstreamPageBarModifier<Actions: View>: ViewModifier {
    let title: String
    let actions: Actions
    @ObservedObject private var themeStore = ThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme

    /// Resolve the existing semantic roles under the actual SwiftUI scheme.
    /// Reading only UITraitCollection.current could miss a system-style change
    /// or an explicitly preferred scheme in the surrounding hosting controller.
    /// This changes no stored preference and preserves custom/pure-black roles.
    private var resolvedColors: (background: Color, foreground: Color) {
        let colors = NavigationChromeColors.resolve(colorScheme: colorScheme)
        return (Color(uiColor: colors.background), Color(uiColor: colors.foreground))
    }

    func body(content: Content) -> some View {
        let colors = resolvedColors
        return content
            .background(colors.background.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                UpstreamPageBar(title: title, actions: actions,
                                pageBackground: colors.background, foreground: colors.foreground)
            }
    }
}

/// Opaque SAME-COLOUR fallback for native bars, not a transparent
/// overlay. Keeping the native bar preserves its content safe area.
/// SwiftUI can install UINavigationItem appearances after this runs;
/// those override the bar (Apple UINavigationItem.standardAppearance).
/// NavigationChromeModifier below handles those items at page scope.
/// Never hide bars, alter translucency/insets, or restyle navigation
/// items from this global window walk (including presented editors).
enum NavBarAppearance {
    static func pageAppearance(pageColor: UIColor? = nil) -> UINavigationBarAppearance {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = pageColor ?? NavigationChromeColors.resolve().background
        appearance.backgroundEffect = nil
        appearance.shadowColor = .clear
        appearance.shadowImage = UIImage()
        return appearance
    }

    static func applyOpaquePageBackground() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { applyOpaquePageBackground() }
            return
        }
        let appearance = pageAppearance()
        let proxy = UINavigationBar.appearance()
        proxy.standardAppearance = appearance
        proxy.scrollEdgeAppearance = appearance
        proxy.compactAppearance = appearance
        proxy.compactScrollEdgeAppearance = appearance
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                apply(appearance, to: window.rootViewController)
            }
        }
    }

    /// Only bar defaults; a page's item-specific appearance wins.
    private static func apply(_ appearance: UINavigationBarAppearance, to viewController: UIViewController?) {
        guard let viewController else { return }
        if let nav = viewController as? UINavigationController {
            // Separate scenes / modal stacks can carry different host traits.
            let appearance = pageAppearance(pageColor: NavigationChromeColors.resolve(traits: nav.traitCollection).background)
            nav.navigationBar.standardAppearance = appearance
            nav.navigationBar.scrollEdgeAppearance = appearance
            nav.navigationBar.compactAppearance = appearance
            nav.navigationBar.compactScrollEdgeAppearance = appearance
        }
        for child in viewController.children {
            apply(appearance, to: child)
        }
        apply(appearance, to: viewController.presentedViewController)
    }
}

/// SwiftUI owns visibility, actions and safe-area layout. UIKit only
/// removes the separator/effect on THIS destination's navigation item,
/// including scroll-edge and compact variants. The zero-size resolver
/// cannot cover content or intercept touches. No private view traversal.
private struct NavigationChromeModifier: ViewModifier {
    @ObservedObject private var themeStore = ThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let colors = NavigationChromeColors.resolve(colorScheme: colorScheme)
        return content
            .toolbarBackground(Color(uiColor: colors.background), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .background {
                NavigationChromeResolver(pageColor: colors.background,
                                         colorScheme: colorScheme)
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

private struct NavigationChromeResolver: UIViewControllerRepresentable {
    let pageColor: UIColor
    let colorScheme: ColorScheme

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.isActive = true
        controller.pageColor = pageColor
        controller.colorScheme = colorScheme
        // Apply on the current layout pass, before UIKit snapshots the
        // incoming item for a push/pop. The queued retry is only for an
        // update that ran before this child was attached to its owner.
        controller.applyAppearance()
        controller.observeTransitionIfNeeded()
        DispatchQueue.main.async { [weak controller] in
            controller?.applyAppearance()
            controller?.observeTransitionIfNeeded()
        }
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        // A queued update must not style a replacement destination.
        // Do not restore a saved whole-item snapshot: another resolver
        // or SwiftUI may have installed a newer appearance meanwhile.
        controller.deactivate()
    }

    final class Controller: UIViewController {
        var pageColor: UIColor = .clear
        var colorScheme: ColorScheme?
        var isActive = true
        private var transitionDisplayLink: CADisplayLink?
        private var observedTransitionID: ObjectIdentifier?

        override func loadView() {
            view = UIView(frame: .zero)
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent == nil {
                stopObservingTransition()
            } else {
                applyAppearance()
                observeTransitionIfNeeded()
            }
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            applyAppearance()
            observeTransitionIfNeeded()
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            applyAppearance()
            observeTransitionIfNeeded()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            // The outgoing item still participates in UIKit's bar snapshot.
            // Styling only topViewController leaves its shadow in that snapshot.
            applyAppearance()
            observeTransitionIfNeeded()
        }

        override func viewWillLayoutSubviews() {
            super.viewWillLayoutSubviews()
            applyAppearance()
            observeTransitionIfNeeded()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            // SwiftUI may replace an item's appearances while resolving toolbar
            // preferences. Sanitise that replacement in this same layout pass.
            applyAppearance()
            observeTransitionIfNeeded()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            applyAppearance()
            if transitionCoordinator == nil { stopObservingTransition() }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            stopObservingTransition()
        }

        func deactivate() {
            isActive = false
            stopObservingTransition()
        }

        private var navigationOwner: UIViewController {
            var owner: UIViewController = self
            while let parent = owner.parent, !(parent is UINavigationController) {
                owner = parent
            }
            return owner
        }

        func observeTransitionIfNeeded() {
            guard isActive else { return }
            let owner = navigationOwner
            guard let nav = owner.navigationController,
                  let coordinator = nav.transitionCoordinator ?? owner.transitionCoordinator,
                  coordinator.isAnimated else { return }
            let identifier = ObjectIdentifier(coordinator as AnyObject)
            guard observedTransitionID != identifier else { return }
            stopObservingTransition()
            observedTransitionID = identifier
            // Interactive cancellation changes the eventual owner before the
            // completion callback. Refresh both participants at that boundary.
            coordinator.notifyWhenInteractionChanges { [weak self] _ in
                guard let self, self.observedTransitionID == identifier else { return }
                self.applyAppearance()
            }
            // Only live for the active push/pop, including interactive cancel.
            // No permanent timer, delegate replacement, private view walk,
            // hidden navigation bar or altered safe-area/translucency settings.
            let link = CADisplayLink(target: self, selector: #selector(refreshTransition(_:)))
            transitionDisplayLink = link
            link.add(to: .main, forMode: .common)
            let accepted = coordinator.animate(alongsideTransition: { [weak self] _ in
                self?.applyAppearance()
            }, completion: { [weak self] _ in
                guard let self, self.observedTransitionID == identifier else { return }
                self.stopObservingTransition()
                self.applyAppearance()
            })
            if !accepted { stopObservingTransition() }
        }

        @objc private func refreshTransition(_ link: CADisplayLink) {
            guard isActive else { stopObservingTransition(); return }
            let owner = navigationOwner
            guard let coordinator = owner.navigationController?.transitionCoordinator ?? owner.transitionCoordinator,
                  coordinator.isAnimated else { stopObservingTransition(); return }
            applyAppearance()
        }

        private func stopObservingTransition() {
            transitionDisplayLink?.invalidate()
            transitionDisplayLink = nil
            observedTransitionID = nil
        }

        func applyAppearance() {
            guard isActive else { return }
            let owner = navigationOwner
            guard let nav = owner.navigationController else { return }
            let transition = nav.transitionCoordinator ?? owner.transitionCoordinator
            let isTransitionParticipant = transition?.viewController(forKey: .from) === owner
                || transition?.viewController(forKey: .to) === owner
            guard nav.topViewController === owner || isTransitionParticipant else { return }
            pageColor = NavigationChromeColors.resolve(colorScheme: colorScheme, traits: owner.traitCollection).background

            // Keep the scoped bar fallback and BOTH snapshot participants in
            // agreement before UIKit's current layout pass ends. A counterpart
            // may have no resolver (e.g. a hidden page-owned parent). Sanitize
            // its background only, never visibility, actions or back/dirty guards.
            let bar = nav.navigationBar
            if let appearance = pageAppearance(from: bar.standardAppearance) { bar.standardAppearance = appearance }
            if let appearance = pageAppearance(from: bar.scrollEdgeAppearance) { bar.scrollEdgeAppearance = appearance }
            if let appearance = pageAppearance(from: bar.compactAppearance) { bar.compactAppearance = appearance }
            if let appearance = pageAppearance(from: bar.compactScrollEdgeAppearance) { bar.compactScrollEdgeAppearance = appearance }
            var participants = [owner]
            for key in [UITransitionContextViewControllerKey.from, .to] {
                guard let participant = transition?.viewController(forKey: key),
                      participant.navigationController === nav || nav.viewControllers.contains(where: { $0 === participant }),
                      !participants.contains(where: { $0 === participant }) else { continue }
                participants.append(participant)
            }
            for participant in participants { sanitize(participant.navigationItem, fallback: bar) }
        }

        private func sanitize(_ item: UINavigationItem, fallback bar: UINavigationBar) {
            if let appearance = pageAppearance(from: item.standardAppearance, fallback: bar.standardAppearance) {
                item.standardAppearance = appearance
            }
            if let appearance = pageAppearance(from: item.scrollEdgeAppearance, fallback: bar.scrollEdgeAppearance ?? bar.standardAppearance) {
                item.scrollEdgeAppearance = appearance
            }
            if let appearance = pageAppearance(from: item.compactAppearance, fallback: bar.compactAppearance ?? bar.standardAppearance) {
                item.compactAppearance = appearance
            }
            if let appearance = pageAppearance(from: item.compactScrollEdgeAppearance, fallback: bar.compactScrollEdgeAppearance ?? bar.standardAppearance) {
                item.compactScrollEdgeAppearance = appearance
            }
        }

        /// Repeated SwiftUI updates / duplicate callsites are no-ops
        /// after sanitising. Copy existing title/button attributes; do
        /// not repeatedly replace the whole appearance during layout.
        private func pageAppearance(from existing: UINavigationBarAppearance?,
                                    fallback: UINavigationBarAppearance? = nil) -> UINavigationBarAppearance? {
            let traits = traitCollection
            if let existing,
               existing.backgroundColor?.resolvedColor(with: traits)
                .isEqual(pageColor.resolvedColor(with: traits)) == true,
               existing.backgroundEffect == nil,
               existing.backgroundImage == nil,
               existing.shadowColor?.isEqual(UIColor.clear) == true,
               existing.shadowImage?.size == CGSize.zero {
                return nil
            }
            let appearance = ((existing ?? fallback)?.copy() as? UINavigationBarAppearance)
                ?? NavBarAppearance.pageAppearance(pageColor: pageColor)
            appearance.backgroundColor = pageColor
            appearance.backgroundImage = nil
            appearance.backgroundEffect = nil
            appearance.shadowColor = .clear
            appearance.shadowImage = UIImage()
            return appearance
        }
    }
}

/// Applies NavBarAppearance.applyOpaquePageBackground() on appear
/// and whenever the theme changes (v0.2.228). The onChanges fire
/// after the new value lands — unlike objectWillChange, which fires
/// before, and the helper reads the current theme, so it must run
/// after. accent / appearance / pureBlack are the ThemeStore inputs
/// of pageBackground; the system colour scheme covers appearance
/// == .system following iOS light/dark.
struct OpaqueNavBarBackgroundModifier: ViewModifier {
    @ObservedObject private var themeStore = ThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .onAppear { NavBarAppearance.applyOpaquePageBackground() }
            .onChange(of: themeStore.accent) { _, _ in NavBarAppearance.applyOpaquePageBackground() }
            .onChange(of: themeStore.appearance) { _, _ in NavBarAppearance.applyOpaquePageBackground() }
            .onChange(of: themeStore.pureBlack) { _, _ in NavBarAppearance.applyOpaquePageBackground() }
            .onChange(of: themeStore.customAccentHex) { _, _ in NavBarAppearance.applyOpaquePageBackground() }
            .onChange(of: themeStore.colorStyle) { _, _ in NavBarAppearance.applyOpaquePageBackground() }
            .onChange(of: colorScheme) { _, _ in NavBarAppearance.applyOpaquePageBackground() }
    }
}

/// Shared back action: a 44pt target on the theme's raised card surface.
/// Paint the circle INSIDE the label so native toolbars and page-owned bars
/// render the same rounded background. Keep press feedback, dismissal and
/// custom dirty-check actions unchanged; no extra shadow or system glass.
struct UpstreamBackButton: View {
    @Environment(\.dismiss) private var dismiss
    /// Optional custom tap action: nil dismisses normally;
    /// EditProfileView can retain its unsaved-change confirmation.
    let action: (() -> Void)?

    init(action: (() -> Void)? = nil) {
        self.action = action
    }

    var body: some View {
        Button(action: { action?() ?? dismiss() }) {
            Image(systemName: "arrow.left")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(ConcordTheme.onSurface)
                .frame(width: 44, height: 44)
                .background(ConcordTheme.cardBackground, in: Circle())
                .contentShape(Circle())
        }
        // v0.2.216 C3: upstream's back button is an AppBarActionButton
        // (IconButton state layer + ElasticPress), so swell + tint.
        // Upstream hides it with a 200 ms fade when sort mode turns
        // on; our pushed pages have no sort mode, so there is no
        // hide trigger here — only the press is changed.
        .buttonStyle(UpstreamSwellTintButtonStyle())
    }
}

// MARK: - MotionDuration (v0.2.218 P2-8)
/// Upstream FlClash zeroes every animation duration when the
/// system Reduce Motion setting is on. SwiftUI has no global
/// "zero all durations" switch, so call sites go through this
/// helper instead of hard-coding a duration / spring.
/// - `seconds(_:)`: the duration itself, or 0 when Reduce Motion
///   is on (the change then applies instantly).
/// - `spring / easeInOut / easeOut / linear`: the Animation, or
///   nil (also instant) when Reduce Motion is on — both
///   `.animation(_:value:)` and `withAnimation(_:)` accept nil.
/// Read from `UIAccessibility.isReduceMotionEnabled` at the call site
/// (a ButtonStyle cannot read @Environment reliably, and the
/// press primitives below are ButtonStyles). It is re-read on
/// every render, so a mid-session toggle takes effect on the
/// next press — good enough for press feedback, which is what
/// is wired here. NOT wired yet: the dozens of one-off
/// `.animation` / `withAnimation` calls across the views
/// (search morph, sheet springs, banner fades, …) — those keep
/// their hard-coded durations until each call site is moved
/// over one by one. Wired in v0.2.218: the four press
/// primitives below (Ink / Tint / Swell / SwellTint) and the
/// Profiles trailing crossfade.
enum MotionDuration {
    /// True while the system Reduce Motion setting is on.
    static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }

    /// The duration, or 0 when Reduce Motion is on.
    static func seconds(_ duration: TimeInterval) -> TimeInterval {
        isReduced ? 0 : duration
    }

    /// The upstream press spring (stiffness 311, ratio 0.593),
    /// or nil (instant) when Reduce Motion is on.
    static func spring(response: TimeInterval = 0.356, dampingFraction: Double = 0.593) -> Animation? {
        isReduced ? nil : .spring(response: response, dampingFraction: dampingFraction)
    }

    /// easeInOut with the given duration, or nil (instant) when
    /// Reduce Motion is on.
    static func easeInOut(duration: TimeInterval) -> Animation? {
        isReduced ? nil : .easeInOut(duration: duration)
    }

    /// easeOut with the given duration, or nil (instant) when
    /// Reduce Motion is on.
    static func easeOut(duration: TimeInterval) -> Animation? {
        isReduced ? nil : .easeOut(duration: duration)
    }

    /// linear with the given duration, or nil (instant) when
    /// Reduce Motion is on.
    static func linear(duration: TimeInterval) -> Animation? {
        isReduced ? nil : .linear(duration: duration)
    }
}

// MARK: - Upstream motion (v0.2.225, FlClash animation restore)
/// Springs and durations for the upstream FlClash animations
/// restored in v0.2.225, all read from the Dart source so a
/// later audit can re-check them against prism_ui:
/// - push spring: page_transition.dart CardPageRoute — a
///   critically damped 300ms spring, launch speed 9. SwiftUI
///   springs take no launch velocity, so response 0.3 /
///   damping 1.0 is the closest match.
/// - drag-back: drag_back.dart — the page trails the finger
///   on a stiff 80ms follow spring (1:1 tracking here, the
///   same feel), pops when distance + velocity * 0.35s reaches
///   0.4665 of the width, and settles on the 300ms release
///   spring (both bounce 0.15, i.e. damping ~0.85).
/// - droplet / corners: popup.dart — the corners square off on
///   a separate spring (stiffness 324, ratio 0.75, response
///   0.349); the droplet spring itself (stiffness 165, ratio
///   0.8) swells the platter, which our menu's scale already
///   approximates, so only the corners spring is wired here.
/// - sort lift: sortable.dart — handle slides in 650ms, out
///   420ms.
enum UpstreamMotion {
    static var pushSpring: Animation? {
        MotionDuration.spring(response: 0.3, dampingFraction: 1.0)
    }
    static var dragBackReleaseSpring: Animation? {
        MotionDuration.spring(response: 0.3, dampingFraction: 0.85)
    }
    static var cornersSpring: Animation? {
        MotionDuration.spring(response: 0.349, dampingFraction: 0.75)
    }
    static func sortLiftSeconds(entering: Bool) -> TimeInterval {
        MotionDuration.seconds(entering ? 0.65 : 0.42)
    }
}

/// The row-open morph (v0.2.225) — REMOVED in v0.2.234 (G0-4).
/// Upstream rows have no morph: "Nothing scales" (audit G0-4).
/// The 0.97 scale + 0.7 opacity on press are gone; this style is
/// now pure ink, delegating to UpstreamInkButtonStyle (the same
/// 10% label layer, 200ms in/out, press-down haptic from the
/// style). Kept so existing call sites keep compiling; new rows
/// should use UpstreamInkButtonStyle directly, passing the
/// container's cornerRadius (G0-8).
struct RowOpenMorphButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        UpstreamInkButtonStyle(cornerRadius: cornerRadius).makeBody(configuration: configuration)
    }
}

/// Full-screen drag-back (v0.2.225): upstream drag_back.dart
/// lets a press anywhere on a pushed page drag it toward the
/// reading end to pop — the page trails the finger on the
/// 80ms follow spring, pops when distance + velocity * 0.35s
/// reaches 0.4665 of the width, and settles on the 300ms
/// release spring. iOS only gives the edge swipe, so this
/// modifier adds the same gesture to a pushed page: a
/// predominantly horizontal rightward drag offsets the page
/// with the finger, and on release it pops (dismiss) past the
/// threshold or springs back. Vertical drags are ignored, so
/// the page's own scrolling is untouched; at rest nothing
/// changes (offset 0). Apply to a pushed destination view.
struct FullScreenDragBack: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @State private var dragOffset: CGFloat = 0
    @State private var isDragging = false
    @GestureState private var gestureIsActive = false

    func body(content: Content) -> some View {
        GeometryReader { geo in
            content
                .offset(x: dragOffset)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 10)
                        .updating($gestureIsActive) { _, active, _ in active = true }
                        .onChanged { value in
                            let t = value.translation
                            if !isDragging {
                                guard t.width > 0, abs(t.width) > abs(t.height) else { return }
                                isDragging = true
                            }
                            dragOffset = MotionDuration.isReduced ? 0 : max(0, t.width)
                        }
                        .onEnded { value in
                            guard isDragging else { return }
                            isDragging = false
                            let width = geo.size.width
                            let reach = value.translation.width + value.velocity.width * 0.35
                            if reach >= 0.4665 * width {
                                dismiss()
                            } else if let spring = UpstreamMotion.dragBackReleaseSpring {
                                withAnimation(spring) { dragOffset = 0 }
                            } else {
                                dragOffset = 0
                            }
                        }
                )
                // onEnded is not guaranteed when SwiftUI cancels recognition
                // (system gesture, interruption, competing recognizer). Never
                // dismiss on this path; just restore the existing preview.
                .onChange(of: gestureIsActive) { _, active in
                    guard !active, isDragging else { return }
                    isDragging = false
                    if let spring = UpstreamMotion.dragBackReleaseSpring {
                        withAnimation(spring) { dragOffset = 0 }
                    } else {
                        dragOffset = 0
                    }
                }
                .onDisappear { dragOffset = 0; isDragging = false }
        }
    }
}

// MARK: - Top-bar geometry (v0.2.220)
/// Upstream FlClash title-bar geometry, from lib/ui/scaffold
/// (ScaffoldBar slot 72, visible toolbar 56) and dashboard.dart:
/// the title sits centred in a 56pt toolbar below the status bar
/// (centre = statusBar + 28), the first card lands at
/// statusBar + 84 (contentTopPadding = appBarInset 72 + gap 12),
/// the Proxies body starts at statusBar + 72 (appBarInset).
///
/// The status-bar height MUST come from UIKit
/// (UIWindowScene.statusBarManager), NOT from a GeometryReader's
/// safeAreaInsets.top: in this app the nested readers
/// (ContentView root -> slidingTabView -> page) report ~93pt on
/// iPhone 14 Pro instead of the real 59pt, so both tab pages sat
/// ~34pt too low (title centre 121pt vs MuYu 94pt / upstream 87pt;
/// v0.2.220 audit). The GeometryReader value is only the fallback
/// for contexts without a window scene (previews).
@MainActor
enum ConcordTopBar {
    /// Real status-bar height in points (59 on iPhone 14 Pro).
    /// Falls back to the GeometryReader value when no window
    /// scene is available.
    static func statusBarHeight(fallback safeAreaTop: CGFloat) -> CGFloat {
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let manager = scene.statusBarManager,
           manager.statusBarFrame.height > 0 {
            return manager.statusBarFrame.height
        }
        return safeAreaTop
    }
}

// MARK: - Upstream press effects (v0.2.201; calibrated v0.2.216)
/// Upstream FlClash press feedback, from prism_ui PressSurface
/// (FlClash-iOS plugins/prism_ui/lib/press_surface.dart) and
/// FlClash-iOS .agents/surfaces.md "Press". Only the pressed state
/// changes — no layout, size, color, or function. No ripple anywhere
/// in the app (upstream has none) — never add one.
/// - Ink (cards/rows): a state layer of the CONTENT color
///   (onSurface) at 10% fades in over 200 ms while held, out linear
///   200 ms. Nothing scales. Corner radius follows the container
///   (pass it; cards are 28).
/// - Tint (buttons): fades to 75% in LIGHT; in DARK it mixes 20%
///   white instead (brightens, never dims). Press applies instantly,
///   release fades 250 ms easeInOut.
/// - Swell (dock/bar items): ElasticPress grows the item while held,
///   spring release (stiffness 311, damping ratio 0.593). The growth
///   is a SIZE formula, not a fixed 1.125: scale = 1 + min(0.25,
///   16 / longestSide) — 44pt -> 1.25, 88pt -> ~1.18, 128pt -> 1.125,
///   200pt -> 1.08. Pass the longest side; the 44pt default fits
///   bar buttons. (The 0.975 lift-snap and drag-follow of
///   ElasticPress are not reproduced — noted, not a gap.)
/// - SwellTint (top-bar buttons, v0.2.216 C3): upstream applies
///   ElasticPress AND the IconButton state layer together, so a bar
///   button swells AND tints at once. One style, both effects.
/// - UpstreamPressEffect (v0.2.216 C4): the same merged effect for
///   views that are not Buttons (Menu labels get no ButtonStyle),
///   tracked with a simultaneous zero-distance drag so the Menu
///   still receives the tap.
/// - Haptics (v0.2.234 G0-1): every tap fires one light impact on
///   press-down only (UpstreamHaptics.tap), from inside the press
///   styles below — call sites get it automatically. Call sites
///   that cannot use a ButtonStyle (alert-button actions, Menu /
///   context-menu item actions, .onTapGesture rows) call
///   UpstreamHaptics.tap() manually at the START of the action.
///   Never both: a styled Button's action must NOT call tap() —
///   the style already fired on press-down, so a manual call
///   would fire a second impact on release.
enum UpstreamHaptics {
    /// One light impact (upstream Feedback.forTap). Fire ONCE,
    /// on press-down only — never on release. A shared generator
    /// is kept so the first tap after launch has no warm-up lag;
    /// all calls are made from the main actor.
    private static let generator = UIImpactFeedbackGenerator(style: .light)

    static func tap() {
        generator.impactOccurred()
    }
}

struct UpstreamInkButtonStyle: ButtonStyle {
    /// Corner radius of the ink overlay. Callers MUST pass the
    /// container's radius so the ink follows its shape (G0-8):
    /// cards are 24 (UpstreamCardSection) / 28 (concordCard) /
    /// 34 (dashboard cards); the 16 default is only for small
    /// buttons and chips that are not inside a card.
    var cornerRadius: CGFloat = 16
    /// v0.2.234 (G0-2): the ink overlay appears only if the
    /// button is STILL pressed after this delay — a quick tap
    /// that releases within the delay shows nothing. List rows
    /// pass .milliseconds(150) (upstream's 150ms reveal delay
    /// in lists); top-bar and form buttons use the default
    /// (no delay). Release hides the ink immediately; scrolling
    /// cancels the press (isPressed goes false), which hides it
    /// too. Collapses to 0 under Reduce Motion
    /// (MotionDuration.isReduced).
    var revealDelay: Duration = .milliseconds(0)

    func makeBody(configuration: Configuration) -> some View {
        InkButtonLabel(isPressed: configuration.isPressed, cornerRadius: cornerRadius, revealDelay: revealDelay) {
            configuration.label
        }
    }
}

/// The Ink style's label (v0.2.234 G0-1/G0-2): the 10% label ink
/// plus the reveal-delay state. The delay is driven by ONE
/// cancellable Task: it is created on press-down, cancelled on
/// release and on disappear, and its body only sets showInk
/// when it was not cancelled — so it can neither fire late nor
/// leak. The haptic fires here, once, on press-down only.
private struct InkButtonLabel<Label: View>: View {
    var isPressed: Bool
    var cornerRadius: CGFloat
    var revealDelay: Duration
    @ViewBuilder var label: () -> Label

    /// Whether the 10% ink overlay is currently visible.
    @State private var showInk = false
    /// The pending reveal task, if any.
    @State private var revealTask: Task<Void, Never>?

    var body: some View {
        label()
            .overlay {
                Color(UIColor(ConcordTheme.onSurface))
                    .opacity(showInk ? 0.1 : 0)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    // The ink is purely visual — it must never claim
                    // touches (e.g. it sits above the switch track
                    // in UpstreamToggleStyle, whose drag must still
                    // reach the track).
                    .allowsHitTesting(false)
            }
            // Press fades in easeInOut 200 ms; release is linear 200 ms.
            // v0.2.218 P2-8: both collapse to 0 under Reduce Motion.
            .animation(isPressed ? .easeInOut(duration: MotionDuration.seconds(0.2)) : .linear(duration: MotionDuration.seconds(0.2)), value: showInk)
            .onChange(of: isPressed) { _, pressed in
                if pressed {
                    UpstreamHaptics.tap()
                    let delay = MotionDuration.isReduced ? Duration.zero : revealDelay
                    if delay == .zero {
                        revealTask?.cancel()
                        revealTask = nil
                        showInk = true
                    } else {
                        revealTask?.cancel()
                        revealTask = Task { @MainActor in
                            try? await Task.sleep(for: delay)
                            guard !Task.isCancelled else { return }
                            showInk = true
                        }
                    }
                } else {
                    revealTask?.cancel()
                    revealTask = nil
                    showInk = false
                }
            }
            .onDisappear {
                revealTask?.cancel()
                revealTask = nil
            }
    }
}

struct UpstreamTintButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TintPressEffect(isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}

/// Helper so the Tint style can read colorScheme (a ButtonStyle
/// cannot use @Environment reliably). Light: fades to 75%. Dark:
/// mixes 20% white (brightens) instead of dimming. Press applies
/// instantly; release fades 250 ms easeInOut (v0.2.216 C2).
private struct TintPressEffect<Content: View>: View {
    var isPressed: Bool
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        content()
            .opacity(colorScheme == .dark ? 1 : (isPressed ? 0.75 : 1))
            .overlay {
                if colorScheme == .dark {
                    Color.white.opacity(isPressed ? 0.2 : 0)
                }
            }
            // v0.2.218 P2-8: the 250 ms release fade collapses to 0
            // under Reduce Motion (press was already instant).
            .animation(isPressed ? nil : .easeInOut(duration: MotionDuration.seconds(0.25)), value: isPressed)
            // v0.2.234 (G0-1): the shared light haptic, once, on
            // press-down only — the style fires it, so call sites
            // must NOT call UpstreamHaptics.tap() as well.
            .onChange(of: isPressed) { _, pressed in
                if pressed { UpstreamHaptics.tap() }
            }
    }
}

struct UpstreamSwellButtonStyle: ButtonStyle {
    /// Longest side of the pressed item, in points. The ElasticPress
    /// growth is 1/8 per side capped at 16pt total, i.e. scale =
    /// 1 + min(0.25, 16 / longestSide). 44pt is the bar-button size
    /// and the default; pass the real size for larger items (the
    /// 88pt VPN button passes 88).
    var longestSide: CGFloat = 44

    private var pressedScale: CGFloat { 1 + min(0.25, 16 / max(longestSide, 1)) }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            // v0.2.218 P2-8: the spring is nil (instant) under
            // Reduce Motion.
            .animation(MotionDuration.spring(response: 0.356, dampingFraction: 0.593), value: configuration.isPressed)
            // v0.2.234 (G0-1): the shared light haptic, once, on
            // press-down only.
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { UpstreamHaptics.tap() }
            }
    }
}

/// The _StartToggle button style (v0.2.220): upstream's ElasticPress
/// (swell) AND the M3 state layer together. Upstream
/// current_outbound.dart _StartToggleState paints
/// `Color.alphaBlend(ink.withValues(alpha: overlay), fill)` inside
/// the morph shape, overlay 0.08 hover / 0.1 focus over 150ms
/// (_stateDuration); on iOS there is no hover, so the press is the
/// state that shows — white 10% while held, 150ms easeInOut.
/// The overlay is the same morph shape (circle -> cookie9) with the
/// same 40deg rotation as the fill, so it tracks the morph exactly;
/// the glyph is white, so the white overlay over it is invisible
/// and only the accent fill is visibly lightened, as upstream.
/// Swell scale = 1 + min(0.25, 16 / longestSide) (88pt -> ~1.18),
/// spring response 0.356 / damping 0.593 (v0.2.216 C0).
/// Reduce Motion collapses both to instant (MotionDuration).
struct StartToggleButtonStyle: ButtonStyle {
    var morphProgress: CGFloat
    var longestSide: CGFloat = 88

    private var pressedScale: CGFloat { 1 + min(0.25, 16 / max(longestSide, 1)) }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                StartToggleMorphShape(progress: morphProgress)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.1 : 0))
                    .rotationEffect(.degrees(Double(morphProgress) * 40))
                    .allowsHitTesting(false)
                    // The state layer fades over upstream's 150ms
                    // _stateDuration (v0.2.218 P2-8: 0 under
                    // Reduce Motion). Attached to the overlay only,
                    // so the swell spring below keeps its own curve.
                    .animation(.easeInOut(duration: MotionDuration.seconds(0.15)), value: configuration.isPressed)
            }
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            // v0.2.218 P2-8: the spring is nil (instant) under
            // Reduce Motion.
            .animation(MotionDuration.spring(response: 0.356, dampingFraction: 0.593), value: configuration.isPressed)
            // v0.2.234 (G0-1): the shared light haptic, once, on
            // press-down only (upstream Feedback.forTap on every tap).
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { UpstreamHaptics.tap() }
            }
    }
}

/// The merged top-bar press effect (v0.2.216 C3): upstream's
/// AppBarActionButton is an IconButton (state-layer tint) wrapped in
/// ElasticPress (swell), so a bar button swells AND tints at once.
/// Light mode: opacity presses to 0.75 instantly, releases over
/// 250 ms easeInOut. Dark mode (v0.2.234 G0-9): NO opacity change —
/// the button brightens by 0.2 instead (same rule as
/// TintPressEffect), releasing over the same 250 ms fade. Scale
/// springs both ways (stiffness 311, ratio 0.593) in both modes.
/// The haptic (G0-1) fires here, once, on press-down — so
/// UpstreamSwellTintButtonStyle, UpstreamPressEffect and
/// UpstreamBarButtonGroup all get it from this one place, and
/// their call sites must NOT call UpstreamHaptics.tap() as well.
/// G0-3: the SwellTint combination itself is unchanged (the open
/// question needs a high-framerate press frame first).
struct UpstreamSwellTintButtonStyle: ButtonStyle {
    /// Longest side of the pressed item; same size formula as Swell.
    var longestSide: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        MergedPressEffect(isPressed: configuration.isPressed, longestSide: longestSide) {
            configuration.label
        }
    }
}

/// Applies the merged swell+tint effect, driven by an external
/// pressed Bool (a ButtonStyle configuration, a shared group
/// binding, or a press gesture). Opacity and scale need different
/// animations, so they are driven explicitly here instead of through
/// stacked `.animation` modifiers (which would collapse to one).
/// For a grouped capsule (e.g. the Proxies search+bolt pill):
/// members report into a shared binding with
/// UpstreamSharedPressButtonStyle, and the capsule is wrapped in
/// this effect with the group's longest side (two 44pt buttons
/// -> 88, scale ~1.18).
/// Dark mode (v0.2.234 G0-9): the tint is a 0.2 brighten, not an
/// opacity press — implemented with `.brightness(0.2)` rather than
/// a white overlay so it brightens only the painted pixels: a
/// white overlay would paint a visible square over circular /
/// capsule buttons. Brightness 0.2 matches TintPressEffect's white
/// 0.2 overlay for dark glyphs (identical below 0.8, clamped at
/// 1.0 above). The haptic (G0-1) fires here on press-down, once.
struct MergedPressEffect<Content: View>: View {
    var isPressed: Bool
    var longestSide: CGFloat
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var colorScheme
    @State private var opacity: Double = 1
    @State private var brightness: Double = 0
    @State private var scale: CGFloat = 1

    private var pressedScale: CGFloat { 1 + min(0.25, 16 / max(longestSide, 1)) }

    var body: some View {
        content()
            .opacity(opacity)
            .brightness(brightness)
            .scaleEffect(scale)
            .onChange(of: isPressed) { _, pressed in
                if pressed {
                    UpstreamHaptics.tap()
                    withAnimation(nil) {
                        opacity = colorScheme == .dark ? 1 : 0.75
                        brightness = colorScheme == .dark ? 0.2 : 0
                    }
                    // v0.2.218 P2-8: the swell spring is nil
                    // (instant) under Reduce Motion; the opacity
                    // press was already instant.
                    withAnimation(MotionDuration.spring(response: 0.356, dampingFraction: 0.593)) {
                        scale = pressedScale
                    }
                } else {
                    withAnimation(.easeInOut(duration: MotionDuration.seconds(0.25))) {
                        opacity = 1
                        brightness = 0
                    }
                    withAnimation(MotionDuration.spring(response: 0.356, dampingFraction: 0.593)) {
                        scale = 1
                    }
                }
            }
    }
}

/// UIKit-level press tracker (v0.2.241): reports touch-down/up for
/// a view the SwiftUI gesture system cannot reliably see — a Menu
/// label in a system toolbar. A zero-duration
/// UILongPressGestureRecognizer on a transparent overlay UIView
/// fires .began on touch-down and .ended/.cancelled/.failed on
/// lift-off or on a move past 10pt (allowableMovement), which is
/// the scroll-cancel. It never blocks the underlying control:
/// cancelsTouchesInView is false, both touch delays are off, and
/// simultaneous recognition is allowed, so the Menu still opens
/// on the same tap. The view is clear and sized by its overlay
/// frame; it paints nothing.
/// v0.2.242: also used by LogRowView — the row's press used to be
/// tracked with a simultaneous zero-distance SwiftUI DragGesture,
/// but on iOS 17 that drag recognises at touch-down on every row
/// and claims the touch before the ScrollView's pan can start, so
/// the list could only be scrolled via the scrollbar's proxy.
/// A UIKit long-press recogniser with simultaneous recognition
/// coexists with the scroll view's pan the way UIControl presses
/// do (the same reason the Menu tap survives it), so the row gets
/// its Ink press back without eating the pan. Internal (not
/// private) so LogsView can use it.
struct PressTrackerView: UIViewRepresentable {
    @Binding var pressed: Bool

    func makeUIView(context: Context) -> PressTrackerUIView {
        let view = PressTrackerUIView()
        let binding = $pressed
        view.onPressedChange = { binding.wrappedValue = $0 }
        return view
    }

    func updateUIView(_ uiView: PressTrackerUIView, context: Context) {}

    final class PressTrackerUIView: UIView, UIGestureRecognizerDelegate {
        var onPressedChange: ((Bool) -> Void)?

        private lazy var recognizer: UILongPressGestureRecognizer = {
            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
            recognizer.minimumPressDuration = 0
            recognizer.allowableMovement = 10
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }()

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            addGestureRecognizer(recognizer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        @objc private func handlePress(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                onPressedChange?(true)
            case .ended, .cancelled, .failed:
                onPressedChange?(false)
            default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

/// Press feedback for views that are not Buttons (v0.2.216 C4),
/// e.g. Menu labels, which get no ButtonStyle. The merged swell+tint
/// effect is applied; for a Menu inside a TonalButtonGroup, use the
/// group's shared press instead (C3). The haptic (v0.2.234 G0-1)
/// fires inside MergedPressEffect on press-down — do not call
/// UpstreamHaptics.tap() as well.
/// v0.2.241: the press is tracked at the UIKit level
/// (PressTrackerView) — a simultaneous zero-distance DragGesture
/// does not reliably fire on a Menu label in a system toolbar: the
/// Menu is hosted as a UIKit bar-button item and its own control
/// consumes the touch before the SwiftUI gesture system sees it, so
/// every ⋮ button had zero swell (user: "弹跳动画好像没加"). The
/// tracker only observes; the Menu still opens on the same tap.
struct UpstreamPressEffect<Content: View>: View {
    /// Longest side of the pressed item; same size formula as Swell.
    var longestSide: CGFloat = 44
    @ViewBuilder var content: () -> Content
    @State private var pressed = false

    var body: some View {
        MergedPressEffect(isPressed: pressed, longestSide: longestSide) {
            content()
        }
        .overlay {
            PressTrackerView(pressed: $pressed)
        }
        .onDisappear { pressed = false }
    }
}

/// A ButtonStyle that reports its pressed state through a binding
/// instead of painting its own press feedback (v0.2.215): the Proxies
/// search+bolt capsule swells as ONE unit when either of its two
/// buttons is pressed (upstream ElasticPress on the TonalButtonGroup),
/// so the press state is shared and the capsule applies the scale
/// itself. The two buttons each report into the same binding; the
/// capsule scales 1.125 while either is held, spring release, exactly
/// like UpstreamSwellButtonStyle.
/// v0.2.234 (G0-1): this style reports ONLY — it fires no haptic.
/// The wrapping MergedPressEffect fires the one light impact on
/// press-down, so adding UpstreamHaptics.tap() here (or in the
/// member buttons' actions) would double-fire.
struct UpstreamSharedPressButtonStyle: ButtonStyle {
    @Binding var pressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, isPressed in
                pressed = isPressed
            }
    }
}

/// Upstream-style top-right bar button (v0.2.192): a BARE icon —
/// 16pt SF Symbol glyph, plain style, 44pt tap frame, no
/// background. Upstream's `AppBarActionButton` is a bare
/// `IconButton`; the Scaffold groups the first two shown actions
/// into a `TonalButtonGroup` pill and renders the rest bare
/// (`scaffold.dart:626-640`, `scaffold_actions.dart:35-36`:
/// `_maxBarButtons = 3`, `_maxGroupedActions = 2`). The 44pt
/// white circle this used to paint (v0.2.165–191) is our own
/// invention — upstream has no such thing — so it is gone.
/// Glyphs: `ellipsis` for ⋯ menus (never `ellipsis.circle`),
/// `square.and.pencil` for ✎ quick-edit. Add buttons use plain
/// `plus` (not `plus.circle`) + a tonal pill at the call site —
/// v0.2.196, user request (IMG_1509); see the
/// UpstreamBarButtonGroup note.
/// The containing surface matters: upstream raisedSurfaceLevel is page → card,
/// card → block. Keep legacy callers (including card-contained controls) intact.
/// Dark/custom themes deliberately retain their existing semantic tonal fill.
enum UpstreamBarBackgroundRole {
    case legacyTonal
    case pageRaised
    case cardRaised

    var fill: Color {
        guard !ThemeStore.shared.isDark, ConcordTheme.usesUpstreamDefaultPalette else {
            return ConcordTheme.tonalFill
        }
        switch self {
        case .pageRaised: return ConcordTheme.cardBackground
        case .cardRaised, .legacyTonal: return ConcordTheme.tonalFill
        }
    }
}

struct UpstreamBarButton: View {
    let systemName: String
    let label: String
    let role: ButtonRole?
    /// v0.2.198: when true, the tonal pill is painted INSIDE the
    /// label (on the 44x44 frame). A `.background` applied OUTSIDE
    /// this button (or a Menu) does not reliably render in a
    /// toolbar — that is why the v0.2.196 "+" pills never showed
    /// on-device. Call sites must pass tonal: true, never an
    /// outer .background.
    let tonal: Bool
    /// v0.2.233: when true, a white cardBackground circle is
    /// painted instead (Android/MuYu top-bar buttons — Logs
    /// filter + ⋯, Resources refresh). Same 44x44 frame; on a
    /// square frame Capsule() renders as a circle, so only the
    /// fill changes.
    let whiteCircle: Bool
    let backgroundRole: UpstreamBarBackgroundRole
    let action: () -> Void

    init(systemName: String, label: String, role: ButtonRole? = nil, tonal: Bool = false, whiteCircle: Bool = false, backgroundRole: UpstreamBarBackgroundRole = .legacyTonal, action: @escaping () -> Void) {
        self.systemName = systemName
        self.label = label
        self.role = role
        self.tonal = tonal
        self.whiteCircle = whiteCircle
        self.backgroundRole = backgroundRole
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16))
                .foregroundStyle(ConcordTheme.onSurface)
                .frame(width: 44, height: 44)
                .background(whiteCircle ? ConcordTheme.cardBackground : (tonal ? backgroundRole.fill : Color.clear), in: Capsule())
                .accessibilityLabel(label)
        }
        // v0.2.216 C3: top-bar buttons are swell + tint together.
        .buttonStyle(UpstreamSwellTintButtonStyle())
    }
}

/// Menu variant of UpstreamBarButton: the same bare 16pt icon
/// whose label is the button and whose content supplies the menu
/// items. (v0.2.192: white circle removed, same as above.)
struct UpstreamBarButtonMenu<Content: View>: View {
    let systemName: String
    let label: String
    /// v0.2.198: see UpstreamBarButton.tonal — the pill must be
    /// painted INSIDE the label; a `.background` on the Menu
    /// container does not render in a toolbar.
    /// NOTE: explicit init (not memberwise) — a stored `tonal`
    /// with a default value is silently DROPPED from the
    /// synthesized memberwise init (the compiler keeps only
    /// `init(systemName:label:content:)`), so call sites passing
    /// `tonal: true` fail with "extra arguments" + "Content could
    /// not be inferred" (v0.2.198 CI round 1, MitmModulesView:393,
    /// ScriptsView:171). The explicit init keeps `tonal:` working.
    let tonal: Bool
    /// v0.2.233: white cardBackground circle instead of the bare
    /// icon / tonal pill — see UpstreamBarButton.whiteCircle.
    let whiteCircle: Bool
    /// v0.2.239: glyph rotation in degrees — the ⋮ menus use a
    /// rotated `ellipsis` (90°) because `ellipsis.vertical`
    /// does not render on iOS 17.6.1 (IMG_1620/1622: empty white
    /// circles). Default 0 = no rotation.
    let glyphRotation: Double
    @ViewBuilder let content: () -> Content

    init(systemName: String, label: String, tonal: Bool = false, whiteCircle: Bool = false, glyphRotation: Double = 0, @ViewBuilder content: @escaping () -> Content) {
        self.systemName = systemName
        self.label = label
        self.tonal = tonal
        self.whiteCircle = whiteCircle
        self.glyphRotation = glyphRotation
        self.content = content
    }

    var body: some View {
        Menu {
            content()
        } label: {
            // v0.2.216 C4: a Menu label gets no ButtonStyle, so it
            // had zero press feedback. The merged swell+tint effect
            // is applied via a simultaneous drag (the Menu still
            // receives the tap).
            UpstreamPressEffect {
                Image(systemName: systemName)
                    .rotationEffect(.degrees(glyphRotation))
                    .font(.system(size: 16))
                    .foregroundStyle(ConcordTheme.onSurface)
                    .frame(width: 44, height: 44)
                    .background(whiteCircle ? ConcordTheme.cardBackground : (tonal ? ConcordTheme.tonalFill : Color.clear), in: Capsule())
                    .accessibilityLabel(label)
            }
        }
    }
}

/// Shared-pill variant (v0.2.192): two glyphs in one tonal pill —
/// upstream's `TonalButtonGroup`, the shape the Scaffold gives the
/// first two shown actions when more than one is shown. The containing surface
/// chooses the raised fill; legacy callers keep their existing tonal fill. Use ONLY
/// for a pair upstream actually groups (e.g. Profiles sync+sort,
/// Proxies search+test-all, Logs search+filter); a lone action is
/// a bare `UpstreamBarButton`, never a one-item pill — EXCEPT the
/// add (+) buttons (v0.2.196): the user explicitly asked
/// (2026-11-30, IMG_1509) for a rounded tonal background on the
/// bare `plus.circle` top-bar buttons, whose glyph-built-in circle
/// outline reads as an unfinished bare icon. Those call sites use
/// a plain `plus` glyph + `tonal: true` on UpstreamBarButton /
/// UpstreamBarButtonMenu (one clean disc); this is a deliberate
/// deviation from upstream, applied ONLY to the add buttons.
/// v0.2.198: the pill is painted INSIDE the label by the component
/// — a `.background` on a Menu container never rendered in a
/// toolbar, which is why the v0.2.196 pills did not show on-device.
struct UpstreamBarButtonGroup: View {
    let firstSystemName: String
    let firstLabel: String
    let firstAction: () -> Void
    let firstDisabled: Bool
    let secondSystemName: String
    let secondLabel: String
    let secondAction: () -> Void
    let secondDisabled: Bool
    let backgroundRole: UpstreamBarBackgroundRole
    /// v0.2.216 C3: shared pressed state for the whole capsule —
    /// either button held swells + tints the capsule as one unit.
    @State private var groupPressed = false

    init(
        firstSystemName: String,
        firstLabel: String,
        firstAction: @escaping () -> Void,
        firstDisabled: Bool = false,
        secondSystemName: String,
        secondLabel: String,
        secondAction: @escaping () -> Void,
        secondDisabled: Bool = false,
        backgroundRole: UpstreamBarBackgroundRole = .legacyTonal
    ) {
        self.firstSystemName = firstSystemName
        self.firstLabel = firstLabel
        self.firstAction = firstAction
        self.firstDisabled = firstDisabled
        self.secondSystemName = secondSystemName
        self.secondLabel = secondLabel
        self.secondAction = secondAction
        self.secondDisabled = secondDisabled
        self.backgroundRole = backgroundRole
    }

    var body: some View {
        // v0.2.216 C3: a TonalButtonGroup is ONE ElasticPress — the
        // whole capsule swells + tints when either button is held.
        // The two buttons report into a shared pressed binding
        // (UpstreamSharedPressButtonStyle, v0.2.215 pattern) and the
        // capsule applies the merged effect; the members are plain.
        // Longest side 88 (two 44pt buttons) -> scale ~1.18.
        MergedPressEffect(isPressed: groupPressed, longestSide: 88) {
            HStack(spacing: 0) {
                Button(action: firstAction) {
                    Image(systemName: firstSystemName)
                        .font(.system(size: 16))
                        .foregroundStyle(ConcordTheme.onSurface)
                        .frame(width: 44, height: 44)
                        .accessibilityLabel(firstLabel)
                }
                .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $groupPressed))
                .disabled(firstDisabled)
                Button(action: secondAction) {
                    Image(systemName: secondSystemName)
                        .font(.system(size: 16))
                        .foregroundStyle(ConcordTheme.onSurface)
                        .frame(width: 44, height: 44)
                        .accessibilityLabel(secondLabel)
                }
                .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $groupPressed))
                .disabled(secondDisabled)
            }
            .background(backgroundRole.fill, in: Capsule())
        }
    }
}

private struct UpstreamNavBarModifier: ViewModifier {
    let title: String

    private var leadingContent: some View {
        HStack(spacing: 12) {
            UpstreamBackButton()
            Text(title)
                .font(.body.weight(.regular))
                .foregroundStyle(ConcordTheme.onSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
        }
        // Native leading toolbars can otherwise negotiate only the back
        // button plus spacing, compressing the title to zero width.
        .fixedSize(horizontal: true, vertical: false)
    }

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .concordNavBarBackground()
            .toolbar {
                // Apple's ToolbarContent API (iOS 26), not a View
                // modifier. Hide ONLY this leading group's extra glass;
                // trailing page actions and the native bar stay present.
                // Compiler guard keeps Xcode 16 / iOS 17 builds viable.
#if compiler(>=6.2)
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .topBarLeading) { leadingContent }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .topBarLeading) { leadingContent }
                }
#else
                ToolbarItem(placement: .topBarLeading) { leadingContent }
#endif
            }
    }
}

/// One upstream-style card section (v0.2.159): optional 17pt semibold
/// grey header above a 24pt-radius card with no shadow. The header
/// sits 16pt inside the card edge (32pt from the screen edge) and
/// 12pt above the card (IMG_1406). Rows are supplied with explicit
/// UpstreamDividers between them.
struct UpstreamCardSection<Content: View>: View {
    let header: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        // v0.2.233: header→card gap 12→8 (Android 1:1, Resources +
        // Network audits) — the 12 was IMG_1406's estimate; the
        // Android shots measure ~8.
        VStack(alignment: .leading, spacing: 8) {
            if let header {
                Text(header)
                    .font(.headline)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    .padding(.leading, 16)
            }
            VStack(spacing: 0) { content() }
                .background(
                    ConcordTheme.cardBackground,
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                )
        }
    }
}

/// Upstream row divider (v0.2.159): 1px hairline in onSurface at 14%.
/// Upstream draws a row's separator from where its title starts
/// (prism_ui list_row_separator.dart): 56pt from the card edge when the
/// row has a 24pt leading glyph, 16pt when it has none, 72pt for the
/// Shortcuts action rows whose leading tile is 40pt (16 + 40 + 16).
/// (IMG_1406: #DCD9DB, x216–1079). Trailing is always 16pt from the
/// card edge.
struct UpstreamDivider: View {
    var leading: CGFloat = 56
    var trailing: CGFloat = 16

    var body: some View {
        Rectangle()
            .fill(ConcordTheme.onSurface.opacity(0.14))
            .frame(height: 1 / UIScreen.main.scale)
            .padding(.leading, leading)
            .padding(.trailing, trailing)
    }
}

/// Upstream LabelWell (v0.2.159, record.dart, list size 40): the inset
/// well leading the HTTP/DNS feed rows — a 40pt rounded square with
/// the label centred, sized by label length (≤3 chars subheadline 15
/// semibold mono, 4 chars caption1 12, longer caption2 11).
struct UpstreamLabelWell: View {
    let label: String

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.secondary.opacity(0.15))
            Text(label)
                .font((label.count <= 3 ? Font.subheadline : (label.count == 4 ? Font.caption : Font.caption2)).weight(.semibold))
                .monospaced()
                .foregroundStyle(ConcordTheme.onSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(width: 40, height: 40)
    }
}

/// Grey 24pt leading row icon (upstream Glyph.size 24, colour
/// onSurfaceVariant — never the accent).
struct UpstreamRowIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 22, weight: .regular))
            .foregroundStyle(ConcordTheme.onSurfaceVariant)
            .frame(width: 24, height: 24)
    }
}

/// Grey trailing chevron for nav rows (upstream Glyphs.chevronForward,
/// colour onSurfaceVariant). Custom-drawn: upstream's glyph ink is
/// 6.3pt wide, 12pt tall (IMG_1406) with its right edge 22pt from the
/// card edge, so the view carries 6pt trailing padding inside the
/// row's 16pt inset.
struct UpstreamChevron: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: 6.5, y: 6))
            path.addLine(to: CGPoint(x: 0, y: 12))
        }
        .stroke(ConcordTheme.onSurfaceVariant, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        .frame(width: 6.5, height: 12)
        .padding(.trailing, 6)
    }
}

/// Upstream Switch as a ToggleStyle (v0.2.159, prism_ui switch.dart):
/// 52×32 track, 24pt thumb. OFF track is the solid mid-grey
/// surfaceContainerHighest and the OFF thumb is the grey outline
/// (IMG_1406: #E4E2E4 / #717786 — NOT the iOS light track + white
/// knob); ON track is the accent, ON thumb white. 240ms ease-in-out.
/// Apply to every Toggle on Tools pages. The whole row toggles,
/// the same as upstream's ListItem.toggle.
/// v0.2.203 (switch effects, prism_ui switch.dart): the thumb
/// GROWS to 40pt on press (_heldThumb, 150 ms easeOutCubic) and
/// turns WHITE while pressed; a tap lifts it then slides it across
/// (200 ms tap-lift, then the 240 ms easeInOutCubic slide); the
/// thumb can be DRAGGED horizontally (linear while dragging, flips
/// on release at position >= 0.5); a shadow appears while lifted.
/// The drag gesture is high-priority on the track so it wins over
/// the row Button's tap; the Button still handles taps on the
/// label and the gap. Colors are unchanged — only the motion is new.
/// v0.2.168 (B): `hidesLabel` skips `configuration.label` when the
/// row already draws the title (a row that draws its own title
/// next to a labelsHidden Toggle — drawing it again here showed
/// every title twice). An explicit parameter, not `\.labelsHidden`: that environment key is not
/// public API, and iOS 17 does not forward the hidden state to
/// custom toggle styles at all, so reading the environment would
/// silently do nothing on iOS 17.6.1. Without it the label is drawn
/// exactly as before, so standalone toggles keep theirs.
struct UpstreamToggleStyle: ToggleStyle {
    var hidesLabel: Bool = false
    /// v0.2.234 (Network (c)): when > 0, the card inset is applied
    /// INSIDE the Button label (horizontal padding + 10pt vertical
    /// + 56pt min height) instead of outside the Toggle — the Ink
    /// overlay is painted on the label, so the ink then covers the
    /// whole row INCLUDING the padding. Use 16 for toggle rows
    /// that are direct children of a card (NetworkSettingsView);
    /// the default 0 keeps every other toggle exactly as before.
    /// The row's title must be the Toggle's own label
    /// (hidesLabel: false) for the label to span the row.
    var rowPadding: CGFloat = 0

    func makeBody(configuration: Configuration) -> some View {
        Button(action: {
            withAnimation(.easeInOut(duration: 0.24)) { configuration.isOn.toggle() }
        }) {
            HStack {
                if !hidesLabel {
                    configuration.label
                }
                Spacer()
                // v0.2.203 (fix, CI round 1): ToggleStyleConfiguration
                // declares `@Binding var isOn: Bool` — `configuration.isOn`
                // is the wrapped Bool, `configuration.$isOn` is the
                // Binding<Bool> the track needs. Passing the Bool
                // failed to compile ("cannot convert value 'isOn' of
                // type 'Bool' to expected type 'Binding<Bool>'").
                UpstreamSwitchTrack(isOn: configuration.$isOn)
            }
            // v0.2.234 (Network (c)): the card inset lives inside
            // the label when rowPadding > 0 (see above). The
            // vertical padding + min height match the 56pt row
            // geometry; both are no-ops at the default 0.
            .padding(.horizontal, rowPadding)
            .padding(.vertical, rowPadding > 0 ? 10 : 0)
            .frame(minHeight: rowPadding > 0 ? 56 : 0)
        }
        // v0.2.216 C5: row-level Ink — upstream's toggle row shows the
        // state layer over the whole row INCLUDING the switch area.
        // The Ink covers the Button's label (title + switch); with
        // rowPadding the label also carries the card inset, so the
        // Ink covers the padding too. The overlay never claims
        // touches (allowsHitTesting(false) in the style), so the
        // switch track's drag still reaches the track. The haptic
        // (v0.2.234 G0-1) comes from the Ink style on label taps;
        // track taps fire it from the track's drag instead (the
        // track's high-priority gesture wins over the Button, so
        // the two never fire for the same press).
        .buttonStyle(UpstreamInkButtonStyle())
    }
}

/// The switch track + thumb with upstream's press/drag motion
/// (v0.2.203, prism_ui switch.dart). Only used by
/// UpstreamToggleStyle, so it lives here; the row Button above
/// still owns taps on the label and the gap.
private struct UpstreamSwitchTrack: View {
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    /// 0 = rest, 1 = fully pressed (thumb 40pt, white, shadow).
    @State private var pressAmount: CGFloat = 0
    /// Drag progress 0...1 while the thumb is being dragged; nil
    /// when the thumb rests on the isOn position.
    @State private var dragProgress: CGFloat? = nil
    @State private var dragStartProgress: CGFloat = 0
    @State private var dragMoved = false
    /// Token for the 200 ms tap-lift hold: a second tap drops a
    /// stale hold so the thumb never sticks grown.
    @State private var pressToken = 0

    /// Thumb diameter: 24pt at rest, 40pt fully pressed.
    private var thumbDiameter: CGFloat { 24 + 16 * pressAmount }
    /// Thumb position 0 (off) ... 1 (on): dragging follows the
    /// finger, otherwise the isOn position.
    private var progress: CGFloat { dragProgress ?? (isOn ? 1 : 0) }
    /// Thumb center x in the 52pt track: 16 (off) to 36 (on) —
    /// a 20pt travel (trackWidth - trackHeight), 4pt padding
    /// either side at rest.
    private var thumbCenterX: CGFloat { 16 + 20 * progress }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard isEnabled else { return }
                if dragProgress == nil {
                    // v0.2.234 (G0-1): the shared light haptic, once,
                    // on press-down. The track's high-priority drag
                    // wins over the Toggle Button for track taps, so
                    // the Button's Ink haptic does not fire for the
                    // same press — no double-fire.
                    UpstreamHaptics.tap()
                    dragStartProgress = isOn ? 1 : 0
                    dragMoved = false
                    withAnimation(.easeOut(duration: 0.15)) { pressAmount = 1 }
                }
                let dx = value.translation.width
                if abs(dx) > 2 { dragMoved = true }
                dragProgress = min(max(dragStartProgress + dx / 20, 0), 1)
            }
            .onEnded { _ in
                guard isEnabled else { return }
                let wasDrag = dragMoved
                let p = dragProgress ?? (isOn ? 1 : 0)
                dragProgress = nil
                dragMoved = false
                if wasDrag {
                    // Drag release: the thumb drops at once and the
                    // switch settles by position (upstream flips at
                    // >= 0.5); no slide is needed when it already
                    // rests on the target side.
                    withAnimation(.easeOut(duration: 0.15)) { pressAmount = 0 }
                    let target = p >= 0.5
                    if target != isOn {
                        withAnimation(.easeInOut(duration: 0.24)) { isOn = target }
                    }
                } else {
                    // Tap: flip with the 240 ms slide, keep the
                    // thumb lifted 200 ms (_tapLift) while it
                    // slides, then drop it.
                    withAnimation(.easeInOut(duration: 0.24)) { isOn.toggle() }
                    pressToken += 1
                    let token = pressToken
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        guard token == self.pressToken else { return }
                        withAnimation(.easeOut(duration: 0.15)) { self.pressAmount = 0 }
                    }
                }
            }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(isOn ? ConcordTheme.accent : ConcordTheme.toggleTrackOff)
                .frame(width: 52, height: 32)
            Circle()
                .fill(isOn ? Color.white : ConcordTheme.toggleThumbOff)
                .frame(width: thumbDiameter, height: thumbDiameter)
                // Pressed thumb lerps toward white (upstream
                // Color.lerp toward white by press); ON it is
                // white already, so the overlay is invisible there.
                .overlay(Circle().fill(Color.white.opacity(pressAmount)))
                .offset(x: thumbCenterX - thumbDiameter / 2)
                // Shadow while lifted (upstream: alpha 0.2 * lift,
                // offset 0/2, blur 6).
                .shadow(color: .black.opacity(0.2 * pressAmount), radius: 6, x: 0, y: 2)
                // The slide animates on isOn (tap, drag release,
                // VoiceOver, programmatic); the drag itself does
                // not (dragProgress changes carry no animation, so
                // the thumb follows the finger linearly).
                .animation(.easeInOut(duration: 0.24), value: isOn)
        }
        .frame(width: 52, height: 32)
        .highPriorityGesture(dragGesture)
    }
}

/// One 56pt upstream nav row: grey icon, 17pt regular title, optional
/// 15pt grey subtitle under the title, optional 11pt semibold grey
/// trailing value, grey chevron. The whole row is the tap target.
/// The content is split out so a NavigationLink label can use it
/// directly — a Button inside a link label swallows the tap.
struct UpstreamNavRowContent: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var value: String? = nil

    var body: some View {
        HStack(spacing: 16) {
            UpstreamRowIcon(systemName: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(ConcordTheme.onSurface)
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
            UpstreamChevron()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

struct UpstreamNavRow: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var value: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            UpstreamNavRowContent(icon: icon, title: title, subtitle: subtitle, value: value)
        }
        .buttonStyle(UpstreamInkButtonStyle())
    }
}

// MARK: - Card header (small icon + bold title)

struct CardTitleRow: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.callout.weight(.semibold))
                .foregroundStyle(ConcordTheme.onSurface)
            Text(title)
                .font(.caption.weight(.semibold))
            Spacer()
        }
    }
}

// MARK: - Pale capsule badge ("未运行" grey, "全部可用" green, "11 超时" orange)

struct PillBadge: View {
    let text: String
    let tint: Color
    /// When true, a 6pt dot is drawn before the text (FlClash chips
    /// show a dot while running).
    var dot: Bool = false
    /// v0.2.219: the _IpChips chips are caption1 12pt semibold
    /// (upstream AppTextStyle.caption1), while the status pill and
    /// the other badges stay caption2 11pt — the default keeps
    /// every existing call site identical.
    var font: Font = .caption2.weight(.semibold)

    var body: some View {
        HStack(spacing: 6) {
            if dot {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(font)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(tint.opacity(0.14), in: Capsule())
        .foregroundStyle(tint)
    }
}

// MARK: - Skeleton bar (FlClash SkeletonPill / inactive bars)
///
/// True base colour for the light-mode bars. Measured from the
/// FlClash reference (IMG_1115-2, 1170x2532): every bar — IP
/// (140x18), the two chips (48x28, 72x28) and the org bar (96x12)
/// — renders RGB (233,231,232) = #E9E7E8, while the card bg is
/// (252,248,249) and the wave is (239,237,240) = #EFEDF0. The
/// source's literal 0xB3ECE9EB (#ECE9EB @ 0.7) does NOT reproduce
/// this: composited over the card bg it renders (241,238,239) and
/// over the wave (237,234,237) — visibly too light. So the bars
/// are OPAQUE #E9E7E8 in light mode: the render is exactly the
/// measured colour no matter what sits behind them (the wave edge
/// crosses the bars). In dark mode the source literal is kept
/// (#ECE9EB @ 0.7), which reads as a muted grey on a dark card.

struct SkeletonBar: View {
    let width: CGFloat
    let height: CGFloat
    /// True while running and waiting for the probe (pulsing);
    /// false for the static not-running bars.
    var animated: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @State private var pulse = false

    /// Light mode: opaque #E9E7E8 (measured — see comment above).
    /// Dark mode: static bars keep the source literal #ECE9EB @
    /// 0.7; pulsing bars use white 15% (the source's
    /// surfaceContainerHighest is theme-dependent).
    private var barColor: Color {
        if colorScheme == .dark {
            return animated ? Color.white.opacity(0.15) : Color(red: 0.925, green: 0.914, blue: 0.922)
        }
        return Color(red: 233.0 / 255.0, green: 231.0 / 255.0, blue: 232.0 / 255.0)
    }

    private var barOpacity: CGFloat {
        if animated { return pulse ? 1.0 : 0.5 }
        return colorScheme == .dark ? 0.7 : 1.0
    }

    var body: some View {
        Capsule()
            .fill(barColor)
            .opacity(barOpacity)
            .frame(width: width, height: height)
            .onAppear {
                guard animated else { return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
    }
}

// MARK: - Relative time ("刚刚" / "3 分钟前" / "2 小时前" / "5 天前")

enum ConcordRelativeTime {
    static func string(since date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(seconds / 60) 分钟前" }
        if seconds < 86_400 { return "\(seconds / 3600) 小时前" }
        return "\(seconds / 86_400) 天前"
    }

    /// Whole days from now until an epoch-seconds expiry; 0 when the
    /// expiry is absent or already past.
    static func daysUntil(epochSeconds: Int64) -> Int {
        guard epochSeconds > 0 else { return 0 }
        let remaining = TimeInterval(epochSeconds) - Date().timeIntervalSince1970
        guard remaining > 0 else { return 0 }
        return Int(remaining / 86_400)
    }
}

// MARK: - Byte split for big numbers ("0" + "B", "1.5" + "MB")

enum ConcordBytes {
    static func split(_ value: Int64) -> (number: String, unit: String) {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = Double(value)
        var i = 0
        while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
        var number = String(format: "%.1f", v)
        if number.hasSuffix(".0") { number.removeLast(2) }
        return (number, units[i])
    }
}

// MARK: - FlClash status-card geometry (transcribed from prism_ui)
//
// Outlines generated from the FlClash source
// (plugins/prism_ui/lib/shapes/{material_shapes,rounded_polygon,morph}.dart):
// the RoundedPolygon corner math was re-implemented in Python and the
// resulting unit-square outlines were sampled by arc length (start at the
// top, clockwise). morphCircle is RoundedPolygon.circle(10 vertices,
// radius 0.5) which is a true circle; morphStar is cookie9Sided =
// star(9, innerRadius 0.8, rounding 0.5) rotated -90 degrees and
// normalized; clover is clover4Leaf = _customPolygon seeds
// (0.5, 0.074) unrounded + (0.725, -0.099) rounding 0.476, 4 reps
// mirrored, normalized. The morph lerps matching arc-length samples,
// which is what Morph.asCubics does (it matches cubics by outline
// progress and lerps their control points).

enum FlClashShapes {
// Generated from FlClash prism_ui RoundedPolygon geometry
// (plugins/prism_ui/lib/shapes/{material_shapes,rounded_polygon,morph}.dart).
// Unit-square outlines, sampled by arc length, starting at the top, clockwise.
// morphCircle: RoundedPolygon.circle(10 vertices, r 0.5) = true circle.
// morphStar: cookie9Sided = star(9, inner 0.8, rounding 0.5) rotated -90deg, normalized.
// cookie12: cookie12Sided = star(12, inner 0.8, rounding 0.5) rotated -90deg, normalized.
// clover: clover4Leaf = _customPolygon seeds (0.5,0.074) + (0.725,-0.099) r 0.476, reps 4 mirrored, normalized.
    static let morphCircle: [CGPoint] = [
        CGPoint(x: 0.5000, y: 0.0000), CGPoint(x: 0.5174, y: 0.0003), CGPoint(x: 0.5349, y: 0.0012), CGPoint(x: 0.5523, y: 0.0027),
        CGPoint(x: 0.5696, y: 0.0049), CGPoint(x: 0.5868, y: 0.0076), CGPoint(x: 0.6040, y: 0.0109), CGPoint(x: 0.6210, y: 0.0149),
        CGPoint(x: 0.6378, y: 0.0194), CGPoint(x: 0.6545, y: 0.0245), CGPoint(x: 0.6710, y: 0.0302), CGPoint(x: 0.6873, y: 0.0364),
        CGPoint(x: 0.7034, y: 0.0432), CGPoint(x: 0.7192, y: 0.0506), CGPoint(x: 0.7347, y: 0.0585), CGPoint(x: 0.7500, y: 0.0670),
        CGPoint(x: 0.7650, y: 0.0760), CGPoint(x: 0.7796, y: 0.0855), CGPoint(x: 0.7939, y: 0.0955), CGPoint(x: 0.8078, y: 0.1060),
        CGPoint(x: 0.8214, y: 0.1170), CGPoint(x: 0.8346, y: 0.1284), CGPoint(x: 0.8473, y: 0.1403), CGPoint(x: 0.8597, y: 0.1527),
        CGPoint(x: 0.8716, y: 0.1654), CGPoint(x: 0.8830, y: 0.1786), CGPoint(x: 0.8940, y: 0.1922), CGPoint(x: 0.9045, y: 0.2061),
        CGPoint(x: 0.9145, y: 0.2204), CGPoint(x: 0.9240, y: 0.2350), CGPoint(x: 0.9330, y: 0.2500), CGPoint(x: 0.9415, y: 0.2653),
        CGPoint(x: 0.9494, y: 0.2808), CGPoint(x: 0.9568, y: 0.2966), CGPoint(x: 0.9636, y: 0.3127), CGPoint(x: 0.9698, y: 0.3290),
        CGPoint(x: 0.9755, y: 0.3455), CGPoint(x: 0.9806, y: 0.3622), CGPoint(x: 0.9851, y: 0.3790), CGPoint(x: 0.9891, y: 0.3960),
        CGPoint(x: 0.9924, y: 0.4132), CGPoint(x: 0.9951, y: 0.4304), CGPoint(x: 0.9973, y: 0.4477), CGPoint(x: 0.9988, y: 0.4651),
        CGPoint(x: 0.9997, y: 0.4826), CGPoint(x: 1.0000, y: 0.5000), CGPoint(x: 0.9997, y: 0.5174), CGPoint(x: 0.9988, y: 0.5349),
        CGPoint(x: 0.9973, y: 0.5523), CGPoint(x: 0.9951, y: 0.5696), CGPoint(x: 0.9924, y: 0.5868), CGPoint(x: 0.9891, y: 0.6040),
        CGPoint(x: 0.9851, y: 0.6210), CGPoint(x: 0.9806, y: 0.6378), CGPoint(x: 0.9755, y: 0.6545), CGPoint(x: 0.9698, y: 0.6710),
        CGPoint(x: 0.9636, y: 0.6873), CGPoint(x: 0.9568, y: 0.7034), CGPoint(x: 0.9494, y: 0.7192), CGPoint(x: 0.9415, y: 0.7347),
        CGPoint(x: 0.9330, y: 0.7500), CGPoint(x: 0.9240, y: 0.7650), CGPoint(x: 0.9145, y: 0.7796), CGPoint(x: 0.9045, y: 0.7939),
        CGPoint(x: 0.8940, y: 0.8078), CGPoint(x: 0.8830, y: 0.8214), CGPoint(x: 0.8716, y: 0.8346), CGPoint(x: 0.8597, y: 0.8473),
        CGPoint(x: 0.8473, y: 0.8597), CGPoint(x: 0.8346, y: 0.8716), CGPoint(x: 0.8214, y: 0.8830), CGPoint(x: 0.8078, y: 0.8940),
        CGPoint(x: 0.7939, y: 0.9045), CGPoint(x: 0.7796, y: 0.9145), CGPoint(x: 0.7650, y: 0.9240), CGPoint(x: 0.7500, y: 0.9330),
        CGPoint(x: 0.7347, y: 0.9415), CGPoint(x: 0.7192, y: 0.9494), CGPoint(x: 0.7034, y: 0.9568), CGPoint(x: 0.6873, y: 0.9636),
        CGPoint(x: 0.6710, y: 0.9698), CGPoint(x: 0.6545, y: 0.9755), CGPoint(x: 0.6378, y: 0.9806), CGPoint(x: 0.6210, y: 0.9851),
        CGPoint(x: 0.6040, y: 0.9891), CGPoint(x: 0.5868, y: 0.9924), CGPoint(x: 0.5696, y: 0.9951), CGPoint(x: 0.5523, y: 0.9973),
        CGPoint(x: 0.5349, y: 0.9988), CGPoint(x: 0.5174, y: 0.9997), CGPoint(x: 0.5000, y: 1.0000), CGPoint(x: 0.4826, y: 0.9997),
        CGPoint(x: 0.4651, y: 0.9988), CGPoint(x: 0.4477, y: 0.9973), CGPoint(x: 0.4304, y: 0.9951), CGPoint(x: 0.4132, y: 0.9924),
        CGPoint(x: 0.3960, y: 0.9891), CGPoint(x: 0.3790, y: 0.9851), CGPoint(x: 0.3622, y: 0.9806), CGPoint(x: 0.3455, y: 0.9755),
        CGPoint(x: 0.3290, y: 0.9698), CGPoint(x: 0.3127, y: 0.9636), CGPoint(x: 0.2966, y: 0.9568), CGPoint(x: 0.2808, y: 0.9494),
        CGPoint(x: 0.2653, y: 0.9415), CGPoint(x: 0.2500, y: 0.9330), CGPoint(x: 0.2350, y: 0.9240), CGPoint(x: 0.2204, y: 0.9145),
        CGPoint(x: 0.2061, y: 0.9045), CGPoint(x: 0.1922, y: 0.8940), CGPoint(x: 0.1786, y: 0.8830), CGPoint(x: 0.1654, y: 0.8716),
        CGPoint(x: 0.1527, y: 0.8597), CGPoint(x: 0.1403, y: 0.8473), CGPoint(x: 0.1284, y: 0.8346), CGPoint(x: 0.1170, y: 0.8214),
        CGPoint(x: 0.1060, y: 0.8078), CGPoint(x: 0.0955, y: 0.7939), CGPoint(x: 0.0855, y: 0.7796), CGPoint(x: 0.0760, y: 0.7650),
        CGPoint(x: 0.0670, y: 0.7500), CGPoint(x: 0.0585, y: 0.7347), CGPoint(x: 0.0506, y: 0.7192), CGPoint(x: 0.0432, y: 0.7034),
        CGPoint(x: 0.0364, y: 0.6873), CGPoint(x: 0.0302, y: 0.6710), CGPoint(x: 0.0245, y: 0.6545), CGPoint(x: 0.0194, y: 0.6378),
        CGPoint(x: 0.0149, y: 0.6210), CGPoint(x: 0.0109, y: 0.6040), CGPoint(x: 0.0076, y: 0.5868), CGPoint(x: 0.0049, y: 0.5696),
        CGPoint(x: 0.0027, y: 0.5523), CGPoint(x: 0.0012, y: 0.5349), CGPoint(x: 0.0003, y: 0.5174), CGPoint(x: 0.0000, y: 0.5000),
        CGPoint(x: 0.0003, y: 0.4826), CGPoint(x: 0.0012, y: 0.4651), CGPoint(x: 0.0027, y: 0.4477), CGPoint(x: 0.0049, y: 0.4304),
        CGPoint(x: 0.0076, y: 0.4132), CGPoint(x: 0.0109, y: 0.3960), CGPoint(x: 0.0149, y: 0.3790), CGPoint(x: 0.0194, y: 0.3622),
        CGPoint(x: 0.0245, y: 0.3455), CGPoint(x: 0.0302, y: 0.3290), CGPoint(x: 0.0364, y: 0.3127), CGPoint(x: 0.0432, y: 0.2966),
        CGPoint(x: 0.0506, y: 0.2808), CGPoint(x: 0.0585, y: 0.2653), CGPoint(x: 0.0670, y: 0.2500), CGPoint(x: 0.0760, y: 0.2350),
        CGPoint(x: 0.0855, y: 0.2204), CGPoint(x: 0.0955, y: 0.2061), CGPoint(x: 0.1060, y: 0.1922), CGPoint(x: 0.1170, y: 0.1786),
        CGPoint(x: 0.1284, y: 0.1654), CGPoint(x: 0.1403, y: 0.1527), CGPoint(x: 0.1527, y: 0.1403), CGPoint(x: 0.1654, y: 0.1284),
        CGPoint(x: 0.1786, y: 0.1170), CGPoint(x: 0.1922, y: 0.1060), CGPoint(x: 0.2061, y: 0.0955), CGPoint(x: 0.2204, y: 0.0855),
        CGPoint(x: 0.2350, y: 0.0760), CGPoint(x: 0.2500, y: 0.0670), CGPoint(x: 0.2653, y: 0.0585), CGPoint(x: 0.2808, y: 0.0506),
        CGPoint(x: 0.2966, y: 0.0432), CGPoint(x: 0.3127, y: 0.0364), CGPoint(x: 0.3290, y: 0.0302), CGPoint(x: 0.3455, y: 0.0245),
        CGPoint(x: 0.3622, y: 0.0194), CGPoint(x: 0.3790, y: 0.0149), CGPoint(x: 0.3960, y: 0.0109), CGPoint(x: 0.4132, y: 0.0076),
        CGPoint(x: 0.4304, y: 0.0049), CGPoint(x: 0.4477, y: 0.0027), CGPoint(x: 0.4651, y: 0.0012), CGPoint(x: 0.4826, y: 0.0003),
    ]
    static let morphStar: [CGPoint] = [
        CGPoint(x: 0.5000, y: 0.0052), CGPoint(x: 0.5177, y: 0.0062), CGPoint(x: 0.5351, y: 0.0092), CGPoint(x: 0.5521, y: 0.0141),
        CGPoint(x: 0.5684, y: 0.0209), CGPoint(x: 0.5839, y: 0.0295), CGPoint(x: 0.5983, y: 0.0397), CGPoint(x: 0.6118, y: 0.0512),
        CGPoint(x: 0.6260, y: 0.0616), CGPoint(x: 0.6414, y: 0.0704), CGPoint(x: 0.6576, y: 0.0774), CGPoint(x: 0.6746, y: 0.0824),
        CGPoint(x: 0.6920, y: 0.0856), CGPoint(x: 0.7096, y: 0.0868), CGPoint(x: 0.7273, y: 0.0867), CGPoint(x: 0.7449, y: 0.0881),
        CGPoint(x: 0.7623, y: 0.0915), CGPoint(x: 0.7792, y: 0.0968), CGPoint(x: 0.7953, y: 0.1039), CGPoint(x: 0.8106, y: 0.1129),
        CGPoint(x: 0.8248, y: 0.1234), CGPoint(x: 0.8377, y: 0.1356), CGPoint(x: 0.8491, y: 0.1490), CGPoint(x: 0.8589, y: 0.1637),
        CGPoint(x: 0.8671, y: 0.1794), CGPoint(x: 0.8734, y: 0.1959), CGPoint(x: 0.8779, y: 0.2130), CGPoint(x: 0.8808, y: 0.2305),
        CGPoint(x: 0.8851, y: 0.2476), CGPoint(x: 0.8912, y: 0.2642), CGPoint(x: 0.8992, y: 0.2800), CGPoint(x: 0.9089, y: 0.2948),
        CGPoint(x: 0.9202, y: 0.3084), CGPoint(x: 0.9329, y: 0.3207), CGPoint(x: 0.9466, y: 0.3319), CGPoint(x: 0.9591, y: 0.3444),
        CGPoint(x: 0.9703, y: 0.3581), CGPoint(x: 0.9798, y: 0.3730), CGPoint(x: 0.9876, y: 0.3889), CGPoint(x: 0.9935, y: 0.4055),
        CGPoint(x: 0.9976, y: 0.4227), CGPoint(x: 0.9997, y: 0.4403), CGPoint(x: 0.9998, y: 0.4580), CGPoint(x: 0.9979, y: 0.4756),
        CGPoint(x: 0.9940, y: 0.4928), CGPoint(x: 0.9883, y: 0.5096), CGPoint(x: 0.9807, y: 0.5255), CGPoint(x: 0.9717, y: 0.5408),
        CGPoint(x: 0.9639, y: 0.5567), CGPoint(x: 0.9580, y: 0.5733), CGPoint(x: 0.9539, y: 0.5905), CGPoint(x: 0.9519, y: 0.6081),
        CGPoint(x: 0.9517, y: 0.6258), CGPoint(x: 0.9536, y: 0.6434), CGPoint(x: 0.9569, y: 0.6608), CGPoint(x: 0.9585, y: 0.6784),
        CGPoint(x: 0.9582, y: 0.6960), CGPoint(x: 0.9559, y: 0.7136), CGPoint(x: 0.9517, y: 0.7307), CGPoint(x: 0.9455, y: 0.7473),
        CGPoint(x: 0.9376, y: 0.7631), CGPoint(x: 0.9279, y: 0.7779), CGPoint(x: 0.9166, y: 0.7915), CGPoint(x: 0.9038, y: 0.8038),
        CGPoint(x: 0.8898, y: 0.8145), CGPoint(x: 0.8746, y: 0.8236), CGPoint(x: 0.8586, y: 0.8310), CGPoint(x: 0.8419, y: 0.8369),
        CGPoint(x: 0.8257, y: 0.8441), CGPoint(x: 0.8105, y: 0.8530), CGPoint(x: 0.7963, y: 0.8636), CGPoint(x: 0.7834, y: 0.8757),
        CGPoint(x: 0.7719, y: 0.8892), CGPoint(x: 0.7621, y: 0.9039), CGPoint(x: 0.7534, y: 0.9193), CGPoint(x: 0.7433, y: 0.9338),
        CGPoint(x: 0.7317, y: 0.9471), CGPoint(x: 0.7187, y: 0.9591), CGPoint(x: 0.7044, y: 0.9695), CGPoint(x: 0.6891, y: 0.9783),
        CGPoint(x: 0.6728, y: 0.9853), CGPoint(x: 0.6559, y: 0.9904), CGPoint(x: 0.6385, y: 0.9935), CGPoint(x: 0.6208, y: 0.9947),
        CGPoint(x: 0.6032, y: 0.9939), CGPoint(x: 0.5857, y: 0.9912), CGPoint(x: 0.5687, y: 0.9865), CGPoint(x: 0.5521, y: 0.9803),
        CGPoint(x: 0.5351, y: 0.9754), CGPoint(x: 0.5177, y: 0.9724), CGPoint(x: 0.5000, y: 0.9714), CGPoint(x: 0.4823, y: 0.9724),
        CGPoint(x: 0.4649, y: 0.9754), CGPoint(x: 0.4479, y: 0.9803), CGPoint(x: 0.4313, y: 0.9865), CGPoint(x: 0.4143, y: 0.9912),
        CGPoint(x: 0.3968, y: 0.9939), CGPoint(x: 0.3792, y: 0.9947), CGPoint(x: 0.3615, y: 0.9935), CGPoint(x: 0.3441, y: 0.9904),
        CGPoint(x: 0.3272, y: 0.9853), CGPoint(x: 0.3109, y: 0.9783), CGPoint(x: 0.2956, y: 0.9695), CGPoint(x: 0.2813, y: 0.9591),
        CGPoint(x: 0.2683, y: 0.9471), CGPoint(x: 0.2567, y: 0.9338), CGPoint(x: 0.2466, y: 0.9193), CGPoint(x: 0.2379, y: 0.9039),
        CGPoint(x: 0.2281, y: 0.8892), CGPoint(x: 0.2166, y: 0.8757), CGPoint(x: 0.2037, y: 0.8636), CGPoint(x: 0.1895, y: 0.8530),
        CGPoint(x: 0.1743, y: 0.8441), CGPoint(x: 0.1581, y: 0.8369), CGPoint(x: 0.1414, y: 0.8310), CGPoint(x: 0.1254, y: 0.8236),
        CGPoint(x: 0.1102, y: 0.8145), CGPoint(x: 0.0962, y: 0.8038), CGPoint(x: 0.0834, y: 0.7915), CGPoint(x: 0.0721, y: 0.7779),
        CGPoint(x: 0.0624, y: 0.7631), CGPoint(x: 0.0545, y: 0.7473), CGPoint(x: 0.0483, y: 0.7307), CGPoint(x: 0.0441, y: 0.7136),
        CGPoint(x: 0.0418, y: 0.6960), CGPoint(x: 0.0415, y: 0.6784), CGPoint(x: 0.0431, y: 0.6608), CGPoint(x: 0.0464, y: 0.6434),
        CGPoint(x: 0.0483, y: 0.6258), CGPoint(x: 0.0481, y: 0.6081), CGPoint(x: 0.0461, y: 0.5905), CGPoint(x: 0.0420, y: 0.5733),
        CGPoint(x: 0.0361, y: 0.5567), CGPoint(x: 0.0283, y: 0.5408), CGPoint(x: 0.0193, y: 0.5255), CGPoint(x: 0.0117, y: 0.5096),
        CGPoint(x: 0.0060, y: 0.4928), CGPoint(x: 0.0021, y: 0.4756), CGPoint(x: 0.0002, y: 0.4580), CGPoint(x: 0.0003, y: 0.4403),
        CGPoint(x: 0.0024, y: 0.4227), CGPoint(x: 0.0065, y: 0.4055), CGPoint(x: 0.0124, y: 0.3889), CGPoint(x: 0.0202, y: 0.3730),
        CGPoint(x: 0.0297, y: 0.3581), CGPoint(x: 0.0409, y: 0.3444), CGPoint(x: 0.0534, y: 0.3319), CGPoint(x: 0.0671, y: 0.3207),
        CGPoint(x: 0.0798, y: 0.3084), CGPoint(x: 0.0911, y: 0.2948), CGPoint(x: 0.1008, y: 0.2800), CGPoint(x: 0.1088, y: 0.2642),
        CGPoint(x: 0.1149, y: 0.2476), CGPoint(x: 0.1192, y: 0.2305), CGPoint(x: 0.1221, y: 0.2130), CGPoint(x: 0.1266, y: 0.1959),
        CGPoint(x: 0.1329, y: 0.1794), CGPoint(x: 0.1411, y: 0.1637), CGPoint(x: 0.1509, y: 0.1490), CGPoint(x: 0.1623, y: 0.1356),
        CGPoint(x: 0.1752, y: 0.1234), CGPoint(x: 0.1894, y: 0.1129), CGPoint(x: 0.2047, y: 0.1039), CGPoint(x: 0.2208, y: 0.0968),
        CGPoint(x: 0.2377, y: 0.0915), CGPoint(x: 0.2551, y: 0.0881), CGPoint(x: 0.2727, y: 0.0867), CGPoint(x: 0.2904, y: 0.0868),
        CGPoint(x: 0.3080, y: 0.0856), CGPoint(x: 0.3254, y: 0.0824), CGPoint(x: 0.3424, y: 0.0774), CGPoint(x: 0.3586, y: 0.0704),
        CGPoint(x: 0.3740, y: 0.0616), CGPoint(x: 0.3882, y: 0.0512), CGPoint(x: 0.4017, y: 0.0397), CGPoint(x: 0.4161, y: 0.0295),
        CGPoint(x: 0.4316, y: 0.0209), CGPoint(x: 0.4479, y: 0.0141), CGPoint(x: 0.4649, y: 0.0092), CGPoint(x: 0.4823, y: 0.0062),
    ]
    static let cookie12: [CGPoint] = [
        CGPoint(x: 0.5000, y: 0.0000), CGPoint(x: 0.5180, y: 0.0017), CGPoint(x: 0.5353, y: 0.0067), CGPoint(x: 0.5514, y: 0.0148),
        CGPoint(x: 0.5658, y: 0.0258), CGPoint(x: 0.5785, y: 0.0386), CGPoint(x: 0.5931, y: 0.0493), CGPoint(x: 0.6093, y: 0.0571),
        CGPoint(x: 0.6268, y: 0.0618), CGPoint(x: 0.6448, y: 0.0631), CGPoint(x: 0.6627, y: 0.0611), CGPoint(x: 0.6802, y: 0.0565),
        CGPoint(x: 0.6981, y: 0.0541), CGPoint(x: 0.7161, y: 0.0551), CGPoint(x: 0.7336, y: 0.0595), CGPoint(x: 0.7500, y: 0.0670),
        CGPoint(x: 0.7647, y: 0.0774), CGPoint(x: 0.7772, y: 0.0904), CGPoint(x: 0.7871, y: 0.1055), CGPoint(x: 0.7940, y: 0.1222),
        CGPoint(x: 0.7987, y: 0.1397), CGPoint(x: 0.8060, y: 0.1562), CGPoint(x: 0.8161, y: 0.1711), CGPoint(x: 0.8289, y: 0.1839),
        CGPoint(x: 0.8438, y: 0.1940), CGPoint(x: 0.8603, y: 0.2013), CGPoint(x: 0.8778, y: 0.2060), CGPoint(x: 0.8945, y: 0.2129),
        CGPoint(x: 0.9096, y: 0.2228), CGPoint(x: 0.9226, y: 0.2353), CGPoint(x: 0.9330, y: 0.2500), CGPoint(x: 0.9405, y: 0.2664),
        CGPoint(x: 0.9449, y: 0.2839), CGPoint(x: 0.9459, y: 0.3019), CGPoint(x: 0.9435, y: 0.3198), CGPoint(x: 0.9389, y: 0.3373),
        CGPoint(x: 0.9369, y: 0.3552), CGPoint(x: 0.9382, y: 0.3732), CGPoint(x: 0.9429, y: 0.3907), CGPoint(x: 0.9507, y: 0.4069),
        CGPoint(x: 0.9614, y: 0.4215), CGPoint(x: 0.9742, y: 0.4342), CGPoint(x: 0.9852, y: 0.4486), CGPoint(x: 0.9933, y: 0.4647),
        CGPoint(x: 0.9983, y: 0.4820), CGPoint(x: 1.0000, y: 0.5000), CGPoint(x: 0.9983, y: 0.5180), CGPoint(x: 0.9933, y: 0.5353),
        CGPoint(x: 0.9852, y: 0.5514), CGPoint(x: 0.9742, y: 0.5658), CGPoint(x: 0.9614, y: 0.5785), CGPoint(x: 0.9507, y: 0.5931),
        CGPoint(x: 0.9429, y: 0.6093), CGPoint(x: 0.9382, y: 0.6268), CGPoint(x: 0.9369, y: 0.6448), CGPoint(x: 0.9389, y: 0.6627),
        CGPoint(x: 0.9435, y: 0.6802), CGPoint(x: 0.9459, y: 0.6981), CGPoint(x: 0.9449, y: 0.7161), CGPoint(x: 0.9405, y: 0.7336),
        CGPoint(x: 0.9330, y: 0.7500), CGPoint(x: 0.9226, y: 0.7647), CGPoint(x: 0.9096, y: 0.7772), CGPoint(x: 0.8945, y: 0.7871),
        CGPoint(x: 0.8778, y: 0.7940), CGPoint(x: 0.8603, y: 0.7987), CGPoint(x: 0.8438, y: 0.8060), CGPoint(x: 0.8289, y: 0.8161),
        CGPoint(x: 0.8161, y: 0.8289), CGPoint(x: 0.8060, y: 0.8438), CGPoint(x: 0.7987, y: 0.8603), CGPoint(x: 0.7940, y: 0.8778),
        CGPoint(x: 0.7871, y: 0.8945), CGPoint(x: 0.7772, y: 0.9096), CGPoint(x: 0.7647, y: 0.9226), CGPoint(x: 0.7500, y: 0.9330),
        CGPoint(x: 0.7336, y: 0.9405), CGPoint(x: 0.7161, y: 0.9449), CGPoint(x: 0.6981, y: 0.9459), CGPoint(x: 0.6802, y: 0.9435),
        CGPoint(x: 0.6627, y: 0.9389), CGPoint(x: 0.6448, y: 0.9369), CGPoint(x: 0.6268, y: 0.9382), CGPoint(x: 0.6093, y: 0.9429),
        CGPoint(x: 0.5931, y: 0.9507), CGPoint(x: 0.5785, y: 0.9614), CGPoint(x: 0.5658, y: 0.9742), CGPoint(x: 0.5514, y: 0.9852),
        CGPoint(x: 0.5353, y: 0.9933), CGPoint(x: 0.5180, y: 0.9983), CGPoint(x: 0.5000, y: 1.0000), CGPoint(x: 0.4820, y: 0.9983),
        CGPoint(x: 0.4647, y: 0.9933), CGPoint(x: 0.4486, y: 0.9852), CGPoint(x: 0.4342, y: 0.9742), CGPoint(x: 0.4215, y: 0.9614),
        CGPoint(x: 0.4069, y: 0.9507), CGPoint(x: 0.3907, y: 0.9429), CGPoint(x: 0.3732, y: 0.9382), CGPoint(x: 0.3552, y: 0.9369),
        CGPoint(x: 0.3373, y: 0.9389), CGPoint(x: 0.3198, y: 0.9435), CGPoint(x: 0.3019, y: 0.9459), CGPoint(x: 0.2839, y: 0.9449),
        CGPoint(x: 0.2664, y: 0.9405), CGPoint(x: 0.2500, y: 0.9330), CGPoint(x: 0.2353, y: 0.9226), CGPoint(x: 0.2228, y: 0.9096),
        CGPoint(x: 0.2129, y: 0.8945), CGPoint(x: 0.2060, y: 0.8778), CGPoint(x: 0.2013, y: 0.8603), CGPoint(x: 0.1940, y: 0.8438),
        CGPoint(x: 0.1839, y: 0.8289), CGPoint(x: 0.1711, y: 0.8161), CGPoint(x: 0.1562, y: 0.8060), CGPoint(x: 0.1397, y: 0.7987),
        CGPoint(x: 0.1222, y: 0.7940), CGPoint(x: 0.1055, y: 0.7871), CGPoint(x: 0.0904, y: 0.7772), CGPoint(x: 0.0774, y: 0.7647),
        CGPoint(x: 0.0670, y: 0.7500), CGPoint(x: 0.0595, y: 0.7336), CGPoint(x: 0.0551, y: 0.7161), CGPoint(x: 0.0541, y: 0.6981),
        CGPoint(x: 0.0565, y: 0.6802), CGPoint(x: 0.0611, y: 0.6627), CGPoint(x: 0.0631, y: 0.6448), CGPoint(x: 0.0618, y: 0.6268),
        CGPoint(x: 0.0571, y: 0.6093), CGPoint(x: 0.0493, y: 0.5931), CGPoint(x: 0.0386, y: 0.5785), CGPoint(x: 0.0258, y: 0.5658),
        CGPoint(x: 0.0148, y: 0.5514), CGPoint(x: 0.0067, y: 0.5353), CGPoint(x: 0.0017, y: 0.5180), CGPoint(x: 0.0000, y: 0.5000),
        CGPoint(x: 0.0017, y: 0.4820), CGPoint(x: 0.0067, y: 0.4647), CGPoint(x: 0.0148, y: 0.4486), CGPoint(x: 0.0258, y: 0.4342),
        CGPoint(x: 0.0386, y: 0.4215), CGPoint(x: 0.0493, y: 0.4069), CGPoint(x: 0.0571, y: 0.3907), CGPoint(x: 0.0618, y: 0.3732),
        CGPoint(x: 0.0631, y: 0.3552), CGPoint(x: 0.0611, y: 0.3373), CGPoint(x: 0.0565, y: 0.3198), CGPoint(x: 0.0541, y: 0.3019),
        CGPoint(x: 0.0551, y: 0.2839), CGPoint(x: 0.0595, y: 0.2664), CGPoint(x: 0.0670, y: 0.2500), CGPoint(x: 0.0774, y: 0.2353),
        CGPoint(x: 0.0904, y: 0.2228), CGPoint(x: 0.1055, y: 0.2129), CGPoint(x: 0.1222, y: 0.2060), CGPoint(x: 0.1397, y: 0.2013),
        CGPoint(x: 0.1562, y: 0.1940), CGPoint(x: 0.1711, y: 0.1839), CGPoint(x: 0.1839, y: 0.1711), CGPoint(x: 0.1940, y: 0.1562),
        CGPoint(x: 0.2013, y: 0.1397), CGPoint(x: 0.2060, y: 0.1222), CGPoint(x: 0.2129, y: 0.1055), CGPoint(x: 0.2228, y: 0.0904),
        CGPoint(x: 0.2353, y: 0.0774), CGPoint(x: 0.2500, y: 0.0670), CGPoint(x: 0.2664, y: 0.0595), CGPoint(x: 0.2839, y: 0.0551),
        CGPoint(x: 0.3019, y: 0.0541), CGPoint(x: 0.3198, y: 0.0565), CGPoint(x: 0.3373, y: 0.0611), CGPoint(x: 0.3552, y: 0.0631),
        CGPoint(x: 0.3732, y: 0.0618), CGPoint(x: 0.3907, y: 0.0571), CGPoint(x: 0.4069, y: 0.0493), CGPoint(x: 0.4215, y: 0.0386),
        CGPoint(x: 0.4342, y: 0.0258), CGPoint(x: 0.4486, y: 0.0148), CGPoint(x: 0.4647, y: 0.0067), CGPoint(x: 0.4820, y: 0.0017)
    ]
    static let clover: [CGPoint] = [
        CGPoint(x: 0.7007, y: 0.0000), CGPoint(x: 0.7384, y: 0.0027), CGPoint(x: 0.7754, y: 0.0100), CGPoint(x: 0.8112, y: 0.0218),
        CGPoint(x: 0.8453, y: 0.0381), CGPoint(x: 0.8770, y: 0.0585), CGPoint(x: 0.9059, y: 0.0827), CGPoint(x: 0.9317, y: 0.1103),
        CGPoint(x: 0.9537, y: 0.1409), CGPoint(x: 0.9718, y: 0.1740), CGPoint(x: 0.9856, y: 0.2091), CGPoint(x: 0.9949, y: 0.2457),
        CGPoint(x: 0.9994, y: 0.2832), CGPoint(x: 0.9993, y: 0.3209), CGPoint(x: 0.9944, y: 0.3584), CGPoint(x: 0.9849, y: 0.3949),
        CGPoint(x: 0.9710, y: 0.4299), CGPoint(x: 0.9527, y: 0.4629), CGPoint(x: 0.9307, y: 0.4936), CGPoint(x: 0.9437, y: 0.5237),
        CGPoint(x: 0.9637, y: 0.5557), CGPoint(x: 0.9795, y: 0.5900), CGPoint(x: 0.9910, y: 0.6259), CGPoint(x: 0.9978, y: 0.6630),
        CGPoint(x: 1.0000, y: 0.7007), CGPoint(x: 0.9973, y: 0.7384), CGPoint(x: 0.9900, y: 0.7754), CGPoint(x: 0.9782, y: 0.8112),
        CGPoint(x: 0.9619, y: 0.8453), CGPoint(x: 0.9415, y: 0.8770), CGPoint(x: 0.9173, y: 0.9059), CGPoint(x: 0.8897, y: 0.9317),
        CGPoint(x: 0.8591, y: 0.9537), CGPoint(x: 0.8260, y: 0.9718), CGPoint(x: 0.7909, y: 0.9856), CGPoint(x: 0.7543, y: 0.9949),
        CGPoint(x: 0.7168, y: 0.9994), CGPoint(x: 0.6791, y: 0.9993), CGPoint(x: 0.6416, y: 0.9944), CGPoint(x: 0.6051, y: 0.9849),
        CGPoint(x: 0.5701, y: 0.9710), CGPoint(x: 0.5371, y: 0.9527), CGPoint(x: 0.5064, y: 0.9307), CGPoint(x: 0.4763, y: 0.9437),
        CGPoint(x: 0.4443, y: 0.9637), CGPoint(x: 0.4100, y: 0.9795), CGPoint(x: 0.3741, y: 0.9910), CGPoint(x: 0.3370, y: 0.9978),
        CGPoint(x: 0.2993, y: 1.0000), CGPoint(x: 0.2616, y: 0.9973), CGPoint(x: 0.2246, y: 0.9900), CGPoint(x: 0.1888, y: 0.9782),
        CGPoint(x: 0.1547, y: 0.9619), CGPoint(x: 0.1230, y: 0.9415), CGPoint(x: 0.0941, y: 0.9173), CGPoint(x: 0.0683, y: 0.8897),
        CGPoint(x: 0.0463, y: 0.8591), CGPoint(x: 0.0282, y: 0.8260), CGPoint(x: 0.0144, y: 0.7909), CGPoint(x: 0.0051, y: 0.7543),
        CGPoint(x: 0.0006, y: 0.7168), CGPoint(x: 0.0007, y: 0.6791), CGPoint(x: 0.0056, y: 0.6416), CGPoint(x: 0.0151, y: 0.6051),
        CGPoint(x: 0.0290, y: 0.5701), CGPoint(x: 0.0473, y: 0.5371), CGPoint(x: 0.0693, y: 0.5064), CGPoint(x: 0.0563, y: 0.4763),
        CGPoint(x: 0.0363, y: 0.4443), CGPoint(x: 0.0205, y: 0.4100), CGPoint(x: 0.0090, y: 0.3741), CGPoint(x: 0.0022, y: 0.3370),
        CGPoint(x: 0.0000, y: 0.2993), CGPoint(x: 0.0027, y: 0.2616), CGPoint(x: 0.0100, y: 0.2246), CGPoint(x: 0.0218, y: 0.1888),
        CGPoint(x: 0.0381, y: 0.1547), CGPoint(x: 0.0585, y: 0.1230), CGPoint(x: 0.0827, y: 0.0941), CGPoint(x: 0.1103, y: 0.0683),
        CGPoint(x: 0.1409, y: 0.0463), CGPoint(x: 0.1740, y: 0.0282), CGPoint(x: 0.2091, y: 0.0144), CGPoint(x: 0.2457, y: 0.0051),
        CGPoint(x: 0.2832, y: 0.0006), CGPoint(x: 0.3209, y: 0.0007), CGPoint(x: 0.3584, y: 0.0056), CGPoint(x: 0.3949, y: 0.0151),
        CGPoint(x: 0.4299, y: 0.0290), CGPoint(x: 0.4629, y: 0.0473), CGPoint(x: 0.4936, y: 0.0693), CGPoint(x: 0.5237, y: 0.0563),
        CGPoint(x: 0.5557, y: 0.0363), CGPoint(x: 0.5900, y: 0.0205), CGPoint(x: 0.6259, y: 0.0090), CGPoint(x: 0.6630, y: 0.0022),
    ]
}

/// The status-card wave (_StatusWavePainter): exact cubic path across
/// the right ~46% of the card, in fractions of the card size.
struct StatusWaveShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: 0.540 * w, y: 0))
        path.addCurve(to: CGPoint(x: 0.521 * w, y: 0.200 * h),
                      control1: CGPoint(x: 0.532 * w, y: 0.056 * h),
                      control2: CGPoint(x: 0.565 * w, y: 0.103 * h))
        path.addCurve(to: CGPoint(x: 0.541 * w, y: 0.445 * h),
                      control1: CGPoint(x: 0.478 * w, y: 0.295 * h),
                      control2: CGPoint(x: 0.525 * w, y: 0.365 * h))
        path.addCurve(to: CGPoint(x: 0.555 * w, y: 0.660 * h),
                      control1: CGPoint(x: 0.562 * w, y: 0.540 * h),
                      control2: CGPoint(x: 0.502 * w, y: 0.608 * h))
        path.addCurve(to: CGPoint(x: 0.638 * w, y: 0.771 * h),
                      control1: CGPoint(x: 0.586 * w, y: 0.693 * h),
                      control2: CGPoint(x: 0.629 * w, y: 0.683 * h))
        path.addCurve(to: CGPoint(x: 0.727 * w, y: 0.848 * h),
                      control1: CGPoint(x: 0.648 * w, y: 0.868 * h),
                      control2: CGPoint(x: 0.686 * w, y: 0.867 * h))
        path.addCurve(to: CGPoint(x: 0.833 * w, y: 0.927 * h),
                      control1: CGPoint(x: 0.776 * w, y: 0.825 * h),
                      control2: CGPoint(x: 0.774 * w, y: 0.929 * h))
        path.addCurve(to: CGPoint(x: 0.946 * w, y: 0.850 * h),
                      control1: CGPoint(x: 0.887 * w, y: 0.925 * h),
                      control2: CGPoint(x: 0.879 * w, y: 0.831 * h))
        path.addCurve(to: CGPoint(x: w, y: 0.842 * h),
                      control1: CGPoint(x: 0.974 * w, y: 0.862 * h),
                      control2: CGPoint(x: 0.988 * w, y: 0.858 * h))
        path.addLine(to: CGPoint(x: w, y: 0))
        path.closeSubpath()
        return path
    }
}

/// The start toggle morph (_StartToggle): interpolates circle (stopped)
/// to cookie9Sided (running) by lerping matching arc-length samples.
/// Rotation (progress x 40 degrees) is applied by the caller, as in
/// _MorphPainter; the glyph is a separate view on top and does not rotate.
struct StartToggleMorphShape: Shape {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let count = FlClashShapes.morphCircle.count
        var path = Path()
        for i in 0..<count {
            let c = FlClashShapes.morphCircle[i]
            let s = FlClashShapes.morphStar[i]
            let x = (c.x + (s.x - c.x) * progress) * rect.width
            let y = (c.y + (s.y - c.y) * progress) * rect.height
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        path.closeSubpath()
        return path
    }
}

/// The _StartToggle glyph (AppGlyphs.playPause): the play triangle at
/// progress 0, the pause bars at 1. The two halves of the triangle lerp
/// into the two bars (fold = progress clamped 0...1) while the whole
/// glyph rotates pi/2 * progress about its centre (12, 12) — the turn
/// uses the UNclamped progress, so the easeOutBack overshoot keeps
/// turning past 90deg and bounces back, as upstream notes ("past either
/// end it keeps turning, so it bounces"). Corner radius 1.2
/// (GlyphVertex). Drawn in the 24x24 glyph space and scaled to the
/// frame; upstream renders it at 34% of the button size.
struct PlayPauseMorphShape: Shape {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        let ox = rect.minX + (rect.width - 24 * scale) / 2
        let oy = rect.minY + (rect.height - 24 * scale) / 2
        func map(_ p: CGPoint) -> CGPoint {
            CGPoint(x: ox + p.x * scale, y: oy + p.y * scale)
        }
        let fold = min(max(progress, 0), 1)
        let turn = CGFloat.pi / 2 * progress
        func turned(_ p: CGPoint) -> CGPoint {
            let dx = p.x - 12, dy = p.y - 12
            let c = cos(turn), s = sin(turn)
            return map(CGPoint(x: 12 + dx * c - dy * s, y: 12 + dx * s + dy * c))
        }
        let radius = 1.2 * scale
        var path = Path()
        if fold <= 0 {
            let tri = [
                CGPoint(x: 8.3, y: 5.6),
                CGPoint(x: 18.8, y: 12),
                CGPoint(x: 8.3, y: 18.4),
            ]
            path.addPath(roundedPolygonPath(points: tri.map(turned), radius: radius))
        } else {
            let halves: [([CGPoint], [CGPoint])] = [
                (
                    [CGPoint(x: 8.3, y: 5.6), CGPoint(x: 18.8, y: 12), CGPoint(x: 18.8, y: 12), CGPoint(x: 8.3, y: 12)],
                    [CGPoint(x: 5.9, y: 6.9), CGPoint(x: 18.1, y: 6.9), CGPoint(x: 18.1, y: 9.1), CGPoint(x: 5.9, y: 9.1)]
                ),
                (
                    [CGPoint(x: 8.3, y: 12), CGPoint(x: 18.8, y: 12), CGPoint(x: 18.8, y: 12), CGPoint(x: 8.3, y: 18.4)],
                    [CGPoint(x: 5.9, y: 14.9), CGPoint(x: 18.1, y: 14.9), CGPoint(x: 18.1, y: 17.1), CGPoint(x: 5.9, y: 17.1)]
                ),
            ]
            for (half, bar) in halves {
                var poly: [CGPoint] = []
                for i in 0..<bar.count {
                    let x = half[i].x + (bar[i].x - half[i].x) * fold
                    let y = half[i].y + (bar[i].y - half[i].y) * fold
                    poly.append(turned(CGPoint(x: x, y: y)))
                }
                path.addPath(roundedPolygonPath(points: poly, radius: radius))
            }
        }
        return path
    }

    /// A closed polygon with each corner replaced by a quadratic bezier
    /// from the tangent point on the incoming edge to the tangent point
    /// on the outgoing edge (control = the vertex), radius clamped to
    /// half the shortest adjacent edge so a degenerate edge (the two
    /// middle vertices of a half at fold ~0) can never divide by zero.
    private func roundedPolygonPath(points: [CGPoint], radius: CGFloat) -> Path {
        var path = Path()
        let n = points.count
        guard n >= 3 else { return path }
        var t1 = [CGPoint](repeating: .zero, count: n)
        var t2 = [CGPoint](repeating: .zero, count: n)
        for i in 0..<n {
            let prev = points[(i + n - 1) % n]
            let cur = points[i]
            let next = points[(i + 1) % n]
            let e1 = CGPoint(x: cur.x - prev.x, y: cur.y - prev.y)
            let e2 = CGPoint(x: next.x - cur.x, y: next.y - cur.y)
            let l1 = max(hypot(e1.x, e1.y), 1e-6)
            let l2 = max(hypot(e2.x, e2.y), 1e-6)
            let d = min(min(radius, l1 / 2), l2 / 2)
            t1[i] = CGPoint(x: cur.x - e1.x / l1 * d, y: cur.y - e1.y / l1 * d)
            t2[i] = CGPoint(x: cur.x + e2.x / l2 * d, y: cur.y + e2.y / l2 * d)
        }
        path.move(to: t1[0])
        for i in 0..<n {
            if i > 0 { path.addLine(to: t1[i]) }
            path.addQuadCurve(to: t2[i], control: points[i])
        }
        path.closeSubpath()
        return path
    }
}

/// The country badge shape (MaterialShapes.clover4Leaf), drawn in the
/// unit square; the caller rotates it 45 degrees and centres the glyph
/// or country code on top, upright.
struct CloverShape: Shape {
    func path(in rect: CGRect) -> Path {
        let pts = FlClashShapes.clover
        var path = Path()
        for (i, p) in pts.enumerated() {
            let point = CGPoint(x: p.x * rect.width, y: p.y * rect.height)
            if i == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }
}

/// The card's top-right decoration (MaterialShapes.cookie12Sided),
/// drawn in the unit square like CloverShape. The caller sizes it to
/// 240pt, offsets it past the card's top-right corner, and drives its
/// rotation / scale / colour from morphProgress (upstream
/// current_outbound.dart _decorationTurn / _decorationGrowth).
struct Cookie12Shape: Shape {
    func path(in rect: CGRect) -> Path {
        let pts = FlClashShapes.cookie12
        var path = Path()
        for (i, p) in pts.enumerated() {
            let point = CGPoint(x: p.x * rect.width, y: p.y * rect.height)
            if i == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - Cached remote icon image (v0.2.68 perf fix)
//
// Why this exists: every proxy icon was loaded with bare
// AsyncImage, which has NO decoded-image cache of its own — it
// leans on URLSession's shared URLCache (512 KB memory on iOS).
// A page with 40+ remote icons therefore re-reads from disk and
// re-decodes its PNGs every time a row is recreated (scroll,
// page rebuild, delay-test result landing), so icons pop in late
// and stutter, and each pop triggers another body/layout pass
// while the user is trying to tap. This cache downloads and
// decodes each URL exactly once (decode off the main thread) and
// serves the UIImage from memory thereafter. A cold icon still
// waits on the network the first time — but only once, never
// again on scroll or rebuild.

/// In-memory decoded-image cache for remote icons. An actor so
/// concurrent loads of the same URL coalesce into one download.
actor IconImageCache {
    static let shared = IconImageCache()

    private let memory = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]

    private init() {
        memory.countLimit = 300
        // v0.2.194: ~32 MB total. Entries are downscaled at decode
        // (see image(for:)), so the worst case is ~0.7 MB each and
        // this still holds ~45 icons; countLimit stays as the
        // entry-count backstop. Before this there was no
        // totalCostLimit, so 512–1024 px pack icons cached at
        // 1–4 MB each and the app RSS reached ~300 MB.
        memory.totalCostLimit = 32 * 1024 * 1024
    }

    /// Returns the decoded image for `url`, downloading and
    /// decoding it once on a background thread when it is not
    /// cached yet. Concurrent callers for the same URL share one
    /// download; a failed load returns nil and is not cached, so
    /// a later retry can succeed.
    func image(for url: URL) async -> UIImage? {
        if let hit = memory.object(forKey: url as NSURL) { return hit }
        if let existing = inFlight[url] { return await existing.value }
        let task = Task<UIImage?, Never> {
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty else { return nil }
            // Decode off the main thread: UIImage(data:) alone
            // defers the bitmap decode to first draw, so force it
            // through a renderer here.
            return await Task.detached(priority: .userInitiated) {
                guard let image = UIImage(data: data) else { return nil }
                let size = image.size
                guard size.width > 0, size.height > 0 else { return image }
                // v0.2.194: downscale at DECODE time, not draw time.
                // Pack icons arrive at 512–1024 px but display at
                // ~32 pt; decoding at native size cached 1–4 MB per
                // icon. Cap the longest edge at 432 px (144 pt @3x),
                // preserving aspect ratio, so the cached bitmap is
                // at most ~0.7 MB (432×432×4). draw(in:) scales the
                // source into the smaller rect during the render.
                let pixelSize = CGSize(width: size.width * image.scale,
                                       height: size.height * image.scale)
                let downscale = min(1, 432 / max(pixelSize.width, pixelSize.height))
                let targetSize = CGSize(width: pixelSize.width * downscale / image.scale,
                                        height: pixelSize.height * downscale / image.scale)
                let format = UIGraphicsImageRendererFormat()
                format.scale = image.scale
                format.opaque = false
                let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
                return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: targetSize)) }
            }.value
        }
        inFlight[url] = task
        let result = await task.value
        inFlight[url] = nil
        if let result {
            // v0.2.194: charge the real bitmap cost (width×height×4)
            // so totalCostLimit above actually bounds memory.
            let cost = Int(result.size.width * result.scale)
                * Int(result.size.height * result.scale) * 4
            memory.setObject(result, forKey: url as NSURL, cost: cost)
        }
        return result
    }
}

/// A remote icon that is downloaded and decoded exactly once per
/// URL (see IconImageCache). Drop-in replacement for the AsyncImage
/// call sites in GroupIconImageView / PackTileImage: the same
/// placeholder while loading or on failure, the same resizable
/// fill once loaded.
struct CachedIconImage<Placeholder: View>: View {
    let url: URL
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                // v0.2.81: scaledToFit, not scaledToFill — MuYu
                // uses BoxFit.scaleDown (fit inside, never crop).
                // scaledToFill cropped non-square pack images
                // (region flags) into sharp squares, so a flag
                // showed only its middle slice. Square brand
                // logos are unaffected.
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            // No `image == nil` guard: .task(id:) re-runs when the
            // URL changes (profile switch, icon-pack re-import),
            // and a guard would keep showing the OLD image forever
            // for the new URL. The cache makes a repeat load cheap,
            // and the old image stays visible until the new one
            // lands (no placeholder flash).
            image = await IconImageCache.shared.image(for: url)
        }
    }
}

// MARK: - Docked search bar (v0.2.165, B)
//
// Bottom floating search pill (MuYu): a 48pt capsule with a
// magnifier, a text field and a cancel button, docked above the
// floating tab bar instead of a top .searchable field. Modelled on
// MitmCertificateView's bottomSearchPill, corrected to the
// verified spec: 48pt high (the template was ~41-44pt), 20pt
// magnifier, "搜索" placeholder, 14pt horizontal padding, radius-8
// shadow. The pill itself owns only its look + behaviour;
// placement (16pt sides, dockedSearchBottomMargin bottom —
// 16 above the safe-area boundary, upstream FloatingFootBar:
// margin 16 + bottomInset) and the content's
// dockedSearchContentInset (64) bottom inset live at each call
// site, following the hostname page's verified pattern.
// The cancel button appears while focused or while there is text:
// it clears the text and dismisses the keyboard.

struct DockedSearchBar: View {
    @Binding var text: String
    var prompt: String = "搜索"
    /// Runs on submit (return key): e.g. the Connections page
    /// re-queries its HTTP segment instead of waiting for the
    /// next poll tick.
    var onSubmit: (() -> Void)? = nil
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20))
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
            TextField(prompt, text: $text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($isFocused)
                .onSubmit { onSubmit?() }
            if isFocused || !text.isEmpty {
                Button("取消") {
                    text = ""
                    isFocused = false
                }
                .buttonStyle(UpstreamTintButtonStyle())
                .foregroundStyle(ConcordTheme.accent)
                .accessibilityLabel("取消搜索")
            }
        }
        .font(.body)
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(ConcordTheme.cardBackground, in: Capsule())
        .shadow(color: ConcordTheme.cardShadow, radius: 8, x: 0, y: 2)
    }
}
