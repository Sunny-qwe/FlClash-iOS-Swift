import SwiftUI
import Combine
import UIKit

// MARK: - Main navigation (reference screenshots IMG_1082 / IMG_1083)
// Four tabs — 仪表盘 / 代理 / 配置 / 工具 — in a floating
// transparent bar (v0.2.103: no container background or shadow —
// MuYu IMG_1281). The native tab bar is hidden; the bar below is the
// only tab UI. Rules / Logs / IP quality / Shortcuts live under
// the 工具 → 常规 page (see ToolsView.swift / SettingsView.swift).

// BEGIN REFERENCE_DOCK_LOGIC
/// Layout follows the pinned NavigationDock contract; values are points, not
/// video pixels. Pure Foundation so the same production code is tested by CI.
enum ReferenceDockGeometry {
    static let height = 62.0
    static let padding = 4.0
    static let edgeMargin = 21.0
    static let maximumWidth = 360.0
    struct Slot {
        let center: Double
        let lensWidth: Double
        let hitWidth: Double
    }
    static func bottomPadding(safeArea: Double) -> Double {
        max(0, edgeMargin - max(0, safeArea))
    }
    static func layout(width: Double, labelWidths: [Double]) -> [Slot] {
        guard !labelWidths.isEmpty else { return [] }
        let count = labelWidths.count
        let span = max(0, width - padding * 2)
        if count == 1 { return [Slot(center: width / 2, lensWidth: span, hitWidth: span)] }
        let widest = labelWidths.max() ?? 0
        let rooms = labelWidths.map { max(54, $0 + 12) }
        let shortTitles = widest + 12 <= 54
        let rest = shortTitles ? 40.0 / 3 : 28.0 / 3
        let wanted = rooms.reduce(0, +)
        var lens = max((span + rest * Double(count - 1)) / Double(count), widest + 40)
        // Upstream chooses the crowded/titled branch before applying the
        // four-short-title 94pt floor; applying it early changes 310pt bars.
        let initialOverlap = (lens * Double(count) - span) / Double(count - 1)
        let crowded = span < wanted + 82
        if crowded || initialOverlap > 22 {
            let overlap = min(crowded ? 8.25 : 28, span)
            let room = max(0, span - overlap)
            let cells: [Double]
            if wanted <= room {
                cells = rooms.map { $0 * room / wanted }
            } else {
                let floor = min(room / Double(count), 32)
                let sorted = rooms.sorted(by: >)
                var taken = 0.0, cut = 0.0
                for index in sorted.indices {
                    taken += sorted[index]
                    cut = (taken - (room - Double(count - index - 1) * floor)) / Double(index + 1)
                    if index == count - 1 || sorted[index + 1] - cut <= floor { break }
                }
                cells = rooms.map { max($0 - cut, floor) }
            }
            var start = padding + overlap / 2
            return cells.map { cell in
                defer { start += cell }
                return Slot(center: start + cell / 2, lensWidth: cell + overlap, hitWidth: cell)
            }
        }
        if count == 4 && shortTitles { lens = max(94, lens) }
        let overlap = (lens * Double(count) - span) / Double(count - 1)
        let cell = max(0, lens - overlap)
        return (0..<count).map { index in
            Slot(center: padding + overlap / 2 + (Double(index) + 0.5) * cell,
                 lensWidth: lens, hitWidth: cell)
        }
    }
    static func position(x: Double, slots: [Slot]) -> Double {
        guard slots.count > 1 else { return 0 }
        if x <= slots[0].center { return 0 }
        for index in 0..<(slots.count - 1) where x <= slots[index + 1].center {
            let pitch = max(1, slots[index + 1].center - slots[index].center)
            return Double(index) + (x - slots[index].center) / pitch
        }
        return Double(slots.count - 1)
    }
    static func lens(at position: Double, slots: [Slot]) -> (center: Double, width: Double) {
        guard let first = slots.first else { return (0, 0) }
        guard slots.count > 1 else { return (first.center, first.lensWidth) }
        let value = min(max(0, position), Double(slots.count - 1))
        let lower = min(Int(value), slots.count - 2)
        let fraction = value - Double(lower)
        return (slots[lower].center + (slots[lower + 1].center - slots[lower].center) * fraction,
                slots[lower].lensWidth + (slots[lower + 1].lensWidth - slots[lower].lensWidth) * fraction)
    }
}

/// A vertical drag or any excursion outside the actual bar cancels this
/// sequence permanently, even if the finger comes back before release.
/// SwiftUI owns recognition/cancellation; this pure state is shared with CI.
struct ReferenceDockDrag {
    enum Direction { case pending, horizontal, cancelled }
    private(set) var direction: Direction = .pending

    mutating func update(dx: Double, dy: Double, y: Double, height: Double) -> Bool {
        guard direction != .cancelled else { return false }
        guard y >= 0 && y <= height else {
            direction = .cancelled
            return false
        }
        if direction == .pending {
            if abs(dx) >= 8 && abs(dx) > abs(dy) {
                direction = .horizontal
            } else if abs(dy) >= 8 && abs(dy) >= abs(dx) {
                direction = .cancelled
            }
        }
        return direction == .horizontal
    }

    func canCommit(y: Double, height: Double) -> Bool {
        direction == .horizontal && y >= 0 && y <= height
    }
}

enum ReferenceTabSlide {
    struct Plan {
        let order: [Int]
        let start: Int
        let target: Int
    }
    /// Swap the SOURCE next to the destination; do not select an unrelated
    /// intermediate tab or wake its lifecycle just to cross a large distance.
    static func plan(from source: Int, to target: Int, count: Int) -> Plan {
        precondition((0..<count).contains(source) && (0..<count).contains(target))
        var order = Array(0..<count)
        var start = source
        if abs(target - source) > 1 {
            start = target > source ? target - 1 : target + 1
            order.swapAt(source, start)
        }
        return Plan(order: order, start: start, target: target)
    }
}
// END REFERENCE_DOCK_LOGIC

/// The four main tabs.
enum AppTab: Int, CaseIterable {
    case dashboard = 0
    case proxies = 1
    case profiles = 2
    case tools = 3

    var title: String {
        switch self {
        case .dashboard: return "tab.dashboard".l10n
        case .proxies: return "tab.proxies".l10n
        case .profiles: return "tab.profiles".l10n
        case .tools: return "tab.tools".l10n
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "square.grid.2x2.fill"
        case .proxies: return "globe"
        case .profiles: return "doc.text.fill"
        case .tools: return "briefcase.fill"
        }
    }
}

/// Lifecycle action channel (v0.2.193, J7): the TrafficStore 1 s
/// tick start/stop, the proxy refresh and the VPN auto-run live in
/// the ContentTickLifecycleView leaf (which observes TrafficStore /
/// ProxyStore itself), so ContentView's root no longer subscribes
/// to either store. A class, not a struct: the root's launch .task
/// captures this reference at body-evaluation time, and the leaf
/// fills the closures in .onAppear — the task reads them through
/// the same object when it reaches them, after its earlier awaits.
/// (A struct channel would freeze the empty defaults: the .task
/// closure captures the struct value, not the later fill.)
final class ContentLifecycleActions {
    var startTrafficTick: () -> Void = {}
    var stopTrafficTick: () -> Void = {}
    var refreshProxy: () async -> Void = {}
    var autoRunIfNeeded: () async -> Void = {}
}

