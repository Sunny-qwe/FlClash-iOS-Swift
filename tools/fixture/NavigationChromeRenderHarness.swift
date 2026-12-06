// Fixture-only code. Production navigation + theme are concatenated ABOVE this
// file verbatim; no fake resolver/nav bar/theme store is used. No VPN/core import.
import SwiftUI
import UIKit

// Explicit dependency substitution: theme preference label localization only.
// Navigation test titles are provided below and do not depend on this fallback.
extension String { var l10n: String { self } }

private struct ChromeConfiguration {
    let width: CGFloat
    let height: CGFloat
    let empty: Bool
    let dark: Bool
    let inject: Bool
    let session: String
    init() {
        let args = ProcessInfo.processInfo.arguments
        func value(_ key: String, _ fallback: String) -> String {
            guard let i = args.firstIndex(of: key), i + 1 < args.count else { return fallback }
            return args[i + 1]
        }
        width = CGFloat(Double(value("--width", "390")) ?? 390)
        height = CGFloat(Double(value("--height", "844")) ?? 844)
        empty = args.contains("--empty")
        dark = args.contains("--dark")
        inject = args.contains("--controlled-item-override")
        session = value("--session", "manual")
    }
}

private func chromeRect(_ rect: CGRect) -> [Double] {
    [Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height)]
}
private func chromeRGBA(_ color: UIColor?, traits: UITraitCollection) -> [Double]? {
    guard let color else { return nil }
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    guard color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
    return [Double(r), Double(g), Double(b), Double(a)]
}
private func chromeAppearance(_ appearance: UINavigationBarAppearance?, traits: UITraitCollection) -> [String: Any] {
    guard let appearance else { return ["isNil": true] }
    return ["isNil": false,
            "identity": String(describing: ObjectIdentifier(appearance)),
            "backgroundColor": chromeRGBA(appearance.backgroundColor, traits: traits) as Any? ?? NSNull(),
            "shadowColor": chromeRGBA(appearance.shadowColor, traits: traits) as Any? ?? NSNull(),
            "backgroundEffect": appearance.backgroundEffect.map { String(describing: type(of: $0)) } as Any? ?? NSNull(),
            "shadowImageSize": appearance.shadowImage.map { [Double($0.size.width), Double($0.size.height)] } as Any? ?? NSNull()]
}
private func chromeAppearances(_ item: UINavigationItem, traits: UITraitCollection) -> [String: Any] {
    ["standard": chromeAppearance(item.standardAppearance, traits: traits),
     "scrollEdge": chromeAppearance(item.scrollEdgeAppearance, traits: traits),
     "compact": chromeAppearance(item.compactAppearance, traits: traits),
     "compactScrollEdge": chromeAppearance(item.compactScrollEdgeAppearance, traits: traits)]
}
private func chromeNavigation(_ controller: UIViewController?) -> UINavigationController? {
    guard let controller else { return nil }
    if let nav = controller as? UINavigationController { return nav }
    for child in controller.children {
        if let nav = chromeNavigation(child) { return nav }
    }
    return chromeNavigation(controller.presentedViewController)
}

// Read-only diagnostics except for the explicitly enabled controlled override.
// No navigation delegate replacement, swizzling, private view traversal, display
// hiding, translucency/safe-area manipulation or production instrumentation.
private final class ChromeRecorder: NSObject, ObservableObject {
    static let shared = ChromeRecorder()
    let config = ChromeConfiguration()
    @Published var status = "idle"
    weak var window: UIWindow?
    private var displayLink: CADisplayLink?
    private var expires: CFTimeInterval = 0
    private var started: CFTimeInterval = 0
    private var frame = 0
    private var phase = "initial"
    private var events: [[String: Any]] = []
    private var frames: [[String: Any]] = []
    private var injectedTransitions = Set<ObjectIdentifier>()
    private var transitionFirstFrame: [ObjectIdentifier: Int] = [:]
    private var injectedAt: [ObjectIdentifier: Int] = [:]
    private var transitionIDs: [ObjectIdentifier: Int] = [:]
    // Prevent address reuse from making a later native transition look like an
    // already-injected one. Fixture-only strong retention, released on exit.
    private var retainedCoordinators: [UIViewControllerTransitionCoordinator] = []
    private var pngCount = 0
    private var pixelFailures = 0
    private var appearanceFailures = 0
    private var injectedAppearanceFailures = 0
    private var naturalAppearanceFailures = 0
    private var activeFrames = 0
    private var clickCount = 0
    private var errorMessages: [String] = []
    private var recordedWindowAttachment = false

