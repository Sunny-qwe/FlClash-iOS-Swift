// Production declarations are injected by test_ui_repair_render.py above this file.
// Only preference storage/localization are isolated from the app and user data.
private final class ThemeStore {
    static let shared = ThemeStore()
    var isDark = false
    var pureBlack = false
    var accent: ThemeAccent = .blue
    var colorStyle: ThemeColorStyle = .vivid
    var customAccentHex: String?
    var accentColor: Color { accent.color }
}
extension String { var l10n: String { self } }

private struct UIFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
private struct UIFrameProbe: View {
    let name: String
    var body: some View {
        GeometryReader { g in Color.clear.preference(key: UIFramesKey.self, value: [name:g.frame(in:.global)]) }
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
private struct UIRepairRoot: View {
    let width: CGFloat
    let mode: String
    let dark: Bool
    let largeText: Bool
    let legacy: Bool
    let providerWidth: CGFloat
    let menuCap: CGFloat?
    let defaultBack: Bool
    @State private var menuContentHeight: CGFloat = 0
    @State private var backFrame: CGRect = .zero
    @State private var frames: [String: CGRect] = [:]
    @State private var showMenu = false
    @State private var action = "none"
    @State private var count = 0

    init() {
        let args = ProcessInfo.processInfo.arguments
        func arg(_ key: String, _ fallback: String) -> String {
            guard let i=args.firstIndex(of:key), i+1<args.count else { return fallback }
            return args[i+1]
        }
        width=CGFloat(Double(arg("--viewport","390"))!)
        mode=arg("--mode","menu")
        dark=args.contains("--dark")
        largeText=args.contains("--large-text")
        legacy=args.contains("--legacy-color")
        providerWidth=CGFloat(Double(arg("--menu-width","168"))!)
        menuCap=args.contains("--scroll-menu") ? 240 : nil
        defaultBack=args.contains("--back-default")
        ThemeStore.shared.isDark=dark
        if args.contains("--green") { ThemeStore.shared.accent = .green }
    }
    private var items: [ReferenceScreenshotMenuItem] {
        [ReferenceScreenshotMenuItem(title:"二维码",systemImage:"qrcode",accessibilityID:"menu.qr") { select("qr") },
         ReferenceScreenshotMenuItem(title:"文件",systemImage:"doc.badge.arrow.up",accessibilityID:"menu.file") { select("file") },
         ReferenceScreenshotMenuItem(title:"链接",systemImage:"icloud.and.arrow.down",accessibilityID:"menu.link") { select("link") },
         ReferenceScreenshotMenuItem(title:"自定义",systemImage:"square.grid.2x2",dividerBefore:true,
             accessibilityID:"menu.custom",gridPlus:true) { select("custom") }]
    }
    private var providerItems: [ReferenceScreenshotMenuItem] {
        [ReferenceScreenshotMenuItem(title:"添加代理提供方",systemImage:"network",accessibilityID:"provider.proxy") { select("proxy-provider") },
         ReferenceScreenshotMenuItem(title:"添加规则提供方",systemImage:"list.bullet",accessibilityID:"provider.rule") { select("rule-provider") }]
    }
    private func select(_ name: String) { action=name; count += 1; showMenu=false }
    private var stats: String {
        var measuredFrames=frames
        if backFrame.width>0 { measuredFrames["back"]=backFrame }
        let rects=measuredFrames.mapValues { [Double($0.minX),Double($0.minY),Double($0.width),Double($0.height)] }
        let o:[String:Any] = ["frames":rects,"action":action,"count":count,"width":Double(width),
                             "legacy":legacy,"dark":dark,"mode":mode,
                             "menuContentHeight":Double(menuContentHeight),"menuCap":menuCap.map(Double.init) ?? 0,
                             "providerWidth":Double(providerWidth),"defaultBack":defaultBack]
        let data=try! JSONSerialization.data(withJSONObject:o,options:.sortedKeys)
        return String(data:data,encoding:.utf8)!
    }
    var body: some View {
        GeometryReader { outer in
            ZStack(alignment:.topLeading) {
                VStack(spacing:0) {
                    if mode.hasPrefix("back-") {
                        UIRepairBackHost(native:mode == "back-native",defaultBack:defaultBack,
                            onFrame:{ backFrame=$0 }) {
                            action="back-custom"; count += 1
                        }
                    } else if mode == "providers" {
                        Text("外部资源 · 独立组件").frame(height:56)
                        ReferenceScreenshotMenu(items:providerItems,width:providerWidth,maxHeight:menuCap,
                            identifier:"provider.menu",onContentHeightChange:{ menuContentHeight=$0 })
                            .background(UIFrameProbe(name:"providerMenu"))
                        Spacer(minLength:0)
                    } else if mode == "menu" || mode == "providers-overlay" {
                        HStack(spacing:8) {
                            Text("配置").font(.system(size:24,weight:.semibold))
                            Spacer(minLength:8)
                            UpstreamBarButtonGroup(firstSystemName:"arrow.clockwise",firstLabel:"更新",firstAction:{ select("refresh") },
                                secondSystemName:"line.3.horizontal.decrease",secondLabel:"排序",secondAction:{ select("sort") },
                                backgroundRole:legacy ? .legacyTonal : .pageRaised)
                                .background(UIFrameProbe(name:"group"))
                            Button { showMenu.toggle() } label: {
                                Image(systemName:"plus.circle").font(.system(size:20))
                                    .frame(width:44,height:44).background(ConcordTheme.cardBackground,in:Circle())
                            }.buttonStyle(.plain).accessibilityIdentifier("trigger")
                                .background(UIFrameProbe(name:"trigger"))
                        }.padding(.horizontal,16).frame(height:56)
                        Spacer(minLength:0)
                    } else {
                        Text("DNS").font(.title3).frame(height:56)
                        DnsEmptyState(title:mode == "dnsprofile" ? "暂无设置项" : "暂无覆写项",
                            description:mode == "dnsprofile" ? "仅作用于当前配置，未添加的项使用默认值。" : "仅作用于当前配置，未添加的项使用默认值。") {
                                DnsAddButton(title:mode == "dnsprofile" ? "添加设置项" : "添加覆写项") { select("dns-add") }
                                    .accessibilityIdentifier("dns-add")
                            }.background(UIFrameProbe(name:"dns"))
                    }
                    Text("measurement").font(.system(size:10)).frame(height:30)
                        .accessibilityIdentifier("ui-measurements").accessibilityValue(stats)
                }
                .frame(width:width,height:outer.size.height)
                .background(ConcordTheme.pageBackground).background(UIFrameProbe(name:"viewport"))
                if showMenu, let trigger=frames["trigger"], let viewport=frames["viewport"] {
                    ReferenceAnchoredMenuOverlay(anchor:CGRect(x:trigger.minX-viewport.minX,y:trigger.minY-viewport.minY,
                        width:trigger.width,height:trigger.height),availableSize:CGSize(width:width,height:outer.size.height),
                        items:mode == "providers-overlay" ? providerItems : items,
                        identifier:"render.menu",onDismiss:{ showMenu=false })
                }
            }.frame(width:width,height:outer.size.height)
                .onPreferenceChange(UIFramesKey.self) { frames=$0 }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .background(ConcordTheme.pageBackground.ignoresSafeArea())
        .foregroundStyle(ConcordTheme.onSurface)
        .preferredColorScheme(dark ? .dark : .light)
        .environment(\.dynamicTypeSize,largeText ? .accessibility3 : .large)
    }
}
// These are fixture-owned hosts, NOT production pages/navigation coverage.
// Both placements render the exact extracted UpstreamBackButton and press style.
private struct UIRepairBackHost: View {
    let native: Bool
    let defaultBack: Bool
    let onFrame: (CGRect) -> Void
    let onCustomBack: () -> Void
    @State private var path = ["detail"]

    private var backControl: some View {
        Group {
            if defaultBack { UpstreamBackButton() }
            else { UpstreamBackButton(action:onCustomBack) }
        }
        .accessibilityIdentifier("back-control")
        .background {
            // Native toolbar hosting may isolate PreferenceKey propagation.
            // Report the actual label layout directly; no production hook.
            GeometryReader { geometry in
                Color.clear
                    .onAppear { onFrame(geometry.frame(in:.global)) }
                    .onChange(of:geometry.frame(in:.global)) { _,rect in onFrame(rect) }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    // Filled from UpstreamNavBarModifier's actual toolbar block by the generator.
    // The content slot stays instrumented; production availability/policy is intact.
    // PRODUCTION_BACK_TOOLBAR
    var body: some View {
        NavigationStack(path:$path) {
            Text("返回完成").accessibilityIdentifier("back-root")
                .navigationDestination(for:String.self) { _ in
                    VStack(spacing:0) {
                        if !native {
                            HStack {
                                backControl
                                Text("页面自有返回")
                                Spacer(minLength:0)
                            }.padding(.horizontal,16).frame(height:56)
                        }
                        Text("独立生产组件，非整 App").accessibilityIdentifier("back-detail")
                        Spacer(minLength:0)
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(ConcordTheme.pageBackground)
                    .navigationTitle(native ? "原生工具栏" : "")
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationBarBackButtonHidden(true)
                    .toolbar {
                        if native { productionBackToolbar }
                    }
                    .toolbarBackground(ConcordTheme.pageBackground,for:.navigationBar)
                    .toolbarBackground(.visible,for:.navigationBar)
                }
        }
    }
}
@main private struct UIRepairRenderApp: App {
    var body: some Scene { WindowGroup { UIRepairRoot() } }
}