/// Zero-size lifecycle leaf (v0.2.193, J7): owns the TrafficStore
/// tick start/stop, the tab gates, the mode-change refresh and the
/// auto-run toggle that used to live in ContentView's .task /
/// .onChange — those are the only TrafficStore / ProxyStore
/// touches in the root, and they subscribed the whole tab
/// container to the 1 s tick. Mounted in .background, so it
/// appears with the root and its .onAppear fills the channel
/// before the root's launch .task reaches the tick start (several
/// awaits in). Start/stop timing is unchanged: the leaf mounts
/// with the root, and the scenePhase / selectedTab onChanges
/// fire exactly as they did on the root.
private struct ContentTickLifecycleView: View {
    @EnvironmentObject private var trafficStore: TrafficStore
    @EnvironmentObject private var proxyStore: ProxyStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var profileStore: ProfileStore
    @EnvironmentObject private var ruleStore: RuleStore
    @EnvironmentObject private var connectionStore: ConnectionStore
    @EnvironmentObject private var logStore: LogStore
    @EnvironmentObject private var eventStore: EventStore
    @EnvironmentObject private var client: ConcordClient
    @Environment(\.scenePhase) private var scenePhase

    let actions: ContentLifecycleActions
    let selectedTab: AppTab

    var body: some View {
        Color.clear
            .onAppear {
                actions.startTrafficTick = { trafficStore.start() }
                actions.stopTrafficTick = { trafficStore.stop() }
                actions.refreshProxy = { await proxyStore.refresh() }
                actions.autoRunIfNeeded = {
                    if settingsStore.autoRun, profileStore.activeProfile != nil, !proxyStore.isRunning {
                        await proxyStore.toggle()
                    }
                }
            }
            .onChange(of: client.mode) { _, _ in
                Task {
                    await proxyStore.refresh()
                    await ruleStore.refresh()
                    await connectionStore.refresh()
                    await logStore.refresh()
                }
            }
            // T1: stop the TrafficStore 1 s timer when the app goes to
            // the background, restart it on foreground. start() is
            // idempotent (it stops first) and re-fires one immediate
            // refresh / probe / memory read.
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    trafficStore.start()
                    // v0.2.102 (MuYu parity): the app runs its own core
                    // from launch while the tunnel is off, so the
                    // Dashboard DNS count and the DNS sheet have live
                    // records with the VPN off (MuYu's startCore at
                    // bootstrap). Best-effort and never blocking: the
                    // call is a no-op when the core is already running
                    // the same config, and it throws (swallowed) when
                    // the tunnel is up, when there is no config, or
                    // when the boot fails — every caller reboots on
                    // demand through ensureStarted anyway. Also fires
                    // on every foreground return, which restarts the
                    // core after a backgrounded idle shutdown.
                    TunnelManager.shared.isAppForeground = true
                    Task { try? await AppCore.shared.ensureStarted() }
                case .background:
                    trafficStore.stop()
                    // v0.2.102: the app is backgrounded — the in-app
                    // core's 5-minute idle shutdown (TunnelManager
                    // poller) applies again from here.
                    TunnelManager.shared.isAppForeground = false
                    // v0.2.86 item 4: upstream only shows a script
                    // notification while resumed — a banner showing
                    // when the app backgrounds is discarded, not kept
                    // for the return.
                    eventStore.dismissScriptNotification()
                default: break
                }
            }
            // v0.2.82 (stats freeze / Tools lag): pause the
            // TrafficStore 1 s Dashboard tick while the Dashboard tab
            // is not selected — all four tabs stay mounted, so the
            // tick re-rendered the Dashboard every second even on
            // Tools / Profiles. Per-node speeds have their own gate
            // (v0.2.179 F1): they tick only on the Proxies tab, the
            // only reader. The next tick after returning refreshes
            // within 1 s.
            .onChange(of: selectedTab) { _, tab in
                trafficStore.liveTickPaused = tab != .dashboard
                trafficStore.nodeSpeedsPaused = tab != .proxies
                // v0.2.175 (S2/S3): refresh the events feed only when
                // the Dashboard itself appears. The old unconditional
                // refresh ran the snapshot read + 500-event merge
                // inside every 0.3 s switch animation, and the
                // per-second poll below is gone. All four pages stay
                // mounted, so DashboardView's .task/.onAppear fire
                // only once at launch — this onChange is the only true
                // "Dashboard appeared" signal. The banner still picks
                // up on return to the Dashboard; pull-to-refresh and
                // the launch entry task are the other refresh paths.
                if tab == .dashboard {
                    Task { await eventStore.refresh() }
                }
            }
    }
}

struct ContentView: View {
    @EnvironmentObject private var profileStore: ProfileStore
    @EnvironmentObject private var connectionStore: ConnectionStore
    @EnvironmentObject private var logStore: LogStore
    @EnvironmentObject private var eventStore: EventStore
    @EnvironmentObject private var dnsStore: DnsStore
    @EnvironmentObject private var ruleStore: RuleStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var clashProviderStore: ClashProviderStore
    @EnvironmentObject private var client: ConcordClient
    @EnvironmentObject private var themeStore: ThemeStore
    // T-D1 (v0.2.138): the picked app language. The root Group
    // below is re-identified on every language change, so the
    // whole tab container (pages + floating tab bar) remounts
    // and re-renders in the new language — the SwiftUI
    // equivalent of upstream's whole-app rebuild on a locale
    // change (tools.dart: the locale provider rebuilds the app).
    // ContentView's own @State (selectedTab, fade state, stats
    // destination) survives: it lives in this struct, above the
    // re-identified Group. The pages' own @State resets, as it
    // does upstream.
    @EnvironmentObject private var localization: LocalizationManager