    private override init() {
        super.init()
        events.append(["kind": "fixtureLaunch", "session": config.session])
        // Persist a launch checkpoint even when XCTest fails before first tap.
        // This is diagnostic state, not fabricated transition/frame evidence.
        flush()
    }

    private var directory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ChromeEvidence/\(config.session)", isDirectory: true)
    }

    func attach(_ window: UIWindow?) {
        guard let window else { return }
        self.window = window
        guard !recordedWindowAttachment else { return }
        recordedWindowAttachment = true
        begin("launch-baseline", seconds: 1)
        event("windowAttached", NSCoder.string(for: window.bounds))
        flush()
    }
    func begin(_ name: String, seconds: Double = 2.5) {
        phase = name
        let now = CACurrentMediaTime()
        if started == 0 { started = now }
        expires = max(expires, now + seconds)
        events.append(["kind": "phase", "name": name, "t": now - started, "frame": frame])
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        status = "recording"
    }
    func event(_ kind: String, _ value: String) {
        events.append(["kind": kind, "value": value, "frame": frame, "t": CACurrentMediaTime() - started])
    }
    func clicked() {
        clickCount += 1
        event("toolbarClick", String(clickCount))
    }
    func finish() {
        displayLink?.invalidate()
        displayLink = nil
        flush()
        status = "saved"
    }
    private func flush() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let summary: [String: Any] = ["schema": 1, "session": config.session,
                "viewport": [Double(config.width), Double(config.height)], "empty": config.empty,
                "initialDark": config.dark, "controlledInjection": config.inject,
                "frameCount": frames.count, "activeTransitionFrames": activeFrames,
                "pngCount": pngCount, "pixelFailureFrames": pixelFailures,
                "appearanceFailureFrames": appearanceFailures,
                "controlledRecoveryFailureFrames": injectedAppearanceFailures,
                "naturalAppearanceFailureFrames": naturalAppearanceFailures,
                "injectionCount": injectedTransitions.count, "toolbarClicks": clickCount,
                "events": events, "errors": errorMessages,
                "pixelCapture": "drawHierarchy(afterScreenUpdates:false), independent compositor screen.mov retained by runner",
                "gestureSemantics": "unmodified production FullScreenDragBack (content translation, then dismiss); UIKit coordinator may be absent during finger tracking"]
            let data = try JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys, .prettyPrinted])
            try data.write(to: directory.appendingPathComponent("summary.json"), options: .atomic)
            var jsonl = Data()
            for record in frames {
                jsonl.append(try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]))
                jsonl.append(0x0A)
            }
            try jsonl.write(to: directory.appendingPathComponent("frames.jsonl"), options: .atomic)
        } catch {
            status = "ERROR: \(error)"
        }
    }

    private func appearanceIsWrong(_ item: UINavigationItem, bar: UINavigationBar, expected: [Double], traits: UITraitCollection) -> Bool {
        let itemValues = [item.standardAppearance, item.scrollEdgeAppearance,
                          item.compactAppearance, item.compactScrollEdgeAppearance]
        let defaults: [UINavigationBarAppearance?] = [bar.standardAppearance, bar.scrollEdgeAppearance,
                                                     bar.compactAppearance, bar.compactScrollEdgeAppearance]
        for i in 0..<4 {
            let value = itemValues[i] ?? defaults[i] ?? bar.standardAppearance
            if value.backgroundEffect != nil { return true }
            guard let background = chromeRGBA(value.backgroundColor, traits: traits) else { return true }
            if zip(background, expected).contains(where: { abs($0.0 - $0.1) > 0.035 }) { return true }
            guard let shadow = chromeRGBA(value.shadowColor, traits: traits), shadow[3] < 0.01 else { return true }
            if let image = value.shadowImage, image.size != .zero { return true }
        }
        return false
    }

    private func inject(_ owners: [UIViewController], nav: UINavigationController, id: ObjectIdentifier) {
        // CONTROLLED LIFECYCLE TEST, not a claim about SwiftUI internals. Once per
        // real transition, replace all four public item appearances with copies,
        // preserving title/button attributes but reintroducing a separator.
        for owner in owners {
            let old = owner.navigationItem
            func replaced(_ source: UINavigationBarAppearance?) -> UINavigationBarAppearance {
                let copy = ((source ?? nav.navigationBar.standardAppearance).copy() as? UINavigationBarAppearance)!
                copy.shadowColor = UIColor.black.withAlphaComponent(0.7)
                copy.shadowImage = nil
                return copy
            }
            old.standardAppearance = replaced(old.standardAppearance)
            old.scrollEdgeAppearance = replaced(old.scrollEdgeAppearance)
            old.compactAppearance = replaced(old.compactAppearance)
            old.compactScrollEdgeAppearance = replaced(old.compactScrollEdgeAppearance)
        }
        injectedTransitions.insert(id)
        injectedAt[id] = frame
        event("controlledPublicItemOverride", String(transitionIDs[id] ?? 0))
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard CACurrentMediaTime() < expires else { finish(); return }
        guard let window, let nav = chromeNavigation(window.rootViewController), !nav.navigationBar.isHidden else { return }
        let bar = nav.navigationBar
        let traits = bar.traitCollection
        let rect = bar.convert(bar.bounds, to: window)
        guard rect.width > 1, rect.height > 1, rect.minY < window.bounds.maxY else { return }
        frame += 1
        let coordinator = nav.transitionCoordinator ?? nav.topViewController?.transitionCoordinator
        let id = coordinator.map { ObjectIdentifier($0 as AnyObject) }
        var owners = nav.viewControllers
        let from = coordinator?.viewController(forKey: .from)
        let to = coordinator?.viewController(forKey: .to)
        for owner in [from, to].compactMap({ $0 }) where !owners.contains(where: { $0 === owner }) { owners.append(owner) }
        if let id, transitionIDs[id] == nil {
            if let coordinator { retainedCoordinators.append(coordinator) }
            transitionIDs[id] = transitionIDs.count + 1
            transitionFirstFrame[id] = frame
            event("transitionBegan", String(transitionIDs[id]!))
            coordinator?.animate(alongsideTransition: nil) { [weak self] context in
                self?.event("transitionCompleted", context.isCancelled ? "cancelled" : "completed")
            }
        }
        if let coordinator, let id, config.inject, !injectedTransitions.contains(id),
           frame - (transitionFirstFrame[id] ?? frame) >= 3 {
            inject([from, to].compactMap { $0 }, nav: nav, id: id)
            event("injectionPercent", String(Double(coordinator.percentComplete)))
        }
        let expected = chromeRGBA(UIColor(ConcordTheme.pageBackground), traits: traits) ?? [0, 0, 0, 1]
        let checkedOwners = coordinator == nil ? [nav.topViewController].compactMap { $0 } : [from, to].compactMap { $0 }
        let wrong = checkedOwners.contains { appearanceIsWrong($0.navigationItem, bar: bar, expected: expected, traits: traits) }
        // Injected frame and next two display callbacks are explicit recovery
        // grace; genuine longer-lived replacement is a measurable regression.
        let afterInjection = id.flatMap { injectedAt[$0] }.map { frame - $0 }
        let eligible = frame > 3 && (afterInjection == nil || afterInjection! > 2)
        if coordinator != nil { activeFrames += 1 }
        if wrong && eligible {
            appearanceFailures += 1
            if let afterInjection, afterInjection > 2 { injectedAppearanceFailures += 1 }
            else { naturalAppearanceFailures += 1 }
        }
        var record: [String: Any] = ["frame": frame, "timestamp": link.timestamp,
            "targetTimestamp": link.targetTimestamp, "t": CACurrentMediaTime() - started,
            "phase": phase, "barRect": chromeRect(rect), "windowBounds": chromeRect(window.bounds),
            "safeAreaInsets": [Double(window.safeAreaInsets.top), Double(window.safeAreaInsets.bottom)],
            "scale": Double(window.screen.scale), "expectedBackgroundRGBA": expected,
            "actualNavigationWindowRect": chromeRect(nav.view.convert(nav.view.bounds, to: window)),
            "wallTimeUnix": Date().timeIntervalSince1970,
            "topOwner": nav.topViewController.map { String(describing: ObjectIdentifier($0)) } ?? "nil",
            "transition": ["active": coordinator != nil,
                "id": id.flatMap { transitionIDs[$0] } as Any? ?? NSNull(),
                "percentComplete": Double(coordinator?.percentComplete ?? 0),
                "interactive": coordinator?.isInteractive ?? false,
                "cancelled": coordinator?.isCancelled ?? false,
                "duration": coordinator?.transitionDuration ?? 0,
                "fromOwner": from.map { String(describing: ObjectIdentifier($0)) } ?? "nil",
                "toOwner": to.map { String(describing: ObjectIdentifier($0)) } ?? "nil"],
            "barAppearances": ["standard": chromeAppearance(bar.standardAppearance, traits: traits),
                "scrollEdge": chromeAppearance(bar.scrollEdgeAppearance, traits: traits),
                "compact": chromeAppearance(bar.compactAppearance, traits: traits),
                "compactScrollEdge": chromeAppearance(bar.compactScrollEdgeAppearance, traits: traits)],
            "items": owners.map { owner in ["owner": String(describing: ObjectIdentifier(owner)),
                "class": String(describing: type(of: owner)),
                "title": owner.navigationItem.title ?? "", "appearances": chromeAppearances(owner.navigationItem, traits: traits)] },
            "appearanceWrong": wrong, "eligibleForFailure": eligible,
            "framesSinceControlledOverride": afterInjection as Any? ?? NSNull()]
        do {
            let pixels = try capture(window: window, barRect: rect, expected: expected)
            let name = String(format: "frame-%06d.png", frame)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try pixels.png.write(to: directory.appendingPathComponent(name), options: .atomic)
            pngCount += 1
            record["png"] = name
            record["pixels"] = pixels.metrics
            if pixels.failed && eligible { pixelFailures += 1 }
        } catch { errorMessages.append("frame \(frame): \(error)") }
        frames.append(record)
        // Frequent atomic checkpoints survive test failures/termination.
        if frame % 60 == 0 { flush() }
    }

    private func capture(window: UIWindow, barRect: CGRect, expected: [Double]) throws -> (png: Data, metrics: [String: Any], failed: Bool) {
        let crop = CGRect(x: barRect.minX, y: max(0, barRect.minY), width: barRect.width,
                          height: min(window.bounds.maxY, barRect.maxY + 14) - max(0, barRect.minY))
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.screen.scale
        format.preferredRange = .standard
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: crop.size, format: format)
        let rendered = renderer.image { context in
            context.cgContext.translateBy(x: -crop.minX, y: -crop.minY)
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        guard let image = rendered.cgImage, let png = rendered.pngData() else { throw NSError(domain: "ChromeCapture", code: 1) }
        let w = image.width, h = image.height
        let bytesPerRow = w * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * h)
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(image, in: CGRect(x: CGFloat.zero, y: CGFloat.zero, width: CGFloat(w), height: CGFloat(h)))
            return true
        }
        guard ok else { throw NSError(domain: "ChromeCapture", code: 2) }
        let scale = Double(format.scale)
        let edge = Int(((Double(barRect.maxY - crop.minY)) * scale).rounded())
        let left = max(1, Int(5 * scale)), right = min(w - 1, w - Int(5 * scale))
        func rgb(_ x: Int, _ y: Int) -> [Int] {
            let offset = min(max(y, 0), h - 1) * bytesPerRow + min(max(x, 0), w - 1) * 4
            return [Int(bytes[offset]), Int(bytes[offset + 1]), Int(bytes[offset + 2])]
        }
        func distance(_ a: [Int], _ b: [Int]) -> Double {
            zip(a, b).map { abs(Double($0.0 - $0.1)) }.max() ?? 0
        }
        let expectedRGB = expected.prefix(3).map { Int(($0 * 255).rounded()) }
        let span = max(1, right - left)
        var longestLineRatio = 0.0
        var edgeRows: [[String: Any]] = []
        for y in max(2, edge - 2)...min(h - 3, edge + 2) {
            var linePixels = 0
            var mismatchPixels = 0
            for x in left..<right {
                let value = rgb(x, y)
                if distance(value, expectedRGB) > 12 { mismatchPixels += 1 }
                // Narrow high-contrast line at the stationary bar boundary only.
                // Broad/diagonally moving transition shadows are separately logged.
                if distance(value, expectedRGB) > 12 && distance(value, rgb(x, y - 2)) > 6 && distance(value, rgb(x, y + 2)) > 6 { linePixels += 1 }
            }
            let ratio = Double(linePixels) / Double(span)
            longestLineRatio = max(longestLineRatio, ratio)
            edgeRows.append(["pixelY": y, "thinLineFraction": ratio,
                             "backgroundMismatchFraction": Double(mismatchPixels) / Double(span)])
        }
        let topRow = max(0, edge - Int(6 * scale))
        let belowRow = min(h - 1, edge + Int(8 * scale))
        let topMismatch = Double((left..<right).filter { distance(rgb($0, topRow), expectedRGB) > 12 }.count) / Double(span)
        let belowMismatch = Double((left..<right).filter { distance(rgb($0, belowRow), expectedRGB) > 12 }.count) / Double(span)
        let metrics: [String: Any] = ["cropWindowRect": chromeRect(crop), "pixelDimensions": [w, h],
            "barBottomPixelY": edge, "edgeRows": edgeRows,
            "longSeparatorFraction": longestLineRatio, "topBackgroundMismatchFraction": topMismatch,
            "belowBarBandMismatchFraction": belowMismatch,
            "rawEdgeRGBSamples": stride(from: left, to: right, by: max(1, span / 16)).map { x -> [String: Any] in ["x": x, "rgb": rgb(x, edge)] },
            "classification": "long thin stationary edge != broad moving content shadow"]
        return (png, metrics, longestLineRatio >= 0.80 || topMismatch >= 0.50)
    }
}

