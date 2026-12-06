import SwiftUI
import UIKit
import Combine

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

enum NavBarAppearance {
    static func pageAppearance() -> UINavigationBarAppearance {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(ConcordTheme.pageBackground)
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

private struct NavigationChromeModifier: ViewModifier {
    @ObservedObject private var themeStore = ThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .toolbarBackground(ConcordTheme.pageBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .background {
                NavigationChromeResolver(pageColor: UIColor(ConcordTheme.pageBackground),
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
        // Parent attachment and SwiftUI's toolbar preferences finish
        // after this update; keep the application on the main queue.
        DispatchQueue.main.async { [weak controller] in controller?.applyAppearance() }
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        // A queued update must not style a replacement destination.
        // Do not restore a saved whole-item snapshot: another resolver
        // or SwiftUI may have installed a newer appearance meanwhile.
        controller.isActive = false
    }

    final class Controller: UIViewController {
        var pageColor: UIColor = .clear
        var isActive = true

        override func loadView() {
            view = UIView(frame: .zero)
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            applyAppearance()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            applyAppearance()
        }

        func applyAppearance() {
            guard isActive else { return }
            var owner: UIViewController = self
            while let parent = owner.parent, !(parent is UINavigationController) {
                owner = parent
            }
            guard let nav = owner.navigationController,
                  nav.topViewController === owner else { return }
            let item = owner.navigationItem
            if let appearance = pageAppearance(from: item.standardAppearance) {
                item.standardAppearance = appearance
            }
            if let appearance = pageAppearance(from: item.scrollEdgeAppearance) {
                item.scrollEdgeAppearance = appearance
            }
            if let appearance = pageAppearance(from: item.compactAppearance) {
                item.compactAppearance = appearance
            }
            if let appearance = pageAppearance(from: item.compactScrollEdgeAppearance) {
                item.compactScrollEdgeAppearance = appearance
            }
        }

        /// Repeated SwiftUI updates / duplicate callsites are no-ops
        /// after sanitising. Copy existing title/button attributes; do
        /// not repeatedly replace the whole appearance during layout.
        private func pageAppearance(from existing: UINavigationBarAppearance?) -> UINavigationBarAppearance? {
            let traits = traitCollection
            if let existing,
               existing.backgroundColor?.resolvedColor(with: traits)
                .isEqual(pageColor.resolvedColor(with: traits)) == true,
               existing.backgroundEffect == nil,
               existing.shadowColor?.isEqual(UIColor.clear) == true,
               existing.shadowImage?.size == CGSize.zero {
                return nil
            }
            let appearance = (existing?.copy() as? UINavigationBarAppearance)
                ?? NavBarAppearance.pageAppearance()
            appearance.backgroundColor = pageColor
            appearance.backgroundEffect = nil
            appearance.shadowColor = .clear
            appearance.shadowImage = UIImage()
            return appearance
        }
    }
}

struct OpaqueNavBarBackgroundModifier: ViewModifier {
    @ObservedObject private var themeStore = ThemeStore.shared
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .onAppear { NavBarAppearance.applyOpaquePageBackground() }
            .onChange(of: themeStore.accent) { _, _ in NavBarAppearance.applyOpaquePageBackground() }
            .onChange(of: themeStore.appearance) { _, _ in NavBarAppearance.applyOpaquePageBackground() }
            .onChange(of: themeStore.pureBlack) { _, _ in NavBarAppearance.applyOpaquePageBackground() }
            .onChange(of: colorScheme) { _, _ in NavBarAppearance.applyOpaquePageBackground() }
    }
}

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
    }

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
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

struct FullScreenDragBack: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @State private var dragOffset: CGFloat = 0
    @State private var isDragging = false

    func body(content: Content) -> some View {
        GeometryReader { geo in
            content
                .offset(x: dragOffset)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 10)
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
                .onDisappear { dragOffset = 0; isDragging = false }
        }
    }
}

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