    @State private var selectedTab: AppTab = .dashboard
    /// Stable tab identities occupy temporary slots during a non-adjacent
    /// slide. Selection remains the requested destination, never a waypoint.
    @State private var pageOrder = AppTab.allCases.map(\.rawValue)
    @State private var pagePosition: CGFloat = 0
    /// v0.2.193 (J7): the lifecycle action channel — the tick
    /// start/stop and auto-run closures the
    /// ContentTickLifecycleView leaf fills in .onAppear. A class,
    /// not a struct: the root's launch .task captures this
    /// reference at body-evaluation time and reads the closures
    /// through the same object when it reaches them, after its
    /// earlier awaits (a struct channel would freeze the empty
    /// defaults — the .task closure captures the struct value,
    /// not the later fill).
    @State private var lifecycleActions = ContentLifecycleActions()
    /// v0.2.167 (B): the shared push depth (NavDepthStore) — the
    /// tab bar hides while the selected tab has a pushed page.
    @ObservedObject private var navDepthStore = NavDepthStore.shared
    /// Sequential fade state (v0.2.136, re-do of v0.2.128): the
    /// fade is two 0.15 s steps — current page out, switch with no
    /// animation, new page in — so the two pages are never visible
    /// at once (a cross-fade shows both mid-transition: the double
    /// exposure). fadeToken supersedes a stale fade when the user
    /// taps a second tab mid-transition.
    @State private var fadeOpacity = 1.0
    @State private var fadeToken = 0
    /// The Dashboard stat-cell destination (v0.2.111): owned here,
    /// not in DashboardView — the .dns destination renders as a
    /// custom overlay at this root (above the floating tab bar),
    /// so the state has to live above the tab bar. Passed down to
    /// DashboardView as a binding; .live / .recent still use
    /// DashboardView's system .sheet, .dns uses the overlay below.
    @State private var statsDestination: StatsDestination?
    /// Drives the sliding grey pill behind the selected tab in the
    /// floating bar (matchedGeometryEffect): the pill glides to the
    /// tapped tab inside the same 0.3 s ease-out transaction that
    /// slides the page, like FlClash's PageView + dock indicator.
    @Namespace private var tabPillNamespace
    // T1: the TrafficStore 1 s timer had no stop() caller and ran
    // forever, even in the background — waking the app every
    // second to RPC a (usually dead) core.
    @Environment(\.scenePhase) private var scenePhase
    /// The 20-minute subscription auto-update timer (S8): a
    /// Combine cancellable held in @State so it lives as long as
    /// the root view and is cancelled with it.
    @State private var profileUpdateTimer: AnyCancellable?
    @AppStorage("ConcordiOS.geoAutoUpdate") private var geoAutoUpdate = true
    @AppStorage("ConcordiOS.geoAutoUpdateHours") private var geoAutoUpdateHours = 24.0
    /// Tab animation (upstream home.dart tabAnimation: slide/fade).
    /// Slide is the default 0.3 s ease-out PageView; fade is a
    /// SEQUENTIAL fade (0.15 s out, switch, 0.15 s in — v0.2.136,
    /// re-do of v0.2.128), never a cross-fade: fading both pages
    /// at once shows both mid-transition (the double exposure).
    /// The picker lives in ThemePickerView and writes
    /// themeStore.tabAnimation — read it directly here. (An
    /// earlier @AppStorage bool in this spot was never written by
    /// anything, so the fade setting did nothing; v0.2.54 wires it
    /// to the theme store.) The fade duration/curve are upstream
    /// prism_ui values and unverifiable from these checkouts, so
    /// fade reuses the 0.3 s slide duration.
    private var tabAnimationFade: Bool { themeStore.tabAnimation == .fade }
    /// v0.2.167 (B): true while the selected tab has a pushed
    /// page (upstream pushed pages cover the dock entirely).
    private var isTabBarHidden: Bool { navDepthStore.isPushed(tab: selectedTab.rawValue) }