private struct ChromeWindowProbe: UIViewRepresentable {
    final class ProbeView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { ChromeRecorder.shared.attach(window) }
        }
    }
    func makeUIView(context: Context) -> ProbeView { ProbeView(frame: .zero) }
    func updateUIView(_ view: ProbeView, context: Context) {
        if let window = view.window { ChromeRecorder.shared.attach(window) }
    }
}

// A native leaf avoids SwiftUI container identifier propagation / Text
// collapsing. Publish both label and value explicitly; XCTest queries by ID
// across element types, rather than assuming SwiftUI emits StaticText.
private struct ChromeStateReadout: UIViewRepresentable {
    let value: String
    func makeUIView(context: Context) -> UILabel {
        let label = UILabel(frame: .zero)
        label.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        label.textAlignment = .center
        label.isAccessibilityElement = true
        label.accessibilityIdentifier = "chrome-state"
        label.accessibilityTraits = .staticText
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }
    func updateUIView(_ label: UILabel, context: Context) {
        label.text = value
        label.accessibilityLabel = value
        label.accessibilityValue = value
    }
}

private enum ChromeRoute: String, Hashable { case proxies, rules }

private struct ChromeHarnessRoot: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject private var recorder = ChromeRecorder.shared
    @State private var path: [ChromeRoute] = []
    @State private var actionClicks = 0
    private let config = ChromeRecorder.shared.config

    init() {
        let config = ChromeRecorder.shared.config
        ThemeStore.shared.appearance = config.dark ? .dark : .light
        ThemeStore.shared.accent = .blue
        ThemeStore.shared.customAccentHex = nil
        ThemeStore.shared.colorStyle = .vivid
        ThemeStore.shared.pureBlack = false
    }

    private func push(_ route: ChromeRoute) {
        recorder.begin("push-\(route.rawValue)")
        withAnimation { path.append(route) }
    }
    private var advanced: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("高级配置").font(.headline)
                Button("代理") { push(.proxies) }
                    .accessibilityIdentifier("push-proxies")
                Button("规则集") { push(.rules) }
                    .accessibilityIdentifier("push-rules")
                ForEach(0..<18) { i in
                    HStack { Text("高级设置 \(i + 1)"); Spacer(); Image(systemName: "chevron.right") }
                        .padding(12).background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
                }
            }.padding(16)
        }
        .background(ConcordTheme.pageBackground)
        .accessibilityIdentifier("page-advanced")
        .upstreamNavBar(title: "高级设置")
    }

    @ViewBuilder private func destination(_ route: ChromeRoute) -> some View {
        if route == .proxies {
            List {
                if config.empty {
                    Text("暂无代理").listRowSeparator(.hidden)
                        .listRowBackground(ConcordTheme.pageBackground)
                } else {
                    ForEach(0..<32) { i in
                        HStack { Text("代理 \(i + 1)"); Spacer(); Text("\(20 + i) ms") }
                            .listRowSeparator(.hidden).listRowBackground(ConcordTheme.cardBackground)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ConcordTheme.pageBackground)
            .upstreamNavBar(title: "代理")
            .modifier(FullScreenDragBack())
            .accessibilityIdentifier("page-proxies")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if config.empty { Text("暂无规则集") }
                    else {
                        ForEach(0..<30) { i in
                            Text("规则集 \(i + 1)").frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16).background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            .background(ConcordTheme.pageBackground)
            .upstreamNavBar(title: "规则集")
            .modifier(FullScreenDragBack())
            .accessibilityIdentifier("page-rules")
        }
    }

    var body: some View {
        GeometryReader { outer in
            ZStack(alignment: .top) {
                Color.black.opacity(0.12).ignoresSafeArea()
                NavigationStack(path: $path) {
                    advanced.navigationDestination(for: ChromeRoute.self) { route in
                        destination(route)
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button {
                                        actionClicks += 1
                                        recorder.clicked()
                                    } label: { Image(systemName: "plus") }
                                    .accessibilityLabel("操作")
                                    .accessibilityIdentifier("toolbar-action")
                                }
                            }
                    }
                }
                .frame(width: min(config.width, outer.size.width),
                       height: min(config.height, outer.size.height))
                .applyOpaqueNavBarBackground()
                .tint(ConcordTheme.accent)
                .onChange(of: path) { old, new in
                    recorder.begin(new.count > old.count ? "push-depth-\(new.count)" : "pop-depth-\(new.count)")
                    recorder.event("pathDepth", String(new.count))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                VStack(spacing: 2) {
                    HStack(spacing: 16) {
                        Button("采样") { recorder.begin("gesture-or-scroll", seconds: 4) }
                            .accessibilityIdentifier("arm-capture")
                        Button("主题") {
                            recorder.begin("live-theme", seconds: 3)
                            theme.appearance = theme.appearance == .dark ? .light : .dark
                            theme.accent = theme.accent == .blue ? .magenta : .blue
                            recorder.event("theme", "\(theme.appearance.rawValue)/\(theme.accent.rawValue)")
                        }.accessibilityIdentifier("change-theme")
                        Button("保存") { recorder.finish() }.accessibilityIdentifier("save-evidence")
                    }
                    ChromeStateReadout(value: "depth:\(path.count) clicks:\(actionClicks) \(recorder.status)")
                        .frame(width: 280, height: 22)
                }
                .padding(6).background(ConcordTheme.cardBackground)
                .accessibilityElement(children: .contain)
            }
            .background(ChromeWindowProbe().frame(width: 0, height: 0))
        }
        .preferredColorScheme(theme.colorScheme)
        .environment(\.sizeCategory, .large)
    }
}

@main
private struct ChromeRenderApp: App {
    var body: some Scene { WindowGroup { ChromeHarnessRoot() } }
}