struct UpstreamSwellTintButtonStyle: ButtonStyle {
    /// Longest side of the pressed item; same size formula as Swell.
    var longestSide: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        MergedPressEffect(isPressed: configuration.isPressed, longestSide: longestSide) {
            configuration.label
        }
    }
}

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

extension View {
func concordNavBarBackground() -> some View {
        modifier(NavigationChromeModifier())
    }

func applyOpaqueNavBarBackground() -> some View {
        modifier(OpaqueNavBarBackgroundModifier())
    }

func upstreamNavBar(title: String) -> some View {
        modifier(UpstreamNavBarModifier(title: title))
    }
}

// COMPLETE production ThemeStore.swift, including persistence and Color helpers.
import Foundation
import SwiftUI
import Combine

// MARK: - Theme store (FlClash: theme / appearance settings)
// FlClash lets the user pick light / dark / follow-system plus an
// accent colour. There is no Concord API for this — it is pure client
// work: the choice is persisted in UserDefaults and applied at the
// app root (ConcordiOSApp / ContentView) via .preferredColorScheme
// and .tint. The card / page colours in DesignSystem are semantic
// system colours, so they follow the colour scheme automatically;
// the accent is read from here by ConcordTheme.accent.
//
// The store is a singleton (ThemeStore.shared) so DesignSystem can
// read the accent without an environment object; ConcordiOSApp owns
// the same instance as a @StateObject and injects it, so changing
// the theme re-renders the root and every page picks the new accent.

enum ThemeAppearance: String, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "theme.appearance.system".l10n
        case .light: return "theme.appearance.light".l10n
        case .dark: return "theme.appearance.dark".l10n
        }
    }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }
}

enum ThemeAccent: String, CaseIterable, Identifiable {
    case blue = "blue"
    case green = "green"
    case purple = "purple"
    case orange = "orange"
    case teal = "teal"
    case magenta = "magenta"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .blue: return "theme.accent.blue".l10n
        case .green: return "theme.accent.green".l10n
        case .purple: return "theme.accent.purple".l10n
        case .orange: return "theme.accent.orange".l10n
        case .teal: return "theme.accent.teal".l10n
        case .magenta: return "theme.accent.magenta".l10n
        }
    }

    var color: Color {
        switch self {
        case .blue: return Color(.sRGB, red: 0, green: 122.0 / 255, blue: 1, opacity: 1)
        case .green: return Color(red: 0.204, green: 0.780, blue: 0.349)
        case .purple: return Color(red: 0.686, green: 0.322, blue: 0.863)
        case .orange: return Color(red: 1.0, green: 0.584, blue: 0.0)
        case .teal: return Color(red: 0.0, green: 0.663, blue: 0.678)
        // v0.2.68: the MuYu video's theme — FlClash's magenta seed
        // 0xFFCB30E0 renders as muted mauve #B86CA2 (184,108,162)
        // in Material 3, so the stored colour is the RENDERED
        // primary, not the vivid seed.
        case .magenta: return Color(red: 184.0 / 255.0, green: 108.0 / 255.0, blue: 162.0 / 255.0)
        }
    }
}

/// FlClash's colour style: vivid (default), soft (desaturated) or
/// monochrome (greyscale accent).
enum ThemeColorStyle: String, CaseIterable, Identifiable {
    case vivid = "vivid"
    case soft = "soft"
    case monochrome = "monochrome"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vivid: return "theme.style.vivid".l10n
        case .soft: return "theme.style.soft".l10n
        case .monochrome: return "theme.style.monochrome".l10n
        }
    }
}

/// FlClash's navigation-bar style: the floating capsule (default)
/// or the system docked tab bar.
enum ThemeNavBarStyle: String, CaseIterable, Identifiable {
    case floating = "floating"
    case docked = "docked"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .floating: return "theme.navbar.floating".l10n
        case .docked: return "theme.navbar.docked".l10n
        }
    }
}