    var body: some View {
        Group {
            if themeStore.navBarStyle == .docked {
                // Docked: the same sliding/fading page container as
                // floating (upstream home.dart always slides via the
                // same PageView regardless of bar style — a TabView
                // here was an instant jump with no transition). The
                // bar below is a plain system-style bar instead of
                // the floating capsule.
                slidingTabView
                    .tint(themeStore.accentColor)
                    .safeAreaInset(edge: .bottom) {
                        // v0.2.167 (B): no docked bar over a pushed
                        // page — same rule as the floating bar below.
                        if !isTabBarHidden {
                            dockedTabBar
                        }
                    }
            } else {
                // Floating capsule bar (default, reference bottom bar).
                // FlClash home.dart: a PageView (300 ms ease-out slide,
                // pages kept alive) — NOT a TabView, whose switch is an
                // instant jump with no transition and no shared pill.
                // v0.2.108: the bar FLOATS over the page (overlay),
                // it does not reserve a safeAreaInset strip. The
                // inset made the bottom a dead zone page content
                // could never enter, so the bar completely covered
                // whatever was below it (v0.2.107: the Dashboard's
                // bottom card hid behind the bar, while MuYu IMG_1281
                // shows it peeking out below the bar). As an overlay
                // the pages run full-height underneath and the content
                // scrolls under the bar and peeks out below it, like
                // MuYu.
                // v0.2.109: geometry follows upstream FlClash
                // v0.9.5-rs.1 NavigationDock (prism_ui, pinned
                // 8f5fc22 — MuYu pins 6c47901 with identical
                // numbers): pill 62pt (_barHeight), side margins
                // 21pt (_edgeMargin), bottom margin max(21, system
                // bottom padding) (_bottomMarginOf). The v0.2.108
                // overlay double-counted the bottom safe area: the
                // root GeometryReader is already safe-area-bounded
                // (its bottom sits at the safe area) and the overlay
                // added safeAreaInsets.bottom + 4 on top, so the bar
                // floated 72pt above the screen bottom instead of 34
                // (IMG_1294 measured: bar 711–772pt on an 844pt
                // screen) — and the bar top at 711 left the Tools
                // last card 4pt behind the bar. v0.2.109 "fixed"
                // it by putting .ignoresSafeArea(edges: .bottom)
                // on the GeometryReader — but that zeroes the
                // safe-area insets the reader reports, so
                // geo.safeAreaInsets.bottom became 0 and the
                // padding came out max(21, 0) = 21, leaving the
                // bar 13pt too low (v0.2.111 audit: bar bottom
                // 823, top 761 on an 844pt screen). v0.2.111
                // tried to fix it by keeping the reader
                // safe-area-aware (real 34) and ignoring the
                // bottom safe area on slidingTabView instead —
                // but that assumed the overlay aligns to the
                // SCREEN bottom. It does not: the overlay
                // aligns to the GeometryReader's bottom, the
                // safe-area boundary (810 on an 844pt notched
                // phone), so the padding max(21, 34) = 34
                // counted the safe area a second time and the
                // bar floated 34pt too high (IMG_1298 measured
                // v0.2.111: bar 714–775pt, bottom margin 68).
                // v0.2.112: the overlay bottom is already
                // safeArea above the screen bottom, so the
                // padding only needs the remainder of
                // upstream's max(21, safeArea) margin:
                // max(0, 21 - safeArea). Notched (34): padding
                // 0, bar bottom 810, margin 34, bar top 748 —
                // matches the reference (IMG_1299, icons centre
                // 772). Non-notched (0): padding 21, bar bottom
                // 823, margin 21. The version watermark
                // above the bar is gone (v0.2.109, user request):
                // the version shows only in Tools → About. Pages
                // carry tabBarClearance (95pt) bottom padding, so
                // the last card clears the bar at max scroll with
                // a 33pt gap.
                GeometryReader { geo in
                    slidingTabView
                        // v0.2.111: the bottom safe area is ignored
                        // HERE, on the page container — NOT on this
                        // GeometryReader (see the comment above),
                        // so the page content runs under the bar.
                        // NOTE: that does NOT move the overlay —
                        // it still aligns to this GeometryReader's
                        // bottom (the safe-area boundary, 810 on a
                        // notched 844pt screen), so the padding
                        // below is only the remainder of the
                        // upstream margin (see below).
                        .ignoresSafeArea(edges: .bottom)
                        .toolbar(.hidden, for: .tabBar)
                        .tint(themeStore.accentColor)
                        .overlay(alignment: .bottom) {
                            // v0.2.167 (B): the bar hides on pushed
                            // pages — it is a root overlay, so it
                            // would otherwise float over every
                            // pushed page, under the docked search
                            // pill (user: 底栏的位置不是搜索框的位置吗).
                            if !isTabBarHidden {
                                floatingTabBar
                                    .padding(.horizontal, CGFloat(ReferenceDockGeometry.edgeMargin))
                                    // Upstream NavigationDock._bottomMarginOf:
                                // max(_edgeMargin = 21, system bottom
                                // padding), measured from the SCREEN
                                // bottom. The overlay already sits
                                // safeAreaInsets.bottom above the
                                // screen bottom (the reader is
                                // safe-area-bounded), so this padding
                                // is only the remainder:
                                // max(21, safeArea) - safeArea =
                                // max(0, 21 - safeArea). Notched
                                // (34): 0, bar bottom 810, margin 34.
                                .padding(.bottom, CGFloat(ReferenceDockGeometry.bottomPadding(safeArea: Double(geo.safeAreaInsets.bottom))))
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                }
            }
        }
        // v0.2.167 (B): animate the tab bar sliding away / back
        // on push / pop (both the floating overlay above and the
        // docked safeAreaInset below).
        .animation(.easeOut(duration: 0.25), value: isTabBarHidden)
        // T-D1 (v0.2.138): remount the tab container on a language
        // change — see the localization property above.
        .id(localization.language)
        .onChange(of: themeStore.tabAnimation) { _, _ in
            fadeToken += 1
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                fadeOpacity = 1
                pageOrder = AppTab.allCases.map(\.rawValue)
                pagePosition = CGFloat(selectedTab.rawValue)
            }
        }
        .preferredColorScheme(themeStore.colorScheme)
        // v0.2.228 (white-strip root fix): the opaque nav-bar
        // background for EVERY bar in the app — applied once at
        // launch and again whenever the theme inputs change
        // (accent / appearance / pureBlack / system colour
        // scheme). Per-page .toolbarBackground alone leaves the
        // bar translucent at rest, which renders white over the
        // white window; only Proxies had the opaque treatment
        // before, and only while its page was mounted. One
        // modifier, not five calls: the body chain is long enough
        // that five separate onAppear/onChange calls tripped the
        // type-checker (ContentView:551, first 228 CI run).
        .applyOpaqueNavBarBackground()
        .environment(\.dynamicTypeSize, themeStore.dynamicTypeSize ?? .large)
        // v0.2.193 (J7): the tick / tab-gate / auto-run lifecycle
        // lives in this zero-size leaf, which observes
        // TrafficStore / ProxyStore itself — the root no longer
        // subscribes to either store. Mounted in .background, so
        // it appears with the root and fills the channel before
        // the launch .task below reaches the tick start.
        .background { ContentTickLifecycleView(actions: lifecycleActions, selectedTab: selectedTab) }
        .task {
            // v0.2.174 (D4): launch heartbeat — the view appeared.
            LaunchHeartbeat.mark("content-view-appeared")
            // S2 (config B2): make sure the shared files the
            // extension reads (dns.json / sniffer.json /
            // general.json / tunnel.json / mitm.json) exist before
            // anything boots the core — a fresh install without
            // them makes the core run its own defaults (DNS
            // disabled) instead of the UI's. Only missing files
            // are written; existing ones are never overwritten.
            // v0.2.169: file writes on a background Task (see
            // TunnelManager.startTunnel). A fresh store is created
            // inside the detached Task so nothing non-Sendable
            // crosses the boundary; at launch no in-memory change
            // can exist yet, so the persisted values are current.
            await Task.detached { SettingsStore().ensureSharedFilesExist() }.value
            // Load the first snapshot for every page once, like FlClash
            // does when the home page mounts.
            await lifecycleActions.refreshProxy()
            await ruleStore.refresh()
            await connectionStore.refresh()
            await logStore.refresh()
            lifecycleActions.startTrafficTick()
            // Sync the subscription-download flags into ProfileStore
            // (they live in SettingsStore's saved blob).
            profileStore.checkCertificate = settingsStore.checkCertificate
            profileStore.autoCloseConnections = settingsStore.autoCloseConnections
            // S8: the global auto-update switch for
            // updateDueProfiles(), synced the same way.
            profileStore.globalAutoUpdateEnabled = settingsStore.autoUpdateProfiles
            // "自动更新订阅" is a real switch now: update only the
            // URL profiles that are actually due (global switch +
            // per-profile switch + interval), not every profile on
            // every launch (S8: updateAll() updated all of them).
            if settingsStore.autoUpdateProfiles {
                await profileStore.updateDueProfiles()
            }
            // S8: 20-minute timer (FlClash auto-update scheduler):
            // re-check due profiles while the app stays open.
            // updateDueProfiles() itself refuses to do anything
            // while the global switch is off, so no extra gating
            // is needed here.
            profileUpdateTimer = Timer.publish(every: 1200, on: .main, in: .common)
                .autoconnect()
                .sink { _ in
                    Task {
                        await profileStore.updateDueProfiles()
                        // v0.2.157: same timer drives the provider
                        // auto-update; updateDueProviders self-gates
                        // on the geo switch, like updateDueProfiles
                        // self-gates on the profile switch.
                        let changed = await clashProviderStore.updateDueProviders()
                        for id in changed {
                            await profileStore.reapplyActiveForRuleProviderRecord(id: id, label: clashProviderStore.provider(id: id)?.label ?? "")
                        }
                    }
                }
            // Geo auto-update (ResourcesView setting): refresh the
            // three Geo databases when the interval has elapsed.
            if geoAutoUpdate {
                let last = UserDefaults.standard.double(forKey: "ConcordiOS.geoLastUpdate")
                if last == 0 || Date().timeIntervalSince1970 - last > geoAutoUpdateHours * 3600 {
                    // Audit B9: stamp the update time only when all
                    // three kinds actually succeeded. geoUpdate
                    // reports through lastError (nil on success, set
                    // on failure — e.g. VPN off -> notRunning), so a
                    // failed kind must not stamp the time, or the
                    // 24 h interval would suppress the retry.
                    var geoAllSucceeded = true
                    for kind in ["MMDB", "ASN", "GEOSITE"] {
                        await ruleStore.geoUpdate(kind: kind)
                        if ruleStore.lastError != nil { geoAllSucceeded = false }
                    }
                    if geoAllSucceeded {
                        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "ConcordiOS.geoLastUpdate")
                    }
                }
            }
            // Auto-run: start the VPN on launch when the user asked
            // for it and a profile is ready.
            await lifecycleActions.autoRunIfNeeded()
            // v0.2.157: scheduled ClashProvider auto-update
            // (upstream resources.dart autoUpdate — same launch +
            // 20-minute timer as profiles, gated on the geo
            // auto-update switch + interval inside
            // updateDueProviders). Changed records re-apply the
            // active profile when it references them (a no-op
            // otherwise); failures surface in
            // clashProviderStore.lastAutoUpdateError, shown on the
            // Providers page. It runs AFTER the auto-run toggle
            // (behaviour-audit B2): upstream fires autoUpdate
            // unawaited after startCore, so it can never delay
            // startup — awaiting serial provider downloads (up to
            // 30 s each) before the toggle delayed VPN auto-start
            // by up to 30 s × N due providers. (The profile
            // update above is still awaited before the toggle —
            // pre-existing S8 behaviour, not changed here.)
            if geoAutoUpdate {
                let changed = await clashProviderStore.updateDueProviders()
                for id in changed {
                    await profileStore.reapplyActiveForRuleProviderRecord(id: id, label: clashProviderStore.provider(id: id)?.label ?? "")
                }
            }
            // v0.2.174 (D4): launch prepare finished.
            LaunchHeartbeat.mark("prepare-done")
        }
        // v0.2.193 (J7): the client.mode / scenePhase /
        // selectedTab onChanges live in ContentTickLifecycleView
        // now — they are the only TrafficStore / ProxyStore
        // touches in this root, and they subscribed the whole
        // tab container to the 1 s tick.
        // v0.2.111 (DNS freeze, TOCTOU): while the DNS sheet is
        // open, DnsStore defers background publishes — a publish
        // landing mid-presentation is a freeze suspect. The flag
        // is checked at publish time inside refresh(), so even a
        // refresh already in flight when the user taps defers.
        // Closing the sheet applies the newest deferred result.
        .onChange(of: statsDestination) { _, destination in
            dnsStore.setPublishSuspended(destination == .dns)
        }
        // NOTE (audit A1): a node picked while the VPN was off is
        // applied on the tunnel-connected edge by ProxyStore's own
        // tunnel-status subscription (applyPendingSelectionsOnConnect,
        // with a bounded retry) — there is deliberately NO second
        // trigger here. An earlier .onChange(of: isRunning) trigger
        // fired the same refresh on the .connecting edge too, racing
        // the subscription's own refresh.
        .onChange(of: settingsStore.autoUpdateProfiles) { _, enabled in
            // S8: keep the due-update gate in sync when the user
            // flips the switch in Settings while the app runs.
            profileStore.globalAutoUpdateEnabled = enabled
        }
        // v0.2.175 (S3): the per-second events poll is gone — the
        // two .onReceive handlers that used to live here ran
        // refresh() on every TrafficStore publish (up to 3–4×/s
        // with traffic flowing), each doing a snapshot read +
        // 500-event merge on the main actor. EventStore.refresh()
        // still detects new `scriptNotification` entries and raises
        // the banner; it now runs once when the Dashboard appears
        // (onChange of selectedTab above), on pull-to-refresh, and
        // on the launch entry task. The banner host lives in
        // ScriptNotificationBanner.swift.
        // v0.2.86 item 4: the banner mount point — exactly one
        // overlay at the ContentView root, above the sliding tab
        // container; the banner UI itself lives in
        // ScriptNotificationBanner.swift, NOT here.
        .overlay(alignment: .top) {
            ScriptNotificationBannerHost()
        }
        // v0.2.111 (DNS freeze) / v0.2.113 (Connections freeze):
        // the stats destinations as custom overlay bottom sheets
        // at the root — attached after the tab bar in Z-order, so
        // they render ABOVE the floating tab bar exactly like the
        // system sheets did. Same content (DnsQueriesView mode
        // .sheet / ConnectionsView sheetChrome), same 28pt corners,
        // same detents (0.5625 / 0.9), same dim, drag-down-to-
        // dismiss, tap-dim-to-dismiss, ✕ dismiss. UNTESTED
        // HYPOTHESIS: the system .sheet presentation path is a
        // freeze suspect on iOS 17.6.1 — this bypasses it. DNS is
        // CONFIRMED fixed on-device (user 2026-11-25: "DNS查询现在
        // 不卡死了"); .live / .recent are not proven until they
        // hold on-device.
        // v0.2.124 (服务状态 freeze): the services card joins
        // them. The 123 diagnostic proved the sheet appeared and
        // the probe was skipped, and a static trace proves the
        // SwiftUI body cannot loop (it writes no state), so the
        // spin is in the UIKit sheet layout layer — the same fix
        // that already cured the identical DNS / .live / .recent
        // freezes. ServiceStatusSheet is unchanged inside.
        .overlay {
            if statsDestination == .services {
                ServiceStatusSheetOverlay(onDismiss: { statsDestination = nil })
            } else if let destination = statsDestination,
                      destination == .live || destination == .recent || destination == .dns {
                // The DNS stat opens the Requests page on its DNS segment
                // (upstream has no standalone DNS page — v0.2.146).
                ConnectionsSheetOverlay(
                    feed: destination == .live ? .live : .recent,
                    segment: destination == .dns ? .dns : nil,
                    onDismiss: { statsDestination = nil }
                )
                .id(destination)
            }
        }
        .animation(.easeOut(duration: 0.3), value: statsDestination != nil)
    }

