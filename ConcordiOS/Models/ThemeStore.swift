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