/// FlClash's tab-switch animation (theme.dart _TabAnimationItem,
/// enum.dart:825): slide or fade. Upstream's config default is
/// fade, but OUR default is slide (v0.2.105): our fade path
/// cross-fades two different pages in a ZStack, so mid-switch
/// both are visible at once and ghost over each other (Dashboard
/// → Proxies shows both titles, "乱跳" on the user's video).
/// Slide offsets the page strip instead, so only one page shows.
/// Fade stays available in the picker for anyone who wants it.
/// Stored here; the tab container that applies it lives in
/// ContentView, which reads this value.
enum ThemeTabAnimation: String, CaseIterable, Identifiable {
    case slide = "slide"
    case fade = "fade"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .slide: return "theme.animation.slide".l10n
        case .fade: return "theme.animation.fade".l10n
        }
    }
}

// v0.2.249 (S-N7): ThemeLiquidGlassMode is deleted with the
// 液态玻璃 picker — the mode only ever saved a preference, nothing
// read it outside the theme preview mock, and Liquid Glass needs
// iOS 26 while the app targets iOS 17 (IPHONEOS_DEPLOYMENT_TARGET
// = 17.0), so it could never take effect on the user's device.

final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    static let storageKey = "ConcordiOS.theme.v1"
    /// One-time v0.2.105 migration flag: a saved tabAnimation of
    /// "fade" (the pre-0.2.105 default) is migrated to slide once
    /// (see load()). Kept separate from the theme blob so the
    /// migration does not re-run after a backup restore.
    static let tabAnimationMigrationKey = "ConcordiOS.theme.tabAnimationMigratedToSlide.v1"

    @Published var appearance: ThemeAppearance = .system
    @Published var accent: ThemeAccent = .blue
    /// A user-added accent colour (hex, e.g. "#FF6B6B"). When set it
    /// overrides `accent`.
    @Published var customAccentHex: String?
    /// User-added accent swatches (hex strings), editable in the
    /// theme page (FlClash: ThemeView custom colours).
    @Published var customColors: [String] = []
    /// Pure black background in dark mode (FlClash: ThemeView).
    @Published var pureBlack: Bool = false
    @Published var colorStyle: ThemeColorStyle = .vivid
    @Published var navBarStyle: ThemeNavBarStyle = .floating
    /// Text scale (FlClash: ThemeView text-scale slider). Off =
    /// follow the system size; on = the slider's DynamicTypeSize.
    @Published var textScaleEnabled: Bool = false
    @Published var textScale: Double = 1.0
    /// Tab-switch animation (FlClash: slide / fade; our default
    /// slide since v0.2.105 — see the enum comment above).
    @Published var tabAnimation: ThemeTabAnimation = .slide

    /// nil = follow the system (SwiftUI decides).
    var colorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// Whether the UI is currently dark (used for pure-black
    /// backgrounds; .system resolves against the device trait).
    var isDark: Bool {
        switch appearance {
        case .dark: return true
        case .light: return false
        case .system: return UITraitCollection.current.userInterfaceStyle == .dark
        }
    }

    /// The accent after the colour style is applied: vivid as-is,
    /// soft desaturated, monochrome greyscale.
    var accentColor: Color {
        let base: Color
        if let hex = customAccentHex, let parsed = Color(hex: hex) {
            base = parsed
        } else {
            base = accent.color
        }
        switch colorStyle {
        case .vivid:
            return base
        case .soft:
            return base.adjusted(saturationMultiplier: 0.7)
        case .monochrome:
            return base.adjusted(saturationMultiplier: 0.0)
        }
    }

    /// The text-size step the root applies (nil = system default).
    var dynamicTypeSize: DynamicTypeSize? {
        guard textScaleEnabled else { return nil }
        switch textScale {
        case ..<0.85: return .xSmall
        case ..<0.95: return .small
        case ..<1.05: return .large
        case ..<1.15: return .xLarge
        case ..<1.25: return .xxLarge
        default: return .xxxLarge
        }
    }

    private init() {
        load()
    }

    private struct Saved: Codable {
        var appearance: String
        var accent: String
        var customAccentHex: String?
        var customColors: [String]
        var pureBlack: Bool
        var colorStyle: String
        var navBarStyle: String
        var textScaleEnabled: Bool
        var textScale: Double
        var tabAnimation: String

        // The post-0.2.17 fields are decoded leniently so themes
        // saved by earlier versions still load.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            appearance = try c.decode(String.self, forKey: .appearance)
            accent = try c.decode(String.self, forKey: .accent)
            customAccentHex = try c.decodeIfPresent(String.self, forKey: .customAccentHex)
            customColors = try c.decodeIfPresent([String].self, forKey: .customColors) ?? []
            pureBlack = try c.decodeIfPresent(Bool.self, forKey: .pureBlack) ?? false
            colorStyle = try c.decodeIfPresent(String.self, forKey: .colorStyle) ?? "vivid"
            navBarStyle = try c.decodeIfPresent(String.self, forKey: .navBarStyle) ?? "floating"
            textScaleEnabled = try c.decodeIfPresent(Bool.self, forKey: .textScaleEnabled) ?? false
            textScale = try c.decodeIfPresent(Double.self, forKey: .textScale) ?? 1.0
            tabAnimation = try c.decodeIfPresent(String.self, forKey: .tabAnimation) ?? "slide"
        }

        init(appearance: String, accent: String, customAccentHex: String?, customColors: [String], pureBlack: Bool, colorStyle: String, navBarStyle: String, textScaleEnabled: Bool, textScale: Double, tabAnimation: String = "slide") {
            self.appearance = appearance
            self.accent = accent
            self.customAccentHex = customAccentHex
            self.customColors = customColors
            self.pureBlack = pureBlack
            self.colorStyle = colorStyle
            self.navBarStyle = navBarStyle
            self.textScaleEnabled = textScaleEnabled
            self.textScale = textScale
            self.tabAnimation = tabAnimation
        }
    }

    /// Re-read the persisted choice (used after a backup restore).
    func reload() {
        load()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        appearance = ThemeAppearance(rawValue: saved.appearance) ?? .system
        accent = ThemeAccent(rawValue: saved.accent) ?? .blue
        customAccentHex = saved.customAccentHex
        customColors = saved.customColors
        pureBlack = saved.pureBlack
        colorStyle = ThemeColorStyle(rawValue: saved.colorStyle) ?? .vivid
        navBarStyle = ThemeNavBarStyle(rawValue: saved.navBarStyle) ?? .floating
        textScaleEnabled = saved.textScaleEnabled
        textScale = saved.textScale
        tabAnimation = ThemeTabAnimation(rawValue: saved.tabAnimation) ?? .slide
        // v0.2.105 migration: fade was the old default, and the
        // fade cross-fade ghosts two pages over each other
        // mid-switch (the "乱跳" the user reported on video), so a
        // saved "fade" from the old-default era is migrated to
        // slide once and persisted. The flag keeps this one-time:
        // after migration, a user who explicitly picks fade in the
        // picker keeps fade (load() then reads the saved value
        // as-is). Fresh installs never hit this — the default is
        // already slide. (The save runs last, after every property
        // is loaded, so it cannot clobber a later field.)
        if saved.tabAnimation == "fade",
           !UserDefaults.standard.bool(forKey: Self.tabAnimationMigrationKey) {
            tabAnimation = .slide
            UserDefaults.standard.set(true, forKey: Self.tabAnimationMigrationKey)
            save()
        }
    }

    func save() {
        let saved = Saved(appearance: appearance.rawValue, accent: accent.rawValue, customAccentHex: customAccentHex, customColors: customColors, pureBlack: pureBlack, colorStyle: colorStyle.rawValue, navBarStyle: navBarStyle.rawValue, textScaleEnabled: textScaleEnabled, textScale: textScale, tabAnimation: tabAnimation.rawValue)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
}

extension Color {
    /// Parse a "#RRGGBB" hex string.
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt64(text, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// Multiply the colour's saturation (HSB), leaving hue and
    /// brightness alone.
    func adjusted(saturationMultiplier: CGFloat) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(self).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return self
        }
        return Color(hue: hue, saturation: saturation * saturationMultiplier, brightness: brightness, opacity: alpha)
    }
}