    /// The four tabs (shared by the floating and docked bar styles).
    @ViewBuilder
    private func pageView(for tab: AppTab) -> some View {
        switch tab {
        case .dashboard:
            DashboardView(onSelectTab: { selectTab($0) }, statsDestination: $statsDestination)
        case .proxies:
            ProxiesView()
        case .profiles:
            ProfilesView()
        case .tools:
            ToolsView()
        }
    }

    /// Floating-style page container: FlClash's PageView in SwiftUI.
    /// All four pages are mounted once and kept alive (FlClash
    /// KeepScope), so switching never rebuilds a page; the selected
    /// page slides in with a 0.3 s ease-out (FlClash kTabScrollDuration
    /// = 300 ms, Curves.easeOut), and off-screen pages are disabled
    /// (FlClash TickerMode / ExcludeFocus on inactive pages). With
    /// the fade animation on, the pages stack and fade SEQUENTIALLY
    /// (out, switch, in — see selectTab), never cross-fading
    /// (upstream tabAnimation == fade).
    private var slidingTabView: some View {
        GeometryReader { geo in
            // One structural page tree in both modes. Switching slide/fade
            // changes values, not parent identity, so local navigation and
            // per-page tasks are not torn down by that setting alone.
            ZStack(alignment: .topLeading) {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    pageView(for: tab)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .offset(x: tabAnimationFade ? 0 : (CGFloat(pageOrder.firstIndex(of: tab.rawValue) ?? tab.rawValue) - pagePosition) * geo.size.width)
                        // No opaque per-page background after opacity: the
                        // container below already paints the status-bar strip.
                        .opacity(tabAnimationFade ? (selectedTab == tab ? fadeOpacity : 0) : 1)
                        .disabled(selectedTab != tab)
                        .allowsHitTesting(selectedTab == tab)
                        .accessibilityHidden(selectedTab != tab)
                }
            }
        }
        .clipped()
        // Root backdrop (v0.2.56): every tab page is a NavigationStack
        // that paints ConcordTheme.pageBackground only on its inner
        // content (inside the safe area), so nothing painted the
        // status-bar strip — the UIWindow default (white in light
        // mode) showed through as a white band on every page
        // (IMG_1178). Painting the same theme-aware page colour
        // edge-to-edge behind the whole tab container removes the
        // strip on all four tabs and on every pushed page (they all
        // sit inside this container), and it always matches the
        // pages exactly — systemGroupedBackground in light/dark,
        // black in pure-black dark mode — so there is no seam.
        .background(ConcordTheme.pageBackground.ignoresSafeArea())
    }

    /// Commit only the requested tab. Non-adjacent slides temporarily put the
    /// source beside the destination, as PageView does, without selecting the
    /// intervening page or firing its tab lifecycle. Every deferred action is
    /// token-bound so quick repeated taps cannot land on an old destination.
    private func selectTab(_ tab: AppTab) {
        guard tab != selectedTab || fadeOpacity < 1 else { return }
        fadeToken += 1
        let token = fadeToken
        if tabAnimationFade {
            withAnimation(.easeInOut(duration: 0.15)) { fadeOpacity = 0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                guard token == self.fadeToken, self.tabAnimationFade else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    self.selectedTab = tab
                    self.pageOrder = AppTab.allCases.map(\.rawValue)
                    self.pagePosition = CGFloat(tab.rawValue)
                }
                withAnimation(.easeInOut(duration: 0.15)) { self.fadeOpacity = 1 }
            }
            return
        }
        let plan = ReferenceTabSlide.plan(from: selectedTab.rawValue, to: tab.rawValue, count: AppTab.allCases.count)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            fadeOpacity = 1
            pageOrder = plan.order
            pagePosition = CGFloat(plan.start)
        }
        // The indicator travels directly to the requested tab. Page placement
        // is independent, so it no longer hops through a third tab first.
        selectedTab = tab
        DispatchQueue.main.async {
            guard token == self.fadeToken, !self.tabAnimationFade, self.selectedTab == tab else { return }
            withAnimation(.easeOut(duration: 0.3)) { self.pagePosition = CGFloat(plan.target) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) {
                guard token == self.fadeToken, !self.tabAnimationFade, self.selectedTab == tab else { return }
                var settled = Transaction()
                settled.disablesAnimations = true
                withTransaction(settled) {
                    self.pageOrder = AppTab.allCases.map(\.rawValue)
                    self.pagePosition = CGFloat(tab.rawValue)
                }
            }
        }
    }

    /// A tap on a bar item: switch tabs, or — when the tab is already
    /// selected — scroll it to the top. Upstream ToolsView listens
    /// for the Tools page being re-selected and jumps its scroll
    /// controller to 0 (tools.dart:41-48); only the Tools listener
    /// was verified upstream, so only Tools re-taps scroll.
    private func tapTab(_ tab: AppTab) {
        UpstreamHaptics.tap()
        if tab == selectedTab {
            // A re-tap also cancels an in-flight fade/queued slide; stale
            // completions must not override this newest user intent.
            fadeToken += 1
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                fadeOpacity = 1
                pageOrder = AppTab.allCases.map(\.rawValue)
                pagePosition = CGFloat(tab.rawValue)
            }
            if tab == .tools {
                NotificationCenter.default.post(name: .toolsScrollToTop, object: nil)
            }
            return
        }
        selectTab(tab)
    }

    /// Docked system-style bar (FlClash 导航栏样式 -> 停靠）: plain
    /// icons + labels on the system background with a top hairline,
    /// driving the same sliding container as the floating bar.
    private var dockedTabBar: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button { tapTab(tab) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 20, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 8, weight: .semibold))
                    }
                    // v0.2.203 (dock bounce): same 16% icon magnify
                    // as the floating bar (upstream _lensMagnify).
                    .scaleEffect(selectedTab == tab ? 1.16 : 1.0)
                    .animation(.spring(response: 0.3, dampingFraction: 0.5), value: selectedTab)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        // v0.2.216 P1-15: the docked bar gets the
                        // same selected-indicator pill as the
                        // floating bar, on the SAME
                        // matchedGeometryEffect id ("tabPill", in
                        // tabPillNamespace) — only one bar is ever
                        // mounted (the if/else on navBarStyle above),
                        // so the id never collides, and the pill
                        // glides to the newly selected tab with the
                        // floating bar's spring. The background sits
                        // AFTER the scale, so the pill itself does
                        // not grow with the 1.16 magnify (same as
                        // the floating bar).
                        if selectedTab == tab {
                            RoundedRectangle(cornerRadius: 16)
                                .fill(ConcordTheme.tabSelectedFill)
                                .matchedGeometryEffect(id: "tabPill", in: tabPillNamespace)
                                .animation(.spring(response: 0.4, dampingFraction: 0.5, blendDuration: 0), value: selectedTab)
                        }
                    }
                    .foregroundStyle(selectedTab == tab ? ConcordTheme.accent : ConcordTheme.tabUnselected)
                }
                .buttonStyle(UpstreamSwellButtonStyle())
            }
        }
        .padding(.vertical, 2)
        .background(Color(.systemBackground))
        .overlay(Divider(), alignment: .top)
    }

    /// Reference: 62pt high, 4pt lens inset, 21pt screen-edge margin,
    /// max 360pt for four destinations. The neutral lens is wider than its
    /// hit cell; neither labels nor the page root pulse during a switch.
    private var floatingTabBar: some View {
        ReferenceNavigationDock(selection: selectedTab, onSelect: tapTab)
            .frame(maxWidth: CGFloat(ReferenceDockGeometry.maximumWidth))
    }
}

