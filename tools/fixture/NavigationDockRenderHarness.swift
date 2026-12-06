// Only preferences/localization are dependency stubs. ProductionDock.swift
// includes extracted production palette, theme roles, accent enums and dock.
import SwiftUI
import UIKit

private final class ThemeStore {
    static let shared = ThemeStore()
    var isDark = false
    var pureBlack = false
    var accent: ThemeAccent = .blue
    var colorStyle: ThemeColorStyle = .vivid
    var customAccentHex: String?
    var accentColor: Color { accent.color }
}
extension String {
    var l10n: String {
        let titles = ["tab.dashboard": "仪表盘", "tab.proxies": "代理",
                      "tab.profiles": "配置", "tab.tools": "工具"]
        guard let title = titles[self] else { fatalError("Unstubbed localization dependency: \(self)") }
        return title
    }
}

// Backgrounds have no intrinsic size and do not participate in parent's layout.
// Crucially the button/lens probes are INSIDE their production offset modifiers:
// frame(in: .global) therefore observes actual visual ancestor translations.
private struct DockFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
struct DockFrameProbe: View {
    let name: String
    var body: some View {
        GeometryReader { geometry in
            Color.clear.preference(key: DockFramesKey.self,
                                   value: [name: geometry.frame(in: .global)])
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private enum ProductionPaletteAudit {
    static func hex(_ color: Color) -> String {
        let traits = UITraitCollection(userInterfaceStyle: ThemeStore.shared.isDark ? .dark : .light)
        let resolved = UIColor(color).resolvedColor(with: traits)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        precondition(resolved.getRed(&r, green: &g, blue: &b, alpha: &a))
        precondition(abs(a - 1) < 0.001, "Theme roles must be opaque")
        return String(format: "#%02X%02X%02X", Int((r * 255).rounded()),
                      Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
    static func capture() -> [String: Any] {
        let store = ThemeStore.shared
        defer {
            store.isDark = false; store.pureBlack = false
            store.accent = .blue; store.colorStyle = .vivid; store.customAccentHex = nil
        }
        let light = ["page": hex(ConcordTheme.pageBackground),
            "card": hex(ConcordTheme.cardBackground), "sheet": hex(ConcordTheme.sheetBackground),
            "lens": hex(ConcordTheme.tabSelectedFill), "tonal": hex(ConcordTheme.tonalFill),
            "soft": hex(ConcordTheme.softFill), "primary": hex(ConcordTheme.accent),
            "onPrimary": hex(ConcordTheme.onPrimary), "onSurface": hex(ConcordTheme.onSurface),
            "onSurfaceVariant": hex(ConcordTheme.onSurfaceVariant)]
        store.isDark = true
        let darkPage = hex(ConcordTheme.pageBackground)
        store.pureBlack = true
        let pureBlackPage = hex(ConcordTheme.pageBackground)
        store.isDark = false; store.pureBlack = false
        store.accent = .green
        let customGuard = ConcordTheme.usesUpstreamDefaultPalette
        store.accent = .blue; store.colorStyle = .soft
        let softGuard = ConcordTheme.usesUpstreamDefaultPalette
        store.colorStyle = .vivid; store.customAccentHex = "#123456"
        let customHexGuard = ConcordTheme.usesUpstreamDefaultPalette
        return ["light": light, "darkPage": darkPage, "pureBlackPage": pureBlackPage,
                "customGuard": customGuard, "softGuard": softGuard, "customHexGuard": customHexGuard]
    }
}

private struct DockHarnessRoot: View {
    private let paletteAudit = ProductionPaletteAudit.capture()
    let width: CGFloat
    let legacy: Bool
    @State private var selection: AppTab
    @State private var frames: [String: CGRect] = [:]

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        func argument(_ name: String, _ fallback: String) -> String {
            guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return fallback }
            return arguments[index + 1]
        }
        width = CGFloat(Double(argument("--viewport", "390"))!)
        legacy = arguments.contains("--legacy-centering")
        _selection = State(initialValue: AppTab(rawValue: Int(argument("--selected", "0"))!)!)
    }

    @ViewBuilder private var productionDock: some View {
        #if VERIFY_REGRESSION
        if legacy {
            LegacyReferenceNavigationDock(selection: selection, onSelect: { selection = $0 })
        } else {
            ReferenceNavigationDock(selection: selection, onSelect: { selection = $0 })
        }
        #else
        ReferenceNavigationDock(selection: selection, onSelect: { selection = $0 })
        #endif
    }

    private var encodedFrames: String {
        var encoded: [String: [Double]] = [:]
        for (name, frame) in frames {
            encoded[name] = [Double(frame.minX), Double(frame.minY), Double(frame.width), Double(frame.height)]
        }
        let result: [String: Any] = ["selection": selection.rawValue,
            "viewportWidth": Double(width), "scale": Double(UIScreen.main.scale),
            "screen": [0, 0, Double(UIScreen.main.bounds.width), Double(UIScreen.main.bounds.height)],
            "frames": encoded, "legacy": legacy, "paletteAudit": paletteAudit]
        guard let data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    var body: some View {
        GeometryReader { outer in
            VStack(spacing: 0) {
                Text("Production dock / \(Int(width))pt / \(legacy ? "legacy" : "fixed")")
                    .font(.system(size: 13)).padding(.top, 24)
                Text("selection:\(selection.rawValue)")
                    .font(.system(size: 11))
                    .accessibilityIdentifier("render-selection")
                Text("Measured SwiftUI layout")
                    .font(.system(size: 10))
                    .accessibilityIdentifier("render-measurements")
                    .accessibilityValue(encodedFrames)
                Spacer(minLength: 0)
                // Mirror production floatingTabBar + overlay edge/bottom padding.
                productionDock
                    .frame(maxWidth: CGFloat(ReferenceDockGeometry.maximumWidth))
                    .padding(.horizontal, CGFloat(ReferenceDockGeometry.edgeMargin))
                    .padding(.bottom, CGFloat(ReferenceDockGeometry.bottomPadding(
                        safeArea: Double(outer.safeAreaInsets.bottom))))
            }
            .frame(width: width, height: outer.size.height)
            .background(ConcordTheme.pageBackground)
            .background(DockFrameProbe(name: "viewport"))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onPreferenceChange(DockFramesKey.self) { frames = $0 }
        }
        .preferredColorScheme(.light)
        .environment(\.sizeCategory, .large)
    }
}

@main
struct DockRenderApp: App {
    var body: some Scene { WindowGroup { DockHarnessRoot() } }
}
