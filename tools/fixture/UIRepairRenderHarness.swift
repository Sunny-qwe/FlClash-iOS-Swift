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
    private func select(_ name: String) { action=name; count += 1; showMenu=false }
    private var stats: String {
        let rects=frames.mapValues { [Double($0.minX),Double($0.minY),Double($0.width),Double($0.height)] }
        let o:[String:Any] = ["frames":rects,"action":action,"count":count,"width":Double(width),
                             "legacy":legacy,"dark":dark,"mode":mode]
        let data=try! JSONSerialization.data(withJSONObject:o,options:.sortedKeys)
        return String(data:data,encoding:.utf8)!
    }
    var body: some View {
        GeometryReader { outer in
            ZStack(alignment:.topLeading) {
                VStack(spacing:0) {
                    if mode == "menu" {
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
                        items:items,identifier:"render.menu",onDismiss:{ showMenu=false })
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
@main private struct UIRepairRenderApp: App {
    var body: some Scene { WindowGroup { UIRepairRoot() } }
}