/// Rendering state lives in the dock, not in the page/timer root. A resting
/// destination is not permanently enlarged; only a press/drag lifts its lens.
private struct ReferenceNavigationDock: View {
    let selection: AppTab
    let onSelect: (AppTab) -> Void
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 10
    @State private var lensPosition: Double
    @State private var dragging = false
    @State private var dragState = ReferenceDockDrag()
    @GestureState private var dragGestureActive = false

    init(selection: AppTab, onSelect: @escaping (AppTab) -> Void) {
        self.selection = selection
        self.onSelect = onSelect
        _lensPosition = State(initialValue: Double(selection.rawValue))
    }
    private var barHeight: CGFloat { CGFloat(ReferenceDockGeometry.height) + max(0, labelSize - 10) }
    private var surface: Color {
        ThemeStore.shared.isDark ? ConcordTheme.cardBackground : Color(red: 251.0 / 255, green: 246.0 / 255, blue: 247.0 / 255)
    }
    private var labelWidths: [Double] {
        let font = UIFont.systemFont(ofSize: labelSize, weight: .medium)
        return AppTab.allCases.map { Double(($0.title as NSString).size(withAttributes: [.font: font]).width) }
    }
    var body: some View {
        GeometryReader { geometry in
            let slots = ReferenceDockGeometry.layout(width: Double(geometry.size.width), labelWidths: labelWidths)
            let lens = ReferenceDockGeometry.lens(at: lensPosition, slots: slots)
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(ConcordTheme.tabSelectedFill)
                    .frame(width: CGFloat(lens.width) + (dragging ? 16 : 0), height: barHeight - 8 + (dragging ? 16 : 0))
                    .offset(x: CGFloat(lens.center - lens.width / 2) - (dragging ? 8 : 0), y: dragging ? -4 : 4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                ForEach(AppTab.allCases, id: \.self) { tab in
                    let slot = slots[tab.rawValue]
                    Button { onSelect(tab) } label: {
                        VStack(spacing: 1) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 22, weight: .regular))
                                .frame(height: 28)
                            Text(tab.title)
                                .font(.system(size: labelSize, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.9)
                                .frame(height: labelSize * 1.2)
                        }
                        .foregroundStyle(selection == tab ? ConcordTheme.tabSelectedForeground : ConcordTheme.tabUnselected)
                        .scaleEffect(dragging && Int(lensPosition.rounded()) == tab.rawValue ? 1.16 : 1)
                        .frame(width: CGFloat(slot.hitWidth), height: barHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ReferenceDockPressStyle())
                    .offset(x: CGFloat(slot.center - slot.hitWidth / 2), y: 0)
                    .accessibilityLabel(tab.title)
                    .accessibilityAddTraits(selection == tab ? .isSelected : [])
                }
            }
            // Offsets do not enlarge the ZStack's layout bounds. Anchor its
            // intrinsic-width content to the full-width frame's top-left;
            // the default center alignment shifts every tab right by half
            // the unused width and makes the trailing tabs unreachable.
            .frame(width: geometry.size.width, height: barHeight, alignment: .topLeading)
            .contentShape(Capsule())
            .highPriorityGesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .local)
                    .updating($dragGestureActive) { _, active, _ in active = true }
                    .onChanged { value in
                        let follows = dragState.update(dx: Double(value.translation.width),
                                                       dy: Double(value.translation.height),
                                                       y: Double(value.location.y), height: Double(barHeight))
                        withAnimation(.interactiveSpring(response: 0.12, dampingFraction: 0.9)) {
                            dragging = follows
                            lensPosition = follows
                                ? ReferenceDockGeometry.position(x: Double(value.location.x), slots: slots)
                                : Double(selection.rawValue)
                        }
                    }
                    .onEnded { value in
                        let commit = dragState.canCommit(y: Double(value.location.y), height: Double(barHeight))
                        let position = ReferenceDockGeometry.position(x: Double(value.predictedEndLocation.x), slots: slots)
                        let target = commit ? AppTab(rawValue: Int(position.rounded())) ?? selection : selection
                        // Clear before committing; the GestureState reset is
                        // also delivered on normal completion, and must not
                        // undo the new selection or dispatch a second action.
                        dragState = ReferenceDockDrag()
                        withAnimation(.spring(duration: 0.4, bounce: 0.15)) {
                            dragging = false
                            lensPosition = Double(target.rawValue)
                        }
                        if commit { onSelect(target) }
                    }
            )
        }
        .frame(height: barHeight)
        .background(surface, in: Capsule())
        .onChange(of: dragGestureActive) { _, active in
            guard !active else { return }
            // GestureState resets for system cancellation too, unlike
            // onEnded. This path never commits or invokes tab lifecycle.
            dragState = ReferenceDockDrag()
            guard dragging else { return }
            withAnimation(.spring(duration: 0.4, bounce: 0.15)) {
                dragging = false
                lensPosition = Double(selection.rawValue)
            }
        }
        .onChange(of: selection) { _, tab in
            guard !dragging else { return }
            withAnimation(.spring(duration: 0.4, bounce: 0.15)) { lensPosition = Double(tab.rawValue) }
        }
    }
}

