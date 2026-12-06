// Standalone external-dependency stubs ONLY. ProductionDock.swift is extracted
// from ContentView.swift at test invocation; no dock implementation lives here.
import SwiftUI
import UIKit

private final class ThemeStore {
    static let shared = ThemeStore()
    let isDark = false
}
private enum ConcordTheme {
    static let cardBackground = Color(white: 0.12)
    static let tabSelectedFill = Color(red: 237.0 / 255, green: 235.0 / 255, blue: 238.0 / 255)
    static let tabSelectedForeground = Color(red: 0.15, green: 0.15, blue: 0.18)
    static let tabUnselected = Color(red: 0.45, green: 0.43, blue: 0.47)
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

private struct DockHarnessRoot: View {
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
            "frames": encoded, "legacy": legacy]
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
            .background(Color(red: 0.96, green: 0.95, blue: 0.97))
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