private struct ReferenceDockPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 1.08 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// v0.2.113 (Connections freeze): overlay for
/// the .live / .recent / .dns stats destinations — same mechanics, same
/// look (28pt corners, detents 0.5625 / 0.9, dim, drag-down-to-
/// dismiss, tap-dim-to-dismiss, ✕ dismiss, keyboard handling for
/// the floating search bar's TextField). The nested
/// .sheet(item: $detail) inside ConnectionsView (connection
/// detail) stays a system sheet, like the DNS entry detail.
///
/// Drag behaviour (v0.2.114): the gesture
/// lives on the content view's header ONLY — never on the sheet
/// container, which captured every vertical drag and left the list
/// unscrollable on v0.2.113. Drag up on the header grows toward
/// 0.9, drag down follows the finger; on release a far drag
/// (>140pt) dismisses, a short drag down from the tall detent
/// steps back to 0.5625, a clear upward drag (or an upward fling)
/// settles at 0.9 (v0.2.119), otherwise it snaps to the nearest
/// detent. v0.2.119: dragging the LIST up at the top grows the
/// sheet too, via the UIKit pan bridge (SheetListDragPan) — the
/// v0.2.118 simultaneous-gesture mechanism never delivered and
/// is gone.
///
/// Keyboard: the sheet's floating search bar opens the keyboard,
/// which would cover it (the system sheet moved out of the way
/// for free). The bottom strip under the content grows to the
/// keyboard height while it is up, and the sheet auto-expands to
/// the 0.9 detent (restored when the keyboard hides), so the
/// search bar stays visible above the keyboard.
private struct ConnectionsSheetOverlay: View {
    let feed: ConnectionsView.ConnectionFeed
    /// Requests segment to open on (nil = connections); the Dashboard DNS
    /// stat opens the overlay on .dns (upstream has no standalone DNS page).
    let segment: ConnectionsView.RequestsSegment?
    let onDismiss: () -> Void

    /// Current detent, as a fraction of screen height.
    @State private var heightFraction: CGFloat = 0.5625
    /// Live drag offset (downward drags slide the sheet down).
    @State private var dragOffset: CGFloat = 0
    /// Detent the drag started from; captured on the first
    /// onChanged so upward drags grow from the right base.
    @State private var dragStartFraction: CGFloat = 0.5625
    @State private var dragging = false
    /// Keyboard height while the search field is focused, 0 else.
    @State private var keyboardHeight: CGFloat = 0
    /// Whether the keyboard auto-expanded the sheet (restored on
    /// hide); false when the user expanded it themselves.
    @State private var keyboardExpandedSheet = false

    private let minFraction: CGFloat = 0.5625
    private let maxFraction: CGFloat = 0.9

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onDismiss)
                    .transition(.opacity)
                VStack(spacing: 0) {
                    // v0.2.114: the sheet-drag gesture lives on
                    // ConnectionsView's header (via these
                    // callbacks), NOT on this container — a
                    // .gesture here captured every vertical drag
                    // and the list never scrolled.
                    ConnectionsView(initialFeed: feed, initialSegment: segment, sheetChrome: true, onClose: onDismiss,
                                    onSheetDragChanged: { sheetDragChanged($0, screenHeight: geo.size.height) },
                                    onSheetDragEnded: { sheetDragEnded($0, velocity: $1) })
                    // Bottom strip: the home-indicator safe area
                    // normally, the keyboard height while the
                    // search field is focused — the sheet's
                    // background extends to the screen bottom in
                    // both cases, like the system sheet.
                    Color.clear
                        .frame(height: keyboardHeight > 0 ? keyboardHeight : geo.safeAreaInsets.bottom)
                }
                .frame(width: geo.size.width, height: geo.size.height * heightFraction)
                .background(ConcordTheme.pageBackground)
                .clipShape(RoundedRectangle(cornerRadius: 28))
                .offset(y: dragOffset)
                .transition(.move(edge: .bottom))
            }
            .ignoresSafeArea()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            let height = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect)?.height ?? 0
            guard height > 0 else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                keyboardHeight = height
                if heightFraction < maxFraction {
                    keyboardExpandedSheet = true
                    heightFraction = maxFraction
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.easeOut(duration: 0.25)) {
                keyboardHeight = 0
                if keyboardExpandedSheet {
                    keyboardExpandedSheet = false
                    heightFraction = minFraction
                }
            }
        }
    }

    /// Sheet-drag handlers (v0.2.114): driven by the drag gesture
    /// on ConnectionsView's header (see the callbacks passed
    /// above) and, since v0.2.119, by the UIKit pan bridge on the
    /// list (SheetListDragPan) — NOT by a gesture on this
    /// container. Same rules as before: drag up grows toward 0.9,
    /// drag down follows the finger; on release a far drag
    /// (>140pt) dismisses, a short drag down from the tall detent
    /// steps back to 0.5625, a clear upward drag (net translation
    /// <= -20pt) or an upward fling (release velocity <= -200
    /// pt/s) settles at 0.9 — the old nearest-detent snap sent any
    /// upward drag under ~180pt back to the short detent, so
    /// dragging the list up never expanded the sheet — otherwise
    /// it snaps to the nearest detent.
    private func sheetDragChanged(_ translation: CGFloat, screenHeight: CGFloat) {
        if !dragging {
            dragging = true
            dragStartFraction = heightFraction
        }
        if translation < 0 {
            // Drag up: grow toward the 0.9 detent.
            dragOffset = 0
            heightFraction = min(maxFraction, max(minFraction, dragStartFraction - translation / screenHeight))
        } else {
            // Drag down: follow the finger; the detent
            // only changes on release.
            dragOffset = translation
        }
    }

    private func sheetDragEnded(_ translation: CGFloat, velocity: CGFloat = 0) {
        dragging = false
        if translation > 140 {
            // Dragged far down: dismiss (the overlay
            // removal transition continues the slide).
            onDismiss()
        } else if heightFraction >= maxFraction - 0.01, translation > 40 {
            // At the tall detent, a short drag down steps
            // back to the short detent, not a dismiss.
            withAnimation(.easeOut(duration: 0.25)) {
                heightFraction = minFraction
                dragOffset = 0
            }
        } else if translation <= -20 || velocity <= -200 {
            // v0.2.119: a clear upward drag — or an upward fling,
            // even a short one — settles at the tall detent.
            // velocity is pt/s, upward negative; the header
            // passes 0 (DragGesture.Value exposes no public
            // velocity) and relies on the translation branch,
            // the UIKit list bridge passes the real release
            // velocity.
            withAnimation(.easeOut(duration: 0.25)) {
                heightFraction = maxFraction
                dragOffset = 0
            }
        } else {
            // Snap to the nearest detent.
            withAnimation(.easeOut(duration: 0.25)) {
                heightFraction = heightFraction > (minFraction + maxFraction) / 2 ? maxFraction : minFraction
                dragOffset = 0
            }
        }
    }
}

/// v0.2.124 (服务状态 freeze): sibling of
/// ConnectionsSheetOverlay for the services card. The system
/// .sheet presentation froze on 123 — the 123 diagnostic proved
/// the sheet appeared and the probe was skipped, and a static
/// trace proves the SwiftUI body cannot loop (it writes no
/// state; .onAppear writes only UserDefaults; .task returns
/// before any @State write when services is empty), so the spin
/// is in the UIKit sheet layout layer (UISheetPresentationController
/// + fractional detents), which this bypasses — the same fix that
/// already cured the identical DNS / .live / .recent freezes
/// (v0.2.111 / v0.2.113, DNS confirmed on-device, .live / .recent
/// holding). Same content (ServiceStatusSheet), same 28pt corners,
/// same detents (0.5625 / 0.9), same dim, drag-down-to-dismiss,
/// tap-dim-to-dismiss, ✕ dismiss. No keyboard handling: the sheet
/// has no TextField (the nested manage sheet is a separate system
/// sheet, like the DNS entry detail).
private struct ServiceStatusSheetOverlay: View {
    let onDismiss: () -> Void

    /// Current detent, as a fraction of screen height.
    @State private var heightFraction: CGFloat = 0.5625
    /// Live drag offset (downward drags slide the sheet down).
    @State private var dragOffset: CGFloat = 0
    /// Detent the drag started from; captured on the first
    /// onChanged so upward drags grow from the right base.
    @State private var dragStartFraction: CGFloat = 0.5625
    @State private var dragging = false

    private let minFraction: CGFloat = 0.5625
    private let maxFraction: CGFloat = 0.9

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onDismiss)
                    .transition(.opacity)
                VStack(spacing: 0) {
                    ServiceStatusSheet(
                        onClose: onDismiss,
                        onDragChanged: { sheetDragChanged($0, screenHeight: geo.size.height) },
                        onDragEnded: { sheetDragEnded($0, velocity: $1) }
                    )
                    // Bottom strip: the home-indicator safe area —
                    // the sheet's background extends to the screen
                    // bottom, like the system sheet.
                    Color.clear
                        .frame(height: geo.safeAreaInsets.bottom)
                }
                .frame(width: geo.size.width, height: geo.size.height * heightFraction)
                .background(ConcordTheme.pageBackground)
                .clipShape(RoundedRectangle(cornerRadius: 28))
                .offset(y: dragOffset)
                .transition(.move(edge: .bottom))
            }
            .ignoresSafeArea()
        }
    }

    /// Sheet-drag handlers (same rules as
    /// ConnectionsSheetOverlay): driven by the drag gesture on
    /// the sheet's header (via DashboardBottomSheet's callbacks)
    /// — NOT by a gesture on this container. Drag up grows toward
    /// 0.9, drag down follows the finger; on release a far drag
    /// (>140pt) dismisses, a short drag down from the tall detent
    /// steps back to 0.5625, a clear upward drag (net translation
    /// <= -20pt) or an upward fling (release velocity <= -200
    /// pt/s) settles at 0.9, otherwise it snaps to the nearest
    /// detent. The header passes velocity 0 (DragGesture.Value
    /// exposes no public velocity) and relies on the translation
    /// branches.
    private func sheetDragChanged(_ translation: CGFloat, screenHeight: CGFloat) {
        if !dragging {
            dragging = true
            dragStartFraction = heightFraction
        }
        if translation < 0 {
            // Drag up: grow toward the 0.9 detent.
            dragOffset = 0
            heightFraction = min(maxFraction, max(minFraction, dragStartFraction - translation / screenHeight))
        } else {
            // Drag down: follow the finger; the detent
            // only changes on release.
            dragOffset = translation
        }
    }

    private func sheetDragEnded(_ translation: CGFloat, velocity: CGFloat = 0) {
        dragging = false
        if translation > 140 {
            // Dragged far down: dismiss (the overlay
            // removal transition continues the slide).
            onDismiss()
        } else if heightFraction >= maxFraction - 0.01, translation > 40 {
            // At the tall detent, a short drag down steps
            // back to the short detent, not a dismiss.
            withAnimation(.easeOut(duration: 0.25)) {
                heightFraction = minFraction
                dragOffset = 0
            }
        } else if translation <= -20 || velocity <= -200 {
            // A clear upward drag — or an upward fling,
            // even a short one — settles at 0.9.
            withAnimation(.easeOut(duration: 0.25)) {
                heightFraction = maxFraction
                dragOffset = 0
            }
        } else {
            // Snap to the nearest detent.
            withAnimation(.easeOut(duration: 0.25)) {
                heightFraction = heightFraction > (minFraction + maxFraction) / 2 ? maxFraction : minFraction
                dragOffset = 0
            }
        }
    }
}
