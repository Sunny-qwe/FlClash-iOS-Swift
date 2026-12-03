import SwiftUI
import Combine // v0.2.205: Timer.publish / .values for the scroll-aware ticks

/// Scroll offset of the connections list's content (v0.2.244):
/// the LazyVStack's top edge in the ScrollView's own coordinate
/// space. 0 at rest, negative once scrolled down — the Logs
/// page's LogsScrollOffsetKey (v0.2.241), same 8pt follow
/// threshold.
private struct ConnectionsScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Scroll offset of the HTTP segment's list (v0.2.244): same
/// shape as ConnectionsScrollOffsetKey.
private struct HttpScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - Connections (FlClash: RequestsView, lib/views/connection/)
// FlClash's "Requests" page is one page with three segments —
// 连接 / HTTP / DNS — sharing one search box (requests.dart).
// The 连接 segment is a single list, newest first, live + recently
// finished together (the core's event log, rebuilt locally here by
// diffing snapshots — see ConnectionStore.recentConnections). The
// HTTP segment is the all-connections MITM exchange list
// (mitm.query); the DNS segment is the dns.watch list. There is no
// sort control upstream (log order, newest first), but there IS
// per-minute grouping: RecordMinuteList headers each minute's
// records (v0.2.219).

// MARK: - HTTP segment status filter (v0.2.192, C-05)
//
// Upstream HttpRequestStatus (http_requests.dart:167-181): all /
// failed / rewritten. `failed` is MitmExchangeSummaryExt.isFailed
// (http_requests.dart:23-29); `rewritten` is the core's `rewritten`
// flag (core.dart:217) — our MitmExchangeSummary does not carry
// that field, so the observable equivalent is used instead: the
// exchange was answered in place of its server (`answer`) or an
// action acted on it (`actionKinds`).
private enum HttpRequestStatus: String, CaseIterable, Identifiable {
    case all = "全部"
    case failed = "失败"
    case rewritten = "已改写"

    var id: String { rawValue }

    func holds(_ exchange: MitmExchangeSummary) -> Bool {
        switch self {
        case .all:
            return true
        case .failed:
            switch exchange.statusClass ?? "" {
            case "4xx", "5xx", "failed":
                return true
            case "":
                return exchange.status >= 400 || (!(exchange.pending ?? false) && exchange.status == 0)
            default:
                return false
            }
        case .rewritten:
            return exchange.answer != nil || !(exchange.actionKinds?.isEmpty ?? true)
        }
    }
}

struct ConnectionsView: View {
    @EnvironmentObject private var connectionStore: ConnectionStore
    @EnvironmentObject private var client: ConcordClient
    @EnvironmentObject private var proxyStore: ProxyStore
    @EnvironmentObject private var dnsStore: DnsStore
    @EnvironmentObject private var mitmStore: MitmStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var moduleStore: MitmModuleStore
    @Environment(\.dismiss) private var dismiss
    @State private var detail: LiveConnection?
    @State private var detailIsLive = true
    @State private var detailOpensRequests = false
    /// The segment shown (upstream RequestsSegment).
    @State private var segment: RequestsSegment = .connections
    /// The `+` condition editor (upstream
    /// connection_condition_form.dart).
    @State private var showConditionEditor = false
    /// The ⋯ floating pill (v0.2.234, upstream requests.dart
    /// _buildMenuItems rendered as a floating white card, not a
    /// native Menu — video frames 41-46): toggled by the ⋯
    /// button in the toolbar / sheet header, overlaid on
    /// contentStack so it floats under the top bar.
    @State private var showMorePill = false
    /// The DNS-cache-cleared banner (v0.2.234, upstream
    /// _clearDnsCache → dialogs.showBanner): transient top
    /// toast, auto-hidden by token (see DeveloperView's
    /// toastBanner).
    @State private var dnsBannerMessage: String?
    @State private var dnsBannerIsError = false
    @State private var dnsBannerToken = 0
    /// S-P5 (v0.2.249): the restart tip, shown only when a live
    /// re-apply failed while the VPN is running (capture switch /
    /// entries menu / decrypt-or-exclude host) — the same banner
    /// the MITM module switch shows.
    @State private var showRestartTip = false
    @State private var isRestartingVpn = false
    @State private var restartError: String?
    /// Kill-all confirmation (upstream _closeActiveConnections).
    @State private var showKillAllConfirm = false
    /// The HTTP segment's tapped exchange (opens its detail sheet).
    @State private var httpDetail: MitmExchangeSummary?
    /// v0.2.192 (C-05, upstream http_requests.dart:167-181
    /// HttpRequestStatus): the HTTP segment's status filter —
    /// 全部 / 失败 / 已改写. Local only: the core query is
    /// unfiltered, the filter applies to the loaded page.
    @State private var httpStatusFilter: HttpRequestStatus = .all
    /// v0.2.244: whether the connections list follows the newest
    /// (upstream RecordFeed.following). Set from the scroll-offset
    /// reader in connectionList — the Logs page's pattern
    /// (v0.2.241): the list follows while its top edge stays
    /// within 8pt of the ScrollView's top; scrolling further
    /// pauses the feed (ConnectionStore.setFollowing holds new
    /// rows instead of prepending them into the scrolled list).
    @State private var isFollowing = true
    /// v0.2.244: the HTTP segment's own follow state — its list
    /// is a separate ScrollView, so it tracks its own offset.
    /// While false the 1 s tick skips the HTTP re-query (the only
    /// periodic writer of queryResults), so the list stays frozen
    /// under the finger.
    @State private var httpFollowing = true

    /// v0.2.119 (FIX 3): sheet list-drag coordination (MuYu
    /// parity) — same mechanism as DnsQueriesView. v0.2.118
    /// forwarded the drag with a .simultaneousGesture(DragGesture)
    /// on the List, gated on an anchor row's minY (listAtTop) —
    /// that gesture never delivers on a UITableView-backed List,
    /// so the mechanism is removed entirely (anchor,
    /// PreferenceKey, listAtTop, SheetListDragState,
    /// listDragGesture all gone; no dead mechanism left). The
    /// drag now comes from SheetListDragPan: a UIKit
    /// UIPanGestureRecognizer on the underlying UITableView,
    /// attached by the zero-height SheetListDragPan view at the
    /// top of the sheet list below. It latches only on a drag
    /// that starts at the top, forwards translation + release velocity to
    /// onSheetDragChanged/onSheetDragEnded, and recognises
    /// simultaneously with the table view's own pan recognizer —
    /// the list still scrolls a little while the sheet grows,
    /// and pull-to-refresh still works (no .scrollDisabled). It
    /// also works with zero rows, where a scroll-position-driven
    /// approach could never fire. v0.2.163: the page List carries
    /// NO bridge — in page mode the callbacks are nil, and a
    /// zero-height UIKit-backed row inside an insetGrouped List
    /// renders at the default row height inside the section's
    /// white card, leaving the blank card the user circled on
    /// IMG_1412. The bridge lives only in the sheet's LazyVStack,
    /// where zero height is truly zero.

    /// v0.2.66: tab-bar clearance for pushed pages. True only when
    /// pushed from Tools; the Dashboard sheet keeps the default false.
    private let applyTabBarClearance: Bool

    /// v0.2.68: MuYu sheet mode (Dashboard stats sheet). The view
    /// renders its own sheet header (handle + ✕ + title + actions)
    /// and a bottom floating search bar, with no navigation title,
    /// toolbar or top .searchable. False = the pushed Tools page.
    private let sheetChrome: Bool

    /// Dismiss action for sheet mode (v0.2.113): the Connections
    /// sheet is a custom overlay at the ContentView root, not a
    /// system sheet, so @Environment(\.dismiss) does nothing
    /// there — the overlay passes its own close action. Nil
    /// (default) keeps the old dismiss() behaviour.
    let onClose: (() -> Void)?

    /// Sheet-drag callbacks (v0.2.114): same as DnsQueriesView —
    /// the overlay passes these so the drag gesture lives on the
    /// header only, never on the sheet container (which captured
    /// every vertical drag and left the list unscrollable on
    /// v0.2.113). Nil (default) = no sheet-drag gesture.
    /// onSheetDragEnded takes (translation, release velocity
    /// pt/s, upward negative) — see DnsQueriesView.
    let onSheetDragChanged: ((CGFloat) -> Void)?
    let onSheetDragEnded: ((CGFloat, CGFloat) -> Void)?

    /// Where the page was opened from (the dashboard's stat cells
    /// open it directly on live / recent). Upstream has no feeds —
    /// the list is one log — so this only seeds the status filter
    /// on appear: live → 活动， recent → 全部 (the default).
    private let initialFeed: ConnectionFeed?

    /// Opens the page on one feed (the dashboard's stat cells open
    /// it directly on live / recent); nil keeps the default filter.
    /// `initialSegment` opens the page on a Requests segment (the
    /// Dashboard DNS stat opens it on .dns); nil keeps .connections.
    init(initialFeed: ConnectionFeed? = nil, initialSegment: RequestsSegment? = nil, applyTabBarClearance: Bool = false, sheetChrome: Bool = false, onClose: (() -> Void)? = nil, onSheetDragChanged: ((CGFloat) -> Void)? = nil, onSheetDragEnded: ((CGFloat, CGFloat) -> Void)? = nil) {
        self.initialFeed = initialFeed
        self._segment = State(initialValue: initialSegment ?? .connections)
        self.applyTabBarClearance = applyTabBarClearance
        self.sheetChrome = sheetChrome
        self.onClose = onClose
        self.onSheetDragChanged = onSheetDragChanged
        self.onSheetDragEnded = onSheetDragEnded
    }

    /// The two feeds the page used to switch between (kept for the
    /// Dashboard deep-links: ContentView passes one in). Upstream
    /// v0.9.5 has NO live/recent feeds — the connections segment
    /// is a single list (see ConnectionStore.displayedConnections).
    enum ConnectionFeed: String, CaseIterable {
        case live
        case recent
    }

    /// The page's segments (upstream RequestsSegment,
    /// requests.dart:27-50): connections, HTTP (only while MITM
    /// captures), DNS.
    enum RequestsSegment: String, CaseIterable {
        case connections = "连接"
        case http = "HTTP"
        case dns = "DNS"
    }

    /// Whether MITM capture is on (upstream httpCapturing):
    /// the HTTP segment only exists while this is true.
    private var capturing: Bool {
        settingsStore.mitmEnabled && settingsStore.mitmCapture
    }

    /// The segments the bar offers right now.
    private var visibleSegments: [RequestsSegment] {
        capturing ? RequestsSegment.allCases : [.connections, .dns]
    }

    /// Upstream httpCaptureHasNoHost (http_capture.dart:10-12):
    /// no listed host and no enabled module — capture records
    /// nothing. Same computation as MitmView.
    private var httpCaptureNoHosts: Bool {
        guard !moduleStore.modules.contains(where: { $0.enabled }) else { return false }
        let hosts = settingsStore.mitmHostnames.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return hosts.allSatisfy { $0.hasPrefix("-") }
    }

    /// The MuYu sheet header (v0.2.68): drag handle, ✕ circle on
    /// the left, centred "连接" title, and one action per own
    /// cardBackground circle on the right — never a shared capsule.
    /// Disconnect-all (delete-sweep) + ⋯ button on the connections
    /// segment; ⋯ button only elsewhere. The ⋯ opens the floating
    /// white pill (v0.2.234). No refresh button (the video
    /// has none on any of the three sheets).
    private var sheetHeader: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color(.systemGray3))
                .frame(width: 36, height: 5)
                .padding(.top, 10)
            ZStack {
                Text("连接")
                    .font(.headline)
                    .foregroundStyle(Color(.label))
                HStack {
                    // v0.2.113: in the ContentView overlay there is
                    // no system presentation to dismiss, so the
                    // overlay's onClose runs instead of dismiss().
                    Button { if let onClose { onClose() } else { dismiss() } } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color(.label))
                            .frame(width: 36, height: 36)
                            .background(ConcordTheme.cardBackground, in: Circle())
                    }
                    .buttonStyle(UpstreamTintButtonStyle())
                    .accessibilityLabel("关闭")
                    Spacer()
                    HStack(spacing: 8) {
                        if segment == .connections {
                            Button {
                                showKillAllConfirm = true
                            } label: {
                                DeleteSweepIcon(size: 18)
                                    .frame(width: 36, height: 36)
                                    .background(ConcordTheme.cardBackground, in: Circle())
                            }
                            // v0.2.218 P2-5: top-bar IconButtonData —
                            // swell + tint together (was Ink).
                            .buttonStyle(UpstreamSwellTintButtonStyle())
                            .accessibilityLabel("关闭全部活动连接")
                            .disabled(connectionStore.connections.isEmpty)
                        }
                        // v0.2.234: the ⋯ opens the floating white
                        // pill (showMorePill, overlaid on
                        // contentStack), not a native Menu.
                        // v0.2.239 (M2): `ellipsis.vertical`
                        // does not render on iOS 17.6.1 (empty
                        // circle) — a rotated `ellipsis` is the
                        // same vertical ⋮ and renders everywhere.
                        Button {
                            showMorePill.toggle()
                        } label: {
                            Image(systemName: "ellipsis")
                                .rotationEffect(.degrees(90))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color(.label))
                                .frame(width: 36, height: 36)
                                .background(ConcordTheme.cardBackground, in: Circle())
                        }
                        .buttonStyle(UpstreamSwellTintButtonStyle())
                        .accessibilityLabel("更多操作")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 6)
        }
        // v0.2.114: the sheet-drag gesture lives HERE, on the
        // header only. The header is a sibling of the list
        // (contentStack), not an ancestor, so it can never
        // capture a drag that starts on the list — the list
        // scrolls freely. Dragging up here expands the sheet
        // toward the 0.9 detent; dragging down steps back /
        // dismisses (the overlay owns those rules via the
        // callbacks). A tap (<8pt) still reaches the ✕ / action
        // buttons and the feed-switcher menu.
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { if let onSheetDragChanged { onSheetDragChanged($0.translation.height) } }
                // DragGesture.Value exposes no public velocity on
                // this SDK, so the header passes 0; the overlay's
                // snap rule settles a clear upward header drag on
                // translation alone, and the list bridge supplies
                // the real release velocity for list drags.
                .onEnded { if let onSheetDragEnded { onSheetDragEnded($0.translation.height, 0) } }
        )
    }

    /// The row title (upstream TrackerInfoItem, v0.2.219): the
    /// host when known, else the destination ip:port. (The old
    /// hostPort always appended `:port`, so a domain row read
    /// `example.com:443` — upstream and the reference show the
    /// bare domain, the port only on bare-IP rows.)
    private static func rowTitle(_ connection: LiveConnection) -> String {
        if let host = connection.host, !host.isEmpty {
            return host
        }
        return connection.destination
    }

    /// The detail header / summary title (upstream TrackerInfo.title):
    /// the host, else the destination IP, else the destination.
    /// Internal (not private): ConnectionDetailView uses it too.
    static func detailTitle(_ connection: LiveConnection) -> String {
        if let host = connection.host, !host.isEmpty {
            return host
        }
        if let ip = connection.destinationIp, !ip.isEmpty {
            return ip
        }
        return connection.destination
    }

    var body: some View {
        // No NavigationStack here on purpose: this page is pushed
        // from the Tools tab, whose stack provides the navigation bar.
        // (ConnectionDetailView keeps its own stack as a sheet.)
        // v0.2.68: sheet mode draws its own MuYu header + bottom
        // floating search bar; page mode keeps the nav bar.
        Group {
            if sheetChrome {
                ZStack(alignment: .bottom) {
                    VStack(spacing: 0) {
                        sheetHeader
                        contentStack
                    }
                    .background(ConcordTheme.pageBackground)
                    ConnectionFloatingSearchBar(text: $connectionStore.searchText, prompt: "搜索") {
                        searchSubmitted()
                    }
                }
            } else {
                // v0.2.165 (B): the search is a bottom docked pill
                // now, not a top .searchable — the 4pt stays: it
                // matches upstream `_headerTop` (4pt,
                // requests.dart:832), and the old comment's
                // "header sits below the search field" premise was
                // wrong (the search field sat at 91 + 52, under
                // the bar + the large-title band).
                ZStack(alignment: .bottom) {
                    contentStack
                        .padding(.top, 4)
                        .background(ConcordTheme.pageBackground)
                        // v0.2.219: pushed page title is upstream
                        // PageLabel.requests ("请求", requests.dart
                        // Scaffold title) — "连接" is only the
                        // segment name. The MuYu sheet header below
                        // keeps its own title.
                        .upstreamNavBar(title: "请求")
                        .toolbar {
                            pageToolbar
                        }
                    // v0.2.219: prompt is upstream's bare "搜索"
                    // (reference 1000086798; upstream
                    // _buildDockedSearch passes no hintText, so
                    // the field shows the plain search hint).
                    DockedSearchBar(text: $connectionStore.searchText, prompt: "搜索") {
                        searchSubmitted()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, ConcordTheme.dockedSearchBottomMargin)
                }
            }
        }
        .sheet(item: $detail) { connection in
            ConnectionDetailView(connection: connection, isLive: detailIsLive, opensRequests: detailOpensRequests)
                // Upstream showTrackerInfoDetail → showSheet(props:
                // nestedPagedSheetProps) + NestedPagedSheet, [9/16,
                // 0.9], transparent bg (tracker_info_item.dart:27).
                .presentationDetents([.fraction(0.5625), .fraction(0.9)])
                .presentationDragIndicator(.visible)
        }
        // v0.2.234: the condition editor is a centred AlertDialog
        // (upstream connection_condition_form.dart), not a pushed
        // NavigationStack sheet — presented as an overlay so it
        // floats centred over the page with a dimmed backdrop.
        .overlay {
            if showConditionEditor {
                CentredDialog(onDismiss: { showConditionEditor = false }) {
                    RecordConditionDialog(
                        fields: ConnectionCondition.Field.allCases.map {
                            RecordConditionDialogField(id: $0.rawValue, label: Self.conditionFieldLabel($0))
                        },
                        valuesInTitle: { "当前连接里的\($0)" },
                        showsText: { "将筛出 \($0) 条连接" },
                        tipText: "同一字段的条件满足其一即可，不同字段的都要满足。搜索框里也能这样写：host:github.com -app:slack",
                        totalCount: connectionStore.connections.count + connectionStore.recentConnections.count,
                        suggestions: { fieldId, text in
                            guard let field = ConnectionCondition.Field(rawValue: fieldId) else { return [] }
                            return connectionStore.suggestedValues(for: field, matching: text)
                        },
                        matchCount: { fieldId, op, value in
                            guard let field = ConnectionCondition.Field(rawValue: fieldId) else { return 0 }
                            let draft = ConnectionCondition(field: field, value: value, op: op)
                            let total = connectionStore.connections.count + connectionStore.recentConnections.count
                            let held = connectionStore.countMatching(draft)
                            return draft.excludes ? total - held : held
                        },
                        onAdd: { fieldId, op, value in
                            guard let field = ConnectionCondition.Field(rawValue: fieldId) else { return }
                            let draft = ConnectionCondition(field: field, value: value, op: op)
                            if !connectionStore.conditions.contains(draft) {
                                connectionStore.conditions.append(draft)
                            }
                            showConditionEditor = false
                        },
                        onCancel: { showConditionEditor = false }
                    )
                }
            }
        }
        // v0.2.234: the DNS-cache banner (upstream _clearDnsCache →
        // dialogs.showBanner), a transient top toast. The S-P5
        // restart tip shares this overlay (same top slot as the
        // module switch's banner) so the two never overlap.
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                if showRestartTip {
                    LiveApplyRestartBanner(isBusy: isRestartingVpn) {
                        Task { await restartVpn() }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
                if let dnsBannerMessage {
                    HStack(spacing: 8) {
                        Image(systemName: dnsBannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(dnsBannerIsError ? .red : .green)
                        Text(dnsBannerMessage)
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
        }
        .animation(.easeOut(duration: 0.25), value: dnsBannerMessage)
        .sheet(item: $httpDetail) { summary in
            MitmExchangeDetailView(summary: summary)
                .presentationDetents([.fraction(0.5625), .fraction(0.9)])
                .presentationDragIndicator(.visible)
        }
        .alert("关闭全部活动连接", isPresented: $showKillAllConfirm) {
            Button("关闭", role: .destructive) {
                UpstreamHaptics.tap()
                Task { await connectionStore.closeAll() }
            }
            Button("取消", role: .cancel) {
                UpstreamHaptics.tap()
            }
        } message: {
            // Upstream _closeActiveConnections shows the count.
            Text("将关闭全部 \(connectionStore.connections.count) 个活动连接。")
        }
        .alert("重启失败", isPresented: Binding(
            get: { restartError != nil },
            set: { if !$0 { restartError = nil } }
        )) {
            Button("好", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text(restartError ?? "")
        }
        .refreshable {
            switch segment {
            case .connections:
                await connectionStore.refresh()
            case .http:
                mitmStore.queryText = connectionStore.searchText
                await mitmStore.runQuery()
            case .dns:
                await dnsStore.refresh()
            }
        }
        .onAppear {
            // The Dashboard's live stat opens on 活动； recent
            // opens on the default 全部.
            if initialFeed == .live {
                connectionStore.statusFilter = .active
            }
        }
        .onChange(of: segment) { _, newSegment in
            segmentChanged(newSegment)
        }
        .onChange(of: capturing) { _, isCapturing in
            // The HTTP segment vanishes when capture stops.
            if !isCapturing && segment == .http {
                segment = .connections
            }
        }
        .onChange(of: connectionStore.searchText) { _, newText in
            // The search box is shared across segments (upstream
            // AppBarSearchState): the DNS segment filters live as
            // you type; the HTTP segment re-queries on submit and
            // on the 1 s poll below.
            if segment == .dns {
                dnsStore.searchText = newText
            }
        }
        // Live feed (audit B30): poll every 1 s while this page
        // is visible, like FlClash's Requests page — rows appear
        // / disappear and durations tick. The task is cancelled
        // when the page disappears; upstream polls when the core
        // is connected, so the gate is the tunnel running OR the
        // app-side core running (a delay test boots it) — not
        // the tunnel alone.
        .task {
            // v0.2.82 (stats freeze): the appear refresh runs
            // only when a core can actually serve it (tunnel up,
            // app core up, or sample mode) — the live/recent
            // sheets refreshed unconditionally on appear, the one
            // unguarded store call left on the shared stats tap
            // path (DNS got the same gate in the first v0.2.82
            // fix). The 1 s poll below already uses this gate.
            if connectionStore.connections.isEmpty
                && (TunnelManager.shared.isRunning || AppCore.shared.isRunning || client.mode == .sample) {
                await connectionStore.refresh()
            }
            segmentChanged(segment)
            // v0.2.205: scroll-aware tick — the poll used to sleep on
            // Task.sleep, which is not run-loop aware: it fired
            // mid-scroll and published (connection / DNS refresh)
            // straight into a scroll frame. A .default-mode Timer
            // only fires when the run loop is in the default mode,
            // so the tick pauses while scrolling and fires once on
            // release — the same v0.2.193 treatment as the
            // TrafficStore timer. First fire 1 s after creation,
            // as before.
            let tickTimer = Timer.publish(every: 1.0, on: .main, in: .default).autoconnect()
            for await _ in tickTimer.values {
                guard !Task.isCancelled else { break }
                // S-P16 (v0.2.249): foreground gate, like the
                // Dashboard loop (TunnelManager.isAppForeground) —
                // the 1 s poll used to keep refreshing snapshots
                // in the background.
                guard TunnelManager.shared.isAppForeground else { continue }
                guard TunnelManager.shared.isRunning || AppCore.shared.isRunning else { continue }
                await connectionStore.refresh()
                if segment == .dns {
                    await dnsStore.refresh()
                }
                if segment == .http && capturing && !mitmStore.isQuerying
                    && mitmStore.queryNext == nil && httpFollowing {
                    // Upstream polls the HTTP feed every second
                    // too; skip while the user paged deeper, so a
                    // poll never wipes the appended pages.
                    // v0.2.244: also skip while the HTTP list is
                    // scrolled away from the top — the query
                    // replaces the whole page, which would prepend
                    // rows above the viewport and push the visible
                    // rows down under the finger. The next tick
                    // after the user scrolls back re-queries.
                    mitmStore.queryText = connectionStore.searchText
                    await mitmStore.runQuery()
                }
            }
        }
    }

    /// A segment change takes the shared search with it (upstream
    /// _searchShown): the DNS list filters on the text, the HTTP
    /// list re-queries, the connections list re-filters. Leaving a
    /// segment clears its store's copy, so the standalone DNS page
    /// and the MITM search do not inherit this page's text.
    private func segmentChanged(_ newSegment: RequestsSegment) {
        switch newSegment {
        case .connections:
            dnsStore.searchText = ""
            mitmStore.queryText = ""
        case .http:
            dnsStore.searchText = ""
            mitmStore.queryText = connectionStore.searchText
            Task { await mitmStore.runQuery() }
        case .dns:
            mitmStore.queryText = ""
            dnsStore.searchText = connectionStore.searchText
            if TunnelManager.shared.isRunning || AppCore.shared.isRunning || client.mode == .sample {
                Task { await dnsStore.refresh() }
            }
        }
    }

    /// The search was submitted (return key / floating-bar submit):
    /// the HTTP segment re-queries now instead of waiting for the
    /// next poll tick.
    private func searchSubmitted() {
        if segment == .http {
            mitmStore.queryText = connectionStore.searchText
            Task { await mitmStore.runQuery() }
        }
    }

    /// S-P5 (v0.2.249): re-applies live after a capture save (the
    /// ⋯ menu's on/off + entries, and the detail page's
    /// decrypt-or-exclude host below): the extension merges the
    /// fresh mitm.json into config.apply's overlay, so the core
    /// actually starts/stops capturing — the HTTP segment used to
    /// appear immediately (it only reads the local setting) while
    /// the core kept the old capture state. Success and the
    /// VPN-off case stay silent; a failed live apply shows the
    /// restart tip instead of silently doing nothing.
    private func liveApplyAfterSave() async {
        if await LiveApplyAfterSave.apply(client: client) == .needsRestart {
            showRestartTip = true
        }
    }

    /// Restarts the tunnel from the tip; a failure surfaces as an alert.
    private func restartVpn() async {
        isRestartingVpn = true
        defer { isRestartingVpn = false }
        if let error = await LiveApplyAfterSave.restartTunnel() {
            restartError = error
        } else {
            showRestartTip = false
        }
    }

    /// The shared list content (segment bar, filter row, segment
    /// list), used by both the pushed page and the MuYu sheet.
    /// Upstream Requests has no totals card and fails silently
    /// (log only) — no stats card, no red error text, no VPN
    /// button here.
    private var contentStack: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                if client.mode == .sample {
                    HStack {
                        SampleDataBadge()
                        Text("连接为示例数据")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 6)
                }
                // The segment bar (upstream ConnectedButtonBar,
                // requests.dart:746): 连接 / HTTP (only while
                // capturing) / DNS.
                segmentBar
                switch segment {
                case .connections:
                    statusFilterBar
                    activeFilterChips
                    connectionsSegment
                case .http:
                    httpSegment
                case .dns:
                    DnsQueriesView(mode: .segment, onSheetDragChanged: onSheetDragChanged, onSheetDragEnded: onSheetDragEnded)
                }
            }
            // v0.2.234: the ⋯ floating white pill (video frames
            // 41-46) floats top-trailing over the content, under
            // the top bar. The tap catcher covers the content
            // only — the ⋯ button lives in the toolbar / sheet
            // header above this stack, so it stays tappable and
            // toggles the pill closed.
            if showMorePill {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { showMorePill = false }
                // v0.2.240: hug the content — the old
                // maxWidth: .infinity rows stretched the pill to
                // the full screen width (IMG_1630: a full-width
                // white bar). Video frame_46: the pill is a
                // compact card, ~39% of screen width (~152pt for
                // the single 关闭全部活动连接 row), top-right
                // under the bar. fixedSize makes the pill as wide
                // as its widest row; the rows' Spacers still
                // spread the checkmarks inside it.
                morePill
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.top, 8)
                    .padding(.trailing, 16)
            }
        }
    }

    /// The ⋯ floating white pill (v0.2.234, upstream requests.dart
    /// _buildMenuItems): the HTTP-capture rows while MITM is on,
    /// then the segment's single action — 关闭全部活动连接 (red)
    /// on connections, 清除DNS缓存 on DNS. The facet submenus,
    /// 仅 MITM toggle and 清除筛选 are gone (video shows a single
    /// row; clearing still works via the filter chips ×).
    private var morePill: some View {
        VStack(alignment: .leading, spacing: 0) {
            if settingsStore.mitmEnabled {
                Text("HTTP 抓包")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                Button {
                    settingsStore.mitmCapture = true
                    settingsStore.save()
                    showMorePill = false
                    Task { await liveApplyAfterSave() }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("开启")
                            Text("仅保存在内存中")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if settingsStore.mitmCapture {
                            Image(systemName: "checkmark")
                        }
                    }
                    .foregroundStyle(Color(.label))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(UpstreamInkButtonStyle())
                Button {
                    settingsStore.mitmCapture = false
                    settingsStore.save()
                    showMorePill = false
                    Task { await liveApplyAfterSave() }
                } label: {
                    HStack {
                        Text("关闭")
                        Spacer()
                        if !settingsStore.mitmCapture {
                            Image(systemName: "checkmark")
                        }
                    }
                    .foregroundStyle(Color(.label))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(UpstreamInkButtonStyle())
                Menu {
                    ForEach(captureLimitOptions, id: \.self) { value in
                        Button {
                            UpstreamHaptics.tap()
                            settingsStore.mitmCaptureEntries = value
                            settingsStore.save()
                            showMorePill = false
                            Task { await liveApplyAfterSave() }
                        } label: {
                            HStack {
                                Text("\(value) 条")
                                Spacer()
                                if settingsStore.mitmCaptureEntries == value {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    UpstreamPressEffect {
                        HStack {
                            Text("最多记录条数")
                            Spacer()
                            Text("\(settingsStore.mitmCaptureEntries) 条")
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        .foregroundStyle(Color(.label))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                }
                UpstreamDivider(leading: 16, trailing: 16)
                    .padding(.vertical, 4)
            }
            switch segment {
            case .connections:
                Button {
                    showMorePill = false
                    showKillAllConfirm = true
                } label: {
                    Text("关闭全部活动连接")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(UpstreamInkButtonStyle())
                .disabled(connectionStore.connections.isEmpty)
                .opacity(connectionStore.connections.isEmpty ? 0.4 : 1)
            case .dns:
                Button {
                    showMorePill = false
                    Task { await clearDnsCacheWithBanner() }
                } label: {
                    Text("清除DNS缓存")
                        .font(.subheadline)
                        .foregroundStyle(Color(.label))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(UpstreamInkButtonStyle())
            case .http:
                EmptyView()
            }
        }
        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: Color.black.opacity(0.15), radius: 16, x: 0, y: 6)
    }

    /// Clears the DNS cache, then shows upstream's success /
    /// failure banner (requests.dart _clearDnsCache →
    /// dialogs.showBanner).
    private func clearDnsCacheWithBanner() async {
        await dnsStore.clearCache()
        if dnsStore.lastError != nil {
            showDnsBanner(message: "清除DNS缓存失败", isError: true)
        } else {
            showDnsBanner(message: "DNS缓存已清除", isError: false)
        }
    }

    /// Shows the transient top toast; a re-show supersedes the
    /// running hide, so a stale hide can never clear a newer
    /// banner (same token pattern as DeveloperView's toast).
    private func showDnsBanner(message: String, isError: Bool) {
        dnsBannerToken += 1
        let token = dnsBannerToken
        dnsBannerMessage = message
        dnsBannerIsError = isError
        Task {
            try? await Task.sleep(for: .seconds(2))
            guard token == dnsBannerToken else { return }
            dnsBannerMessage = nil
        }
    }

    /// The segment bar (upstream ConnectedButtonBar,
    /// requests.dart:746, whose own definition is not in the
    /// inspected rs.1 checkout — it is only used there; the
    /// pattern is MuYu's DashboardConnectedButton,
    /// card.dart:357-431): M3 connected buttons, 3pt apart, each
    /// a full pill (outer = half the 40pt height) with tight
    /// inner corners (8) at rest; selecting one lerps its radii
    /// to the full pill and its fill from the tone to the accent
    /// over 240 ms easeOutCubic, and each button swells under a
    /// press. Same binding as the old segmented Picker, so the
    /// segment switching (segmentChanged, the HTTP-vanish guard)
    /// is unchanged.
    private var segmentBar: some View {
        GeometryReader { proxy in
            let count = CGFloat(max(visibleSegments.count, 1))
            let buttonWidth = (proxy.size.width - 3 * (count - 1)) / count
            HStack(spacing: 3) {
                ForEach(Array(visibleSegments.enumerated()), id: \.element) { index, item in
                    let selected = segment == item
                    Button { segment = item } label: {
                        Text(item.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(selected ? .white : ConcordTheme.onSurfaceVariant)
                            .frame(maxWidth: .infinity)
                            .frame(height: 47)
                            .background(
                                selected ? ConcordTheme.accent : ConcordTheme.cardBackground,
                                in: segmentShape(selected: selected, index: index, count: visibleSegments.count)
                            )
                    }
                    .buttonStyle(UpstreamSwellButtonStyle(longestSide: max(buttonWidth, 47)))
                    .animation(.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.24), value: selected)
                }
            }
        }
        .frame(height: 47)
        .padding(.horizontal)
        // v0.2.219: upstream _buildHeader is top _headerTop (4,
        // carried by contentStack's .padding(.top, 4)) then a
        // 12pt Column gap to the filter row — so no top padding
        // here and 12 below (was 4/4: top 8, gap 4).
        .padding(.top, 0)
        .padding(.bottom, 12)
    }

    /// Corner radii for one segment of the connected bar: every
    /// segment is a full pill (Android/MuYu: two separate pills
    /// with a gap, each a full capsule). v0.2.232: the inner
    /// corners were 8 (upstream's tight inner corners), but the
    /// Android target is a full pill on every segment, so both
    /// ends are half the 47pt height (23.5).
    private func segmentShape(selected: Bool, index: Int, count: Int) -> UnevenRoundedRectangle {
        let outer: CGFloat = 23.5
        let inner: CGFloat = 23.5
        let leading = selected || index == 0 ? outer : inner
        let trailing = selected || index == count - 1 ? outer : inner
        return UnevenRoundedRectangle(
            topLeadingRadius: leading, bottomLeadingRadius: leading,
            bottomTrailingRadius: trailing, topTrailingRadius: trailing
        )
    }

    /// The connections segment: loading / empty states, else the
    /// single newest-first list. The empty text distinguishes a
    /// search with no matches (upstream NullStatusSwitcher).
    private var connectionsSegment: some View {
        Group {
            if !connectionStore.loaded {
                // First-load loading state (upstream requests.dart
                // _loaded): a page activity indicator until the
                // first read lands, instead of the empty state.
                ProgressView("正在加载连接…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if connectionStore.displayedConnections.isEmpty {
                // v0.2.234: upstream NullStatus is title +
                // illustration only — the description texts are
                // gone ("当前没有活动…" / "换个搜索词…").
                if isSearching {
                    ContentUnavailableView("没有符合筛选的连接", systemImage: "magnifyingglass")
                } else {
                    ContentUnavailableView("暂无连接", systemImage: "arrow.left.arrow.right")
                }
            } else {
                connectionList(connectionStore.displayedConnections)
            }
        }
    }

    /// Whether a search, facet, condition or non-default status
    /// filter is narrowing the connections list.
    private var isSearching: Bool {
        !connectionStore.searchText.isEmpty
            || connectionStore.hasActiveFacets
            || connectionStore.statusFilter != .all
    }

    /// The HTTP segment (upstream HttpRequestList): the
    /// all-connections MITM exchange list, newest first, with the
    /// httpCaptureNoHosts empty hint. Tapping a row opens its
    /// exchange detail.
    private var httpSegment: some View {
        Group {
            if mitmStore.isQuerying && mitmStore.queryResults.isEmpty {
                ProgressView("正在加载拦截记录…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if mitmStore.queryResults.isEmpty {
                ContentUnavailableView("暂无拦截记录", systemImage: "eye.slash", description: Text(httpCaptureNoHosts ? "在“主机名”中添加主机后才会记录。" : (mitmStore.queryMessage ?? "开启抓包后，这里列出全部连接的拦截记录")))
            } else {
                VStack(spacing: 0) {
                    // v0.2.192 (C-05, upstream requests.dart:760-766
                    // + http_requests.dart:167-181): the HTTP
                    // segment's status filter row — 全部 / 失败 /
                    // 已改写. The ＋ add-condition button is NOT
                    // here: the only condition editor in the tree
                    // (RecordConditionDialog) writes
                    // ConnectionStore.conditions, which filter only
                    // the connections list — there is no HTTP
                    // condition infrastructure to wire it to.
                    httpStatusFilterBar
                    if let matched = mitmStore.queryMatched, let held = mitmStore.queryHeld {
                        Text("共 \(matched) 条匹配（已保留 \(held) 条）· 已加载 \(mitmStore.queryResults.count) 条")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)
                            .padding(.vertical, 4)
                    }
                    // v0.2.244: ScrollView + LazyVStack replaces
                    // the UITableView List — the List had no scroll
                    // observation, and its wholesale replacement
                    // every poll prepended rows above the viewport.
                    // One card with dividers, like the connections
                    // list's minute cards (v0.2.219); the "加载更多"
                    // row appends at the bottom, so it never moves
                    // the visible rows.
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(filteredHttpExchanges.enumerated()), id: \.element.id) { rowIndex, exchange in
                                    if rowIndex > 0 {
                                        // Divider starts where the
                                        // row title starts: 16 card
                                        // padding + 40 well + 12
                                        // spacing = 68.
                                        UpstreamDivider(leading: 68, trailing: 14)
                                    }
                                    Button { httpDetail = exchange } label: {
                                        httpExchangeRow(exchange)
                                            // Upstream record.dart:60
                                            // is 16 / 10 / 16 / 12,
                                            // like the connection
                                            // rows (v0.2.239 M5).
                                            .padding(EdgeInsets(top: 10, leading: 16, bottom: 12, trailing: 16))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }
                                    // v0.2.234: a list row — upstream
                                    // list rows are ink, not swell.
                                    .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
                                }
                                if mitmStore.queryNext != nil {
                                    UpstreamDivider(leading: 16, trailing: 14)
                                    Button("加载更多") {
                                        Task { await mitmStore.runQuery(loadMore: true) }
                                    }
                                    .buttonStyle(UpstreamInkButtonStyle(revealDelay: .milliseconds(150)))
                                    .disabled(mitmStore.isQuerying)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                                }
                            }
                            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24))
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, sheetChrome ? 76 : (applyTabBarClearance ? ConcordTheme.dockedSearchContentInset : 0))
                        // v0.2.244: scroll-offset reader — the
                        // stack's top edge in this ScrollView's
                        // coordinate space (0 at rest, negative
                        // once scrolled down). See
                        // HttpScrollOffsetKey.
                        .background {
                            GeometryReader { geo in
                                Color.clear
                                    .preference(key: HttpScrollOffsetKey.self, value: geo.frame(in: .named("httpScroll")).minY)
                            }
                        }
                    }
                    .coordinateSpace(name: "httpScroll")
                    // v0.2.244: follow the newest only while the
                    // list sits at the top (offset within 8pt);
                    // scrolling further pauses the 1 s HTTP
                    // re-query (see the tick's httpFollowing gate).
                    .onPreferenceChange(HttpScrollOffsetKey.self) { minY in
                        httpFollowing = minY >= -8
                    }
                }
            }
        }
    }

    /// The HTTP segment's exchanges under the current status
    /// filter (v0.2.192, C-05).
    private var filteredHttpExchanges: [MitmExchangeSummary] {
        mitmStore.queryResults.filter { httpStatusFilter.holds($0) }
    }

    /// The HTTP segment's status filter row (v0.2.192, C-05):
    /// 全部 / 失败 / 已改写 pills, same style as the connections
    /// segment's status row. No ＋ button (see httpSegment).
    private var httpStatusFilterBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(HttpRequestStatus.allCases) { status in
                        Button { httpStatusFilter = status } label: {
                            Text(status.rawValue)
                                .font(.caption.weight(httpStatusFilter == status ? .semibold : .regular))
                                .foregroundStyle(httpStatusFilter == status ? ConcordTheme.accent : Color(.label))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    httpStatusFilter == status ? ConcordTheme.accent.opacity(0.15) : Color.secondary.opacity(0.15),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(UpstreamTintButtonStyle())
                    }
                }
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 4)
    }

    /// One HTTP-segment row (upstream http_requests.dart): leading
    /// 40pt method well (LabelWell: ≤3 chars subheadline 15 semibold
    /// mono, 4 chars caption1 12, longer caption2 11); title = path
    /// (else url), subheadline 15; subtitle = host · process,
    /// caption1 12 secondary; trailing = status footnote 13 semibold
    /// (≥400 red, 2xx green, pending 进行中， failed 失败） + size ·
    /// duration caption2 11 secondary. No separate error line —
    /// upstream shows the failure in the status text; the detail
    /// page carries the message. (MitmView's exchangeRow is
    /// per-connection; this list is cross-connection, so it shows
    /// the host too.)
    private func httpExchangeRow(_ exchange: MitmExchangeSummary) -> some View {
        HStack(alignment: .top, spacing: 12) {
            UpstreamLabelWell(label: exchange.method)
            VStack(alignment: .leading, spacing: 3) {
                Text((exchange.path?.isEmpty == false ? exchange.path : exchange.url) ?? "")
                    .font(.subheadline)
                    .lineLimit(1)
                Text(httpExchangeSubtitle(exchange))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(httpStatusText(exchange))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(httpStatusColor(exchange))
                    .monospacedDigit()
                Text("\(ConcordFormat.bytes(exchange.responseSize)) · \(httpMillisText(exchange.duration))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }

    /// Upstream http_requests.dart subtitle: host · process.
    private func httpExchangeSubtitle(_ exchange: MitmExchangeSummary) -> String {
        [exchange.host, exchange.app?.process]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Upstream http_requests.dart / mitm_texts.dart: the status
    /// number when answered, 进行中 while pending, 失败 otherwise.
    private func httpStatusText(_ exchange: MitmExchangeSummary) -> String {
        if exchange.status > 0 { return "\(exchange.status)" }
        if exchange.pending == true { return "进行中" }
        return "失败"
    }

    /// Upstream httpStatusColor (mitm_texts.dart): ≥400 error red,
    /// 2xx success green, anything else secondary — except a failed
    /// (unanswered, not pending) exchange, whose 失败 reads red.
    private func httpStatusColor(_ exchange: MitmExchangeSummary) -> Color {
        if exchange.status >= 400 { return .red }
        if exchange.status >= 200 && exchange.status < 300 { return .green }
        if exchange.pending == true { return .secondary }
        return exchange.status > 0 ? .secondary : .red
    }

    /// Upstream httpMillisText (mitm_texts.dart): "123 ms" under a
    /// second, "1.2 s" at and above it.
    private func httpMillisText(_ milliseconds: Int64) -> String {
        if milliseconds < 1000 { return "\(milliseconds) ms" }
        return String(format: "%.1f s", Double(milliseconds) / 1000)
    }

    /// Active facet + condition chips (upstream RecordFilterScope
    /// keywords strip): one chip per active facet value and per
    /// condition, tap x to clear it. Multi-value facets get one
    /// chip per value.
    private var activeFilterChips: some View {
        Group {
            if connectionStore.hasActiveFacets {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(connectionStore.facetNetworks).sorted(), id: \.self) { network in
                            facetChip("网络 \(network.uppercased())") { connectionStore.facetNetworks.remove(network) }
                        }
                        ForEach(Array(connectionStore.facetRules).sorted(), id: \.self) { rule in
                            facetChip("规则 \(rule)") { connectionStore.facetRules.remove(rule) }
                        }
                        ForEach(Array(connectionStore.facetProxies).sorted(), id: \.self) { proxy in
                            facetChip("代理 \(proxy)") { connectionStore.facetProxies.remove(proxy) }
                        }
                        ForEach(Array(connectionStore.facetProcesses).sorted(), id: \.self) { process in
                            facetChip("进程 \(process)") { connectionStore.facetProcesses.remove(process) }
                        }
                        if connectionStore.facetMitmOnly {
                            facetChip("MITM") { connectionStore.facetMitmOnly = false }
                        }
                        ForEach(connectionStore.conditions) { condition in
                            facetChip("\(condition.excludes ? "-" : "")\(condition.field.rawValue):\(condition.isEquals ? "=" : "")\(condition.value)") {
                                connectionStore.conditions.removeAll { $0.id == condition.id }
                            }
                        }
                        Button("清除筛选") { connectionStore.clearFacets() }
                            // v0.2.218 P2-6: in-row text button — Tint.
                            .buttonStyle(UpstreamTintButtonStyle())
                            .font(.caption2)
                            .foregroundStyle(ConcordTheme.accent)
                    }
                    .padding(.horizontal)
                }
                // v0.2.219: upstream ConditionFilterRow's Column
                // spacing is 8 between the filter row and the
                // condition block (4 already comes from the row's
                // bottom padding).
                .padding(.top, 4)
                .padding(.bottom, 4)
            }
        }
    }

    /// The pushed page's navigation bar (⋯ button opens the
    /// floating white pill, disconnect-all lives in the sheet
    /// header). The sheet header has its own ⋯ button.
    @ToolbarContentBuilder
    private var pageToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            // v0.2.232: Android/MuYu ⋮ is a white circle with
            // VERTICAL dots — the bare horizontal ••• (pure
            // upstream style) does not match the target.
            // v0.2.234: the ⋯ opens the floating white pill
            // (showMorePill), not a native Menu.
            // v0.2.239 (M2): `ellipsis.vertical` does not render
            // on iOS 17.6.1 (empty white circle, IMG_1622) — a
            // rotated `ellipsis` is the same vertical ⋮ and
            // renders everywhere.
            Button {
                showMorePill.toggle()
            } label: {
                Image(systemName: "ellipsis")
                    .rotationEffect(.degrees(90))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(.label))
                    .frame(width: 44, height: 44)
                    .background(ConcordTheme.cardBackground, in: Circle())
            }
            .buttonStyle(UpstreamSwellTintButtonStyle())
            .accessibilityLabel("更多")
        }
    }

    /// The capture-limit options (upstream mitmCaptureOptions,
    /// desktop — iOS is not Android: 500…20000, default 2000).
    /// The current value is listed even when it is not one of
    /// the options, as upstream does.
    private var captureLimitOptions: [Int] {
        let options = [500, 1000, 2000, 5000, 10000, 20000]
        let current = settingsStore.mitmCaptureEntries
        if options.contains(current) { return options }
        return (options + [current]).sorted()
    }

    /// One active-facet chip with a clear button.
    private func facetChip(_ text: String, onClear: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Text(text)
            Button(action: onClear) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(UpstreamTintButtonStyle())
        }
        .font(.footnote)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.secondary.opacity(0.15), in: Capsule())
    }

    /// The status filter row (upstream ConditionFilterRow,
    /// connection_filter_row.dart — v0.2.219 rewrites the old
    /// three-pill row to match it): ONE status menu button — the
    /// current status + its held count + picker chevron — opening
    /// a menu of every status with its count and a checkmark on
    /// the current one, and a tonal ＋ button opening the
    /// add-condition editor (upstream
    /// connection_condition_form.dart: field picker, value
    /// suggestions with counts, exclude toggle). Menu button:
    /// full pill (Card, AppShape.full), height 36
    /// (TonalButtonSize.section.button), padding start 14 /
    /// end 10, inner spacing 6; label subheadline emphasized
    /// onSurface, count subheadline tabular onSurfaceVariant,
    /// picker glyph 16. The ＋ is a section-size tonal circle
    /// (36pt, icon 20). Counts are the held totals
    /// (statusCount), not search/facet-filtered.
    private var statusFilterBar: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(ConnectionStatusFilter.allCases) { status in
                    Button {
                        UpstreamHaptics.tap()
                        connectionStore.statusFilter = status
                    } label: {
                        HStack {
                            Text(status.rawValue)
                            Spacer()
                            Text(Self.groupedCount(connectionStore.statusCount(for: status)))
                            if connectionStore.statusFilter == status {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                // v0.2.219 (P4 F): a Menu label gets no
                // ButtonStyle, so the press feedback is the merged
                // swell+tint via UpstreamPressEffect, like the
                // sheet header's ⋯ menu.
                UpstreamPressEffect {
                    HStack(spacing: 6) {
                        Text(connectionStore.statusFilter.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(.label))
                        Text(Self.groupedCount(connectionStore.statusCount(for: connectionStore.statusFilter)))
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    }
                    .frame(height: 39)
                    .padding(.leading, 14)
                    .padding(.trailing, 10)
                    .background(ConcordTheme.cardBackground, in: Capsule())
                }
            }
            .accessibilityLabel("筛选状态")
            // v0.2.232: spread to the edges (upstream Row
            // spaceBetween) — the pill at the left edge, "+" at
            // the right edge — instead of the centred group.
            Spacer()
            Button {
                showConditionEditor = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color(.label))
                    .frame(width: 36, height: 36)
                    .background(ConcordTheme.cardBackground, in: Circle())
            }
            // v0.2.218 P2-5: upstream connection_filter_row.dart
            // is a TonalButtonTheme compact IconButton (tint, no
            // swell — not in a group/scaffold).
            .buttonStyle(UpstreamTintButtonStyle())
            .accessibilityLabel("添加筛选条件")
        }
        .padding(.horizontal)
        .padding(.bottom, 4)
    }

    /// Thousands-grouped count (upstream `_grouped`).
    private static let groupedNumberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US")
        return formatter
    }()

    private static func groupedCount(_ count: Int) -> String {
        groupedNumberFormatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }

    /// The condition dialog's field labels (upstream
    /// connection_query.dart ConnectionField.label: 主机 / 应用 /
    /// 出口 / 规则 / 协议 / IP). ConnectionCondition.Field.label
    /// in ConnectionStore still says 域名 / 网络 — that file is
    /// outside this change, so the labels live here until it is
    /// updated.
    private static func conditionFieldLabel(_ field: ConnectionCondition.Field) -> String {
        switch field {
        case .host: return "主机"
        case .app: return "应用"
        case .exit: return "出口"
        case .rule: return "规则"
        case .net: return "协议"
        case .ip: return "IP"
        }
    }

    /// The connection list (upstream RecordMinuteList): log
    /// order, newest first (see
    /// ConnectionStore.displayedConnections), grouped per
    /// minute — a header above each minute's card (v0.2.219).
    /// Upstream has no sort control.
    @ViewBuilder
    private func connectionList(_ list: [LiveConnection]) -> some View {
        // v0.2.128 item 1 (sheet) + v0.2.163 (page, IMG_1412):
        // a SwiftUI List (.insetGrouped) leaves a large blank area
        // between the filter pills and the first row — the first
        // section's top inset plus the zero-height bridge row
        // rendering at the default row height inside the section's
        // white card. The DNS sheet was converted to ScrollView +
        // LazyVStack for exactly this class of layout problem
        // (v0.2.102); both branches use it now: no top padding, one
        // rounded card per minute's rows (v0.2.219), the zero-height
        // drag bridge first in sheet mode only. Live rows lose swipe-to-disconnect
        // (a List feature); the long-press menu's 断开连接 and the
        // detail header's close button keep the function.
        ScrollView {
            LazyVStack(spacing: 0) {
                if sheetChrome {
                    SheetListDragPan(
                        onChanged: { if let onSheetDragChanged { onSheetDragChanged($0) } },
                        onEnded: { translation, velocity in
                            if let onSheetDragEnded { onSheetDragEnded(translation, velocity) }
                        }
                    )
                    .frame(height: 0)
                }
                // Per-minute groups (upstream RecordMinuteList /
                // record_minute_list.dart): in the reversed list a
                // header closes its minute's records, so on screen
                // it sits ABOVE its rows — `HH:mm  N` (today) or
                // `MM-DD HH:mm  N` — with that minute's rows in
                // one card under it and hairline dividers between
                // rows (reference 1000086798). The old code put
                // the header after its rows (below them on screen)
                // and gave every row its own card.
                // v0.2.244: groups key on their minute, not their
                // index — keyed by `.offset`, a new minute at the
                // top re-identified every group and the whole
                // LazyVStack rebuilt, jumping the scroll position
                // (upstream MinuteRows.keyOf keys by id / minute).
                ForEach(connectionStore.minuteGroups(list), id: \.minute) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        minuteSeparatorRow(group)
                        VStack(spacing: 0) {
                            ForEach(Array(group.rows.enumerated()), id: \.element.id) { rowIndex, connection in
                                if rowIndex > 0 {
                                    // Divider starts where the row
                                    // title starts: 16 card padding
                                    // + 40 well + 16 spacing = 72.
                                    UpstreamDivider(leading: 72, trailing: 14)
                                }
                                connectionRowButton(connection, isLive: connectionStore.isLive(connection.id))
                            }
                        }
                        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24))
                    }
                }
            }
            .padding(.horizontal, 16)
            // v0.2.66: tab-bar clearance for pushed pages.
            .padding(.bottom, sheetChrome ? 76 : (applyTabBarClearance ? ConcordTheme.dockedSearchContentInset : 0))
            // v0.2.244: scroll-offset reader — the stack's top
            // edge in the ScrollView's coordinate space (0 at
            // rest, negative once scrolled down). See
            // ConnectionsScrollOffsetKey.
            .background {
                GeometryReader { geo in
                    Color.clear
                        .preference(key: ConnectionsScrollOffsetKey.self, value: geo.frame(in: .named("connectionsScroll")).minY)
                }
            }
        }
        .coordinateSpace(name: "connectionsScroll")
        // v0.2.244: follow the newest only while the list sits at
        // the top (offset within 8pt); scrolling further pauses
        // the live feed (see ConnectionStore.setFollowing).
        .onPreferenceChange(ConnectionsScrollOffsetKey.self) { minY in
            isFollowing = minY >= -8
        }
        .onChange(of: isFollowing) { _, following in
            connectionStore.setFollowing(following)
        }
    }

    /// One row as a button (tap → detail) inside its minute's
    /// card (upstream TrackerInfoItem in the RecordMinuteList):
    /// padded 16 / 10 / 16 / 12 (upstream DecorationListItem,
    /// record.dart). There are no swipe actions (a List
    /// feature); the long-press menu's 断开连接 and the detail
    /// header's close button keep the disconnect function for
    /// live rows. (v0.2.219: the per-row 16-radius card from
    /// v0.2.128/v0.2.163 is gone — the reference shows one card
    /// per minute with dividers, not one card per row.)
    private func connectionRowButton(_ connection: LiveConnection, isLive: Bool) -> some View {
        Button { openDetail(connection, isLive: isLive) } label: {
            connectionRow(connection, isLive: isLive)
                // v0.2.239 (M5): upstream record.dart:60 is
                // 16 / 10 / 16 / 12 — the old bottom 10
                // contradicted the comment above it.
                .padding(EdgeInsets(top: 10, leading: 16, bottom: 12, trailing: 16))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        // v0.2.234: ink follows the minute card's 24pt radius,
        // with the 150 ms list reveal delay.
        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
        .contextMenu { rowContextMenu(connection, isLive: isLive) }
    }

    /// Opens the detail on the 时间线 tab (the row menu's "查看
    /// HTTP" opens it on the HTTP tab instead — see rowContextMenu).
    private func openDetail(_ connection: LiveConnection, isLive: Bool) {
        detail = connection
        detailIsLive = isLive
        detailOpensRequests = false
    }

    /// The row context menu (upstream tracker_info_item.dart
    /// trackerInfoMenuItems): close (active only), copy host /
    /// copy destination, only-this-app, hide-this-host, view-HTTP
    /// (when MITM — the detail then opens on the HTTP tab).
    @ViewBuilder
    private func rowContextMenu(_ connection: LiveConnection, isLive: Bool) -> some View {
        if isLive {
            Button("断开连接", role: .destructive) {
                UpstreamHaptics.tap()
                Task { await connectionStore.close(connection) }
            }
        }
        if let host = connection.host, !host.isEmpty {
            Button("复制主机") {
                UpstreamHaptics.tap()
                UIPasteboard.general.string = host
            }
        } else {
            // v0.2.192 (C-04, upstream
            // tracker_info_item.dart:40-52): copy-host and
            // copy-destination are alternatives — host non-empty
            // shows only 复制主机， empty shows only 复制目标地址.
            Button("复制目标地址") {
                UpstreamHaptics.tap()
                UIPasteboard.general.string = connection.destination
            }
        }
        if let process = connection.process, !process.isEmpty {
            // v0.2.192 (X4, upstream l10n_zh.dart:762).
            Button("只看此应用") {
                UpstreamHaptics.tap()
                connectionStore.facetProcesses = [process]
            }
        }
        Button("隐藏此主机") {
            UpstreamHaptics.tap()
            let title = connection.host ?? connection.destinationIp ?? connection.destination
            connectionStore.conditions.append(
                ConnectionCondition(field: .host, value: title, op: .notContains))
        }
        if connection.mitm {
            Button("查看 HTTP") {
                UpstreamHaptics.tap()
                detail = connection
                detailIsLive = isLive
                detailOpensRequests = true
            }
        }
    }

    /// Per-minute header (upstream RecordMinuteHeader,
    /// record_minute_list.dart): the minute label, emphasized
    /// tabular, two spaces, then the count — padding top 14 /
    /// bottom 6, colour onSurfaceVariant. Sits above its
    /// minute's card (see connectionList).
    private func minuteSeparatorRow(_ group: ConnectionMinuteGroup) -> some View {
        (Text(ConnectionStore.minuteLabel(group.minute))
            .font(.footnote.weight(.semibold))
            + Text("  \(group.rows.count)")
            .font(.footnote))
            .foregroundStyle(ConcordTheme.onSurfaceVariant)
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)
    }

    /// One connection row (upstream tracker_info_item.dart
    /// TrackerInfoItem, v0.2.219): 40pt app well leading; title
    /// = host, else destination ip:port (the `:port` is only
    /// shown when there is no host — TrackerInfoItem, not
    /// TrackerTargetText's secondary `:port`); subtitle is a
    /// RecordLabelLine under the title (gap 4): the picked node
    /// (chains.last) + lifetime chips, then the failure / `×N`
    /// / MITM labels — a failed dial shows only the labels
    /// (trackerLabels). NO process on the row (it lives in the
    /// detail headline). Trailing ONE combined (up+down)/s line
    /// + total below while active, the total as the only line
    /// when closed (TrackerTraffic). No rule, no chain capsules,
    /// no source line on the mobile row — those live in the
    /// detail / timeline.
    private func connectionRow(_ connection: LiveConnection, isLive: Bool) -> some View {
        HStack(alignment: .top, spacing: 16) {
            ConnectionAppWell(connection: connection, isLive: isLive)
            VStack(alignment: .leading, spacing: 0) {
                Text(Self.rowTitle(connection))
                    .font(.subheadline)
                    .lineLimit(1)
                rowLabelLine(connection, isLive: isLive)
                    .padding(.top, 4)
            }
            Spacer(minLength: 8)
            rowTraffic(connection, isLive: isLive)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The subtitle label line (upstream tracker_info_item.dart
    /// + tracker_texts.dart trackerLabels, v0.2.219): the node
    /// chain + lifetime as ONE plain Text, then the failure /
    /// `×N` / MITM labels. A failed dial shows only the labels
    /// (no node, no lifetime). The lifetime ticks because the
    /// 1 s poll re-publishes the store and this row re-renders.
    /// v0.2.239 (RQ0): the subtitle is plain text (aboutStyle,
    /// caption1, onSurfaceVariant, maxLines 1, ellipsis) — the
    /// old chain chip + lifetime chip wrapped it in grey
    /// tonalFill pills (IMG_1624), which upstream does not
    /// have. Only failure / `×N` / MITM are chips (rowLabels).
    /// v0.2.240 (M1): only the LAST node (upstream
    /// tracker_info_item.dart:122 `chains.lastOrNull`) — the
    /// full chain lives in the detail / timeline
    /// (tracker_texts.dart connectionPath, reversed + →).
    /// The chain stays tappable — it adds an 出口 equals
    /// condition for the picked (last) node, like upstream's
    /// tappable RecordLabel — with Ink press feedback but no
    /// resting background.
    /// v0.2.234: the MITM chip is tappable — it turns on the
    /// MITM facet. The failure and `×N` chips have no
    /// condition field, so they stay plain.
    private func rowLabelLine(_ connection: LiveConnection, isLive: Bool) -> some View {
        HStack(spacing: 4) {
            if connection.failureKind == nil {
                let segments = connection.chains.isEmpty ? [connection.proxy].compactMap { $0 } : connection.chains
                if !segments.isEmpty {
                    Button {
                        guard let node = segments.last, !node.isEmpty else { return }
                        let draft = ConnectionCondition(field: .exit, value: node, op: .equals)
                        if !connectionStore.conditions.contains(draft) {
                            connectionStore.conditions.append(draft)
                        }
                    } label: {
                        Text((segments.last ?? "") + " · " + rowLifetimeText(connection, isLive: isLive))
                            .font(.caption)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            .lineLimit(1)
                    }
                    .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 8, revealDelay: .milliseconds(150)))
                }
            }
            rowLabels(connection)
        }
    }

    /// The lifetime text (upstream trackerLifetimeText /
    /// trackerDurationText): live `M:SS` ticking, closed `0 s`
    /// / `1.5 min` / `1.2 h`. v0.2.239: part of the plain-text
    /// subtitle now, not a separate chip.
    private func rowLifetimeText(_ connection: LiveConnection, isLive: Bool) -> String {
        if isLive {
            return timelineLiveLifetime(start: connection.start, now: Date())
        }
        let endedAt = connection.endedAt.map {
            Date(timeIntervalSince1970: TimeInterval($0) / 1000)
        }
        return timelineLifetimeText(start: connection.start, endedAt: endedAt, now: Date())
    }

    /// The row labels (upstream tracker_texts.dart trackerLabels):
    /// failure-kind chip, `×N` repeat count, MITM label.
    @ViewBuilder
    private func rowLabels(_ connection: LiveConnection) -> some View {
        if let failureKind = connection.failureKind {
            rowLabelChip(ConcordConnectionFailure.label(for: failureKind), tone: .red)
        }
        if connection.repeatCount > 1 {
            rowLabelChip("×\(connection.repeatCount)", tone: .secondary)
        }
        if connection.mitm {
            // v0.2.234: tappable — adds the MITM facet, like
            // upstream's tappable RecordLabel.
            Button {
                connectionStore.facetMitmOnly = true
            } label: {
                rowLabelChip("MITM", tone: .secondary)
            }
            .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 8, revealDelay: .milliseconds(150)))
        }
    }

    /// The small label chips (MuYu MetaChip): caption2, gray
    /// raised-surface chip, radius 8, gray text — not the old
    /// coloured-tint full capsule. A failure chip keeps red text
    /// (tone .red) on the same gray chip. v0.2.239 (RQ0): only
    /// the failure / `×N` / MITM labels use this now — the
    /// chain + lifetime subtitle is plain text (rowLabelLine).
    private func rowLabelChip(_ text: String, tone: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(ConcordTheme.tonalFill, in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(tone)
    }

    /// The trailing traffic (upstream tracker_info_item.dart
    /// TrackerTraffic + trackerSpeedText, v0.2.219): active →
    /// ONE combined `(up+down)/s` line (emphasized) + total
    /// below; closed → the total as the only line. Values are
    /// upstream TrafficShow (`value+unit`, no space: `41B`,
    /// `1.8KB`) — ConcordFormat.bytes inserts a space.
    @ViewBuilder
    private func rowTraffic(_ connection: LiveConnection, isLive: Bool) -> some View {
        let total = connection.upload + connection.download
        if isLive {
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Self.upstreamTraffic(Int64(connection.upSpeed + connection.downSpeed)))/s")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(.label))
                    .monospacedDigit()
                Text(Self.upstreamTraffic(total))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        } else {
            Text(Self.upstreamTraffic(total))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    /// Upstream TrafficShow (`'$value$unit'`): one decimal,
    /// trailing `.0` stripped, no space (`41B`, `1.8KB`,
    /// `8.1MB`) — ConcordFormat.bytes inserts a space.
    private static func upstreamTraffic(_ value: Int64) -> String {
        let split = ConcordBytes.split(value)
        return "\(split.number)\(split.unit)"
    }
}

/// The row's / detail header's app well (upstream
/// tracker_app_well.dart TrackerAppWell, size 40): the process's
/// bundled brand mark when the compacted process name matches one
/// (BrandIcons, the resolution already in the tree), else a letter
/// tile with the process's (or host's) first character. A green dot
/// marks an active connection.
private struct ConnectionAppWell: View {
    let connection: LiveConnection
    let isLive: Bool

    var body: some View {
        let process = connection.process ?? ""
        let fallback = process.isEmpty ? (connection.host ?? connection.destination) : process
        let initial = String(fallback.prefix(1)).uppercased()
        return ZStack(alignment: .bottomTrailing) {
            ZStack {
                if let brand = !process.isEmpty ? BrandIcons.icon(for: process) : nil {
                    // v0.2.232: the real app icon is full 40pt
                    // (upstream SizedBox.square(40)), not a 22pt
                    // icon padded inside the well.
                    BrandIcons.view(for: brand)
                        .foregroundStyle(Color(.label))
                } else {
                    // v0.2.234: the letter tile is the upstream
                    // InsetWell 40x40 (Android hostAppIconBody
                    // 1.0 — 232's 35 was the Linux 0.875 ratio),
                    // radius 8, letter 17 bold.
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.secondary.opacity(0.15))
                        .frame(width: 40, height: 40)
                    Text(initial)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 40, height: 40)
            if isLive {
                Circle()
                    .fill(Color.green)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
                    .offset(x: 2, y: 2)
            }
        }
    }
}

/// One field in the add-condition dialog (upstream
/// connection_condition_form.dart _Choice): an id the caller maps
/// back to its own field type, and the display label.
struct RecordConditionDialogField: Hashable {
    let id: String
    let label: String
}

/// The add-condition dialog (upstream
/// connection_condition_form.dart showConditionDialog): a centred
/// AlertDialog — fields as a chip grid (3 columns when more than
/// 4 fields, else 2), conditions as a 2×2 chip grid, a focused
/// value field with a blue border and auto keyboard, suggestion
/// pills (value + count), a live "将筛出 N …" line that shows
/// even when the value is empty, the help text, and 取消 / 添加
/// (添加 greyed while the value is empty). Shared by the
/// connections list and the DNS list: the caller supplies the
/// field list, the suggestion / count closures and the add
/// callback, so the two lists keep their own condition models.
struct RecordConditionDialog: View {
    let fields: [RecordConditionDialogField]
    let valuesInTitle: (String) -> String
    let showsText: (Int) -> String
    let tipText: String
    let totalCount: Int
    let suggestions: (String, String) -> [(value: String, count: Int)]
    let matchCount: (String, ConnectionCondition.Op, String) -> Int
    let onAdd: (String, ConnectionCondition.Op, String) -> Void
    let onCancel: () -> Void

    @State private var fieldId: String
    @State private var op: ConnectionCondition.Op = .contains
    @State private var value = ""
    @FocusState private var valueFocused: Bool

    init(
        fields: [RecordConditionDialogField],
        valuesInTitle: @escaping (String) -> String,
        showsText: @escaping (Int) -> String,
        tipText: String,
        totalCount: Int,
        suggestions: @escaping (String, String) -> [(value: String, count: Int)],
        matchCount: @escaping (String, ConnectionCondition.Op, String) -> Int,
        onAdd: @escaping (String, ConnectionCondition.Op, String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.fields = fields
        self.valuesInTitle = valuesInTitle
        self.showsText = showsText
        self.tipText = tipText
        self.totalCount = totalCount
        self.suggestions = suggestions
        self.matchCount = matchCount
        self.onAdd = onAdd
        self.onCancel = onCancel
        _fieldId = State(initialValue: fields.first?.id ?? "")
    }

    /// The field's display label for the suggestions title.
    private var selectedFieldLabel: String {
        fields.first { $0.id == fieldId }?.label ?? ""
    }

    /// The draft value, trimmed with quotes stripped (upstream
    /// _ConditionDialogState._text).
    private var trimmedValue: String {
        value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\"", with: "")
    }

    private var canSubmit: Bool { !trimmedValue.isEmpty }

    /// The field's suggested values for the typed text (upstream
    /// FieldDraft.suggestionsOf): shown even with an empty value,
    /// when they are the field's most common values.
    private var currentSuggestions: [(value: String, count: Int)] {
        suggestions(fieldId, trimmedValue)
    }

    /// Rows the draft would keep (upstream FieldDraft.countWith):
    /// an excluding draft keeps everything it does not hold; with
    /// no value yet the whole list is shown.
    private var shownCount: Int {
        canSubmit ? matchCount(fieldId, op, trimmedValue) : totalCount
    }

    private func submit() {
        guard canSubmit else { return }
        onAdd(fieldId, op, trimmedValue)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("添加条件")
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .center)
                    dialogSection(label: "字段") {
                        LazyVGrid(
                            columns: Array(
                                repeating: GridItem(.flexible(), spacing: 6),
                                count: fields.count > 4 ? 3 : 2
                            ),
                            spacing: 6
                        ) {
                            ForEach(fields, id: \.id) { field in
                                dialogChoiceChip(label: field.label, selected: field.id == fieldId) {
                                    fieldId = field.id
                                }
                            }
                        }
                    }
                    dialogSection(label: "条件") {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2),
                            spacing: 6
                        ) {
                            ForEach(ConnectionCondition.Op.allCases) { choice in
                                dialogChoiceChip(label: choice.rawValue, selected: choice == op) {
                                    op = choice
                                }
                            }
                        }
                    }
                    dialogSection(label: "值") {
                        TextField("", text: $value)
                            .font(.body)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($valueFocused)
                            .padding(.horizontal, 12)
                            .frame(height: 44)
                            .background(
                                // v0.2.239 (M6): video frame_15/19/28
                                // — the input is near-full-round
                                // (~20pt+, close to half the 44pt
                                // height), not 14.
                                RoundedRectangle(cornerRadius: 20)
                                    .stroke(
                                        valueFocused ? ConcordTheme.accent : Color.secondary.opacity(0.35),
                                        lineWidth: valueFocused ? 2 : 1
                                    )
                            )
                            .onSubmit { submit() }
                    }
                    if !currentSuggestions.isEmpty {
                        dialogSection(label: valuesInTitle(selectedFieldLabel)) {
                            FlowLayout(spacing: 6, runSpacing: 6) {
                                ForEach(currentSuggestions, id: \.value) { suggestion in
                                    Button {
                                        value = suggestion.value
                                    } label: {
                                        HStack(spacing: 6) {
                                            Text(suggestion.value)
                                                .lineLimit(1)
                                            Text(Self.groupedCount(suggestion.count))
                                                .foregroundStyle(.secondary)
                                                .monospacedDigit()
                                        }
                                        .font(.footnote)
                                        .padding(.horizontal, 12)
                                        .frame(height: 32)
                                        .background(ConcordTheme.tonalFill, in: Capsule())
                                    }
                                    .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 16))
                                }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(showsText(shownCount))
                            .font(.footnote.weight(.bold))
                        Text(tipText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.leading, 14)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 12)
            }
            HStack(spacing: 12) {
                Button { onCancel() } label: {
                    Text("取消")
                        .font(.subheadline)
                        .foregroundStyle(Color(.label))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(ConcordTheme.tonalFill, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(UpstreamTintButtonStyle())
                Button { submit() } label: {
                    Text("添加")
                        .font(.subheadline)
                        .foregroundStyle(canSubmit ? ConcordTheme.accent : .secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(ConcordTheme.tonalFill, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(UpstreamTintButtonStyle())
                .disabled(!canSubmit)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24))
        .onAppear {
            DispatchQueue.main.async { valueFocused = true }
        }
    }

    /// One labelled section (upstream _Section): footnote label
    /// with a 14pt leading inset, 6pt below it.
    private func dialogSection<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.leading, 14)
            content()
        }
    }

    /// One choice chip (upstream _Choice): 36pt capsule,
    /// selected = blue fill with white text and no press effect,
    /// unselected = grey fill with ink on press.
    @ViewBuilder
    private func dialogChoiceChip(label: String, selected: Bool, onTap: @escaping () -> Void) -> some View {
        let chip = Text(label)
            .font(.subheadline.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? .white : Color(.label))
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(selected ? ConcordTheme.accent : ConcordTheme.tonalFill, in: Capsule())
        if selected {
            Button(action: {}) { chip }
                .buttonStyle(.plain)
        } else {
            Button(action: onTap) { chip }
                .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 18))
        }
    }

    /// Thousands-grouped count (upstream `_grouped`).
    private static let groupedNumberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US")
        return formatter
    }()

    private static func groupedCount(_ count: Int) -> String {
        groupedNumberFormatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }
}

/// A centred dialog overlay (upstream AlertDialog): a dimmed
/// backdrop (tap to dismiss) with the content centred above the
/// keyboard — the bottom padding shrinks the centred space by
/// the keyboard height, like Android's dialog moving up. The
/// content is capped to the visible height so a tall dialog
/// scrolls inside its own card instead of clipping.
struct CentredDialog<Content: View>: View {
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var keyboardHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onDismiss)
                VStack {
                    Spacer(minLength: 0)
                    content()
                        .frame(maxHeight: max(320, geo.size.height - keyboardHeight - 48))
                        .padding(.horizontal, 32)
                    Spacer(minLength: 0)
                }
                .padding(.bottom, keyboardHeight)
                .animation(.easeOut(duration: 0.25), value: keyboardHeight)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            let height = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect)?.height ?? 0
            guard height > 0 else { return }
            keyboardHeight = height
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
        }
    }
}

/// A wrapping row layout (upstream Flutter Wrap): children flow
/// left to right, wrapping to a new run when the next child
/// would overflow the width. Used for the dialog's suggestion
/// pills.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var runSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = proposal.width ?? 0
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += rowHeight + runSpacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + runSpacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct ConnectionDetailView: View {
    /// The connection as opened. The detail is LIVE, not a frozen
    /// snapshot (upstream TrackerSelectedDetail watches the log):
    /// `liveConnection` below re-reads the id from the store on
    /// every poll, so totals/speeds refresh, and the sheet drops
    /// itself when the id leaves the log (upstream _dropGone).
    let connection: LiveConnection
    /// False for a finished connection: there is nothing to close.
    /// Only the opening value — liveness is re-read from the store.
    var isLive: Bool = true
    /// Open on the HTTP tab (upstream opensRequests): the row
    /// menu's "查看 HTTP" sets it; the tab flips once the detail
    /// knows MITM is capturing (see the .task below).
    var opensRequests: Bool = false
    @EnvironmentObject private var connectionStore: ConnectionStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var dnsStore: DnsStore
    @EnvironmentObject private var proxyStore: ProxyStore
    @EnvironmentObject private var client: ConcordClient
    @Environment(\.dismiss) private var dismiss

    /// The MITM host change awaiting confirmation (upstream
    /// applyMitmHostChange shows a confirm dialog first).
    @State private var pendingMitmHostChange: MitmHostChange?
    @State private var showMitmHostConfirm = false
    /// S-P5 (v0.2.249): the restart tip, shown only when a live
    /// re-apply failed while the VPN is running (decrypt-or-
    /// exclude host) — the same banner the MITM module switch shows.
    @State private var showRestartTip = false
    @State private var isRestartingVpn = false
    @State private var restartError: String?

    /// The connection as the store holds it now: the live table,
    /// else the recent list, else the opening snapshot (a
    /// connection cleared from the log keeps the state it was last
    /// seen in — upstream showTrackerInfoDetail).
    private var liveConnection: LiveConnection {
        connectionStore.connections.first { $0.id == connection.id }
            ?? connectionStore.recentConnections.first { $0.id == connection.id }
            ?? connection
    }

    /// Whether the id is still open (upstream TrackerInfo.isActive).
    private var liveIsLive: Bool {
        connectionStore.connections.contains { $0.id == connection.id }
    }

    /// Whether the id left the log entirely (upstream _dropGone).
    private var isGone: Bool {
        !liveIsLive
            && !connectionStore.recentConnections.contains { $0.id == connection.id }
    }

    /// A MITM host change (upstream tracker_mitm_host.dart
    /// MitmHostChange): decrypt this host, or exclude it from
    /// decryption. `exclude` puts `-host` first in the hostname
    /// list; decrypt puts `host` first (first match decides).
    private struct MitmHostChange {
        let title: String
        let tip: String
        let exclude: Bool
    }

    /// Whether decrypting / excluding this connection's host can
    /// be done from here (upstream mitmHostChangeOf): MITM
    /// enabled + a host + TCP. A decrypted host (or one already
    /// listed) offers exclusion; anything else offers decryption.
    private func mitmHostChange(for c: LiveConnection) -> MitmHostChange? {
        guard settingsStore.mitmEnabled,
              let host = c.host, !host.isEmpty,
              c.network.lowercased() == "tcp" else { return nil }
        let hostnames = settingsStore.mitmHostnames
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let decrypted = c.mitm || c.mitmRefused
        if !hostnames.contains("-\(host)") && (decrypted || hostnames.contains(host)) {
            return MitmHostChange(
                title: "排除此域名",
                tip: "将 \(host) 加入排除列表，之后不再解密此域名的流量。",
                exclude: true)
        }
        return MitmHostChange(
            title: "解密此域名",
            tip: "将 \(host) 加入解密列表，之后会解密此域名的流量。",
            exclude: false)
    }

    /// Applies a confirmed host change (upstream applyMitmHostChange):
    /// the host goes first in the hostname list, as `host` or
    /// `-host`, and the settings save like the MITM page's own
    /// hostname edits — then re-applies live when the tunnel is
    /// running (S-P5), so the core actually decrypts/excludes the
    /// host now instead of at the next apply / VPN restart.
    private func applyMitmHostChange(_ change: MitmHostChange, host: String) {
        var hostnames = settingsStore.mitmHostnames
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        hostnames.removeAll { $0 == host || $0 == "-\(host)" }
        hostnames.insert(change.exclude ? "-\(host)" : host, at: 0)
        settingsStore.mitmHostnames = hostnames.joined(separator: ", ")
        settingsStore.save()
        Task { await liveApplyAfterSave() }
    }

    /// S-P5 (v0.2.249): re-applies live after the hostname save;
    /// shows the restart tip only when the tunnel is running and
    /// the live apply did not take.
    private func liveApplyAfterSave() async {
        if await LiveApplyAfterSave.apply(client: client) == .needsRestart {
            showRestartTip = true
        }
    }

    /// Restarts the tunnel from the tip; a failure surfaces as an alert.
    private func restartVpn() async {
        isRestartingVpn = true
        defer { isRestartingVpn = false }
        if let error = await LiveApplyAfterSave.restartTunnel() {
            restartError = error
        } else {
            showRestartTip = false
        }
    }

    /// Upstream tracker_info_detail.dart: the detail page has
    /// three tabs in order — 时间线, HTTP 请求 (only while MITM
    /// captures), 信息. "概览" maps to upstream's "信息".
    private enum DetailTab: String, CaseIterable {
        case timeline = "时间线"
        case http = "HTTP 请求"
        case info = "信息"
    }

    @State private var tab = DetailTab.timeline

    /// The timeline's once-per-open inputs: the rule-list check
    /// and the MITM exchanges (see loadTimelineSupport).
    @State private var standingRuleIndex: Int?
    @State private var httpExchanges: [MitmExchangeSummary] = []
    @State private var timelineSupportLoaded = false

    /// The tabs the picker offers: all three while MITM captures,
    /// otherwise 时间线 + 信息 (upstream always shows the tab bar
    /// when there are 2+ tabs).
    private var visibleTabs: [DetailTab] {
        showHttpTab ? DetailTab.allCases : [.timeline, .info]
    }

    /// The HTTP Requests tab exists only while MITM is capturing
    /// for this connection (upstream tracker_info_item.dart:
    /// capturing = metadata.mitm && mitm.enable && mitm.capture).
    private var showHttpTab: Bool {
        liveConnection.mitm && settingsStore.mitmEnabled && settingsStore.mitmCapture
    }

    /// The detail header (upstream tracker_selection.dart
    /// TrackerInfoHeader): app well, headline (host; subtitle
    /// process · exit · lifetime), close button (active only, on
    /// every tab). The ⋯ menu is in the sheet's top bar (C-12).
    private var detailHeader: some View {
        HStack(spacing: 12) {
            ConnectionAppWell(connection: liveConnection, isLive: liveIsLive)
            VStack(alignment: .leading, spacing: 2) {
                Text(ConnectionsView.detailTitle(liveConnection))
                    .font(.headline)
                    .lineLimit(1)
                headlineText(liveConnection)
                    .font(.caption)
                    .lineLimit(1)
            }
            Spacer()
            if liveIsLive {
                Button {
                    Task {
                        await connectionStore.close(liveConnection)
                        dismiss()
                    }
                } label: {
                    // v0.2.192 (C-11, upstream
                    // tracker_selection.dart:219-229): the close
                    // button is a block ⌀ glyph, error red, bare.
                    Image(systemName: "nosign")
                        .font(.title3)
                        .foregroundStyle(.red)
                }
                .buttonStyle(UpstreamTintButtonStyle())
                .accessibilityLabel("断开连接")
            }
            // v0.2.192 (C-12): the ⋯ menu lives in the sheet's
            // top bar now (see the toolbar below), not in this
            // header row.
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    /// The headline (upstream tracker_texts.dart
    /// trackerHeadlineParts): process, exit node, then 活动 +
    /// ticking lifetime while open, 连接失败 (red) + lifetime on a
    /// failed dial, 已关闭 once closed. The lifetime ticks on the
    /// detail's 1 s poll below.
    private func headlineText(_ c: LiveConnection) -> Text {
        var parts: [(String, Bool)] = []
        if let process = c.process, !process.isEmpty {
            parts.append((process, false))
        }
        if let exit = c.chains.first, !exit.isEmpty {
            parts.append((exit, false))
        }
        if c.failureKind != nil {
            parts.append(("连接失败", true))
            let endedAt = c.endedAt.map {
                Date(timeIntervalSince1970: TimeInterval($0) / 1000)
            }
            parts.append((timelineLifetimeText(start: c.start, endedAt: endedAt, now: Date()), false))
        } else if liveIsLive {
            parts.append(("活动 \(timelineLiveLifetime(start: c.start, now: Date()))", false))
        } else {
            parts.append(("已关闭", false))
        }
        var text = Text("")
        for (index, part) in parts.enumerated() {
            if index > 0 {
                text = text + Text(" · ").foregroundStyle(.secondary)
            }
            text = text + Text(part.0).foregroundStyle(part.1 ? .red : .secondary)
        }
        return text
    }

    /// The detail ⋯ menu (upstream tracker_menu.dart
    /// trackerDetailMenuItems): copy host / destination / summary,
    /// MITM decrypt-or-exclude host (with confirm).
    @ViewBuilder
    private func detailMenuItems(_ c: LiveConnection) -> some View {
        if let host = c.host, !host.isEmpty {
            Button("复制主机") {
                UIPasteboard.general.string = host
            }
        }
        // v0.2.192 (X4, upstream l10n_zh.dart:3370).
        Button("复制目标地址") {
            UIPasteboard.general.string = c.destination
        }
        Button("复制摘要") {
            UIPasteboard.general.string = summaryText(c)
        }
        if let change = mitmHostChange(for: c) {
            Button(change.title) {
                pendingMitmHostChange = change
                showMitmHostConfirm = true
            }
        }
    }

    /// The copyable summary (upstream tracker_texts.dart
    /// trackerSummaryText): title, headline, source, destination,
    /// process path, rule, path, failure.
    private func summaryText(_ c: LiveConnection) -> String {
        var lines = [ConnectionsView.detailTitle(c)]
        var headlineParts: [String] = []
        if let process = c.process, !process.isEmpty {
            headlineParts.append(process)
        }
        if let exit = c.chains.first, !exit.isEmpty {
            headlineParts.append(exit)
        }
        if c.failureKind != nil {
            headlineParts.append("连接失败")
        } else if liveIsLive {
            headlineParts.append("活动 \(timelineLiveLifetime(start: c.start, now: Date()))")
        } else {
            headlineParts.append("已关闭")
        }
        lines.append(headlineParts.joined(separator: " · "))
        for (label, value) in [
            ("来源", "\(c.sourceIp):\(c.sourcePort)"),
            ("目标", c.destination),
            ("进程路径", c.processPath ?? ""),
            ("规则", ruleText(c)),
            ("路径", Array(c.chains.reversed()).joined(separator: " → ")),
        ] where !value.isEmpty {
            lines.append("\(label)：\(value)")
        }
        if let kind = c.failureKind {
            lines.append("\(ConcordConnectionFailure.label(for: kind))：\(c.failureMessage ?? "")")
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                detailHeader
                Picker("详情", selection: $tab) {
                    ForEach(visibleTabs, id: \.self) { tab in
                        Text(tabLabel(tab)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 4)
                if tab == .http && showHttpTab {
                    MitmView(connectionId: liveConnection.id)
                } else if tab == .timeline {
                    ConnectionTimelineView(
                        connection: liveConnection,
                        isLive: liveIsLive,
                        dnsEntries: resolvedDnsEntries,
                        exchanges: httpExchanges,
                        nodeDelayMs: nodeDelayMs,
                        pickedGroupType: pickedGroup?.type,
                        standingRuleIndex: standingRuleIndex,
                        // Upstream disables the HTTP step once the
                        // connection ended (capturing && !ended).
                        onOpenRequests: showHttpTab && liveIsLive ? { self.tab = .http } : nil
                    )
                } else {
                    overviewList
                }
            }
            .background(ConcordTheme.pageBackground)
            .overlay(alignment: .top) {
                if showRestartTip {
                    LiveApplyRestartBanner(isBusy: isRestartingVpn) {
                        Task { await restartVpn() }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
            }
            // v0.2.192 (C-10, upstream
            // tracker_selection.dart:52-56): the sheet title is
            // the host (ConnectionsView.detailTitle), not "连接详情".
            .navigationTitle(ConnectionsView.detailTitle(liveConnection))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // v0.2.192 (C-12, upstream
                // tracker_selection.dart:53-62): the ⋯ menu is a
                // bare icon in the sheet's top bar.
                ToolbarItem(placement: .topBarTrailing) {
                    // v0.2.219 (P4 F): the raw Menu label had no
                    // press feedback — UpstreamBarButtonMenu wraps
                    // it in UpstreamPressEffect (swell+tint).
                    UpstreamBarButtonMenu(systemName: "ellipsis", label: "更多操作") {
                        detailMenuItems(liveConnection)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        // v0.2.218 P2-6: toolbar text button — Tint.
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
            .alert("\(pendingMitmHostChange?.title ?? "确认")", isPresented: $showMitmHostConfirm) {
                Button("确定") {
                    if let change = pendingMitmHostChange,
                       let host = liveConnection.host {
                        applyMitmHostChange(change, host: host)
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(pendingMitmHostChange?.tip ?? "")
            }
            .alert("重启失败", isPresented: Binding(
                get: { restartError != nil },
                set: { if !$0 { restartError = nil } }
            )) {
                Button("好", role: .cancel) { UpstreamHaptics.tap() }
            } message: {
                Text(restartError ?? "")
            }
            .onChange(of: isGone) { _, gone in
                if gone { dismiss() }
            }
            .onChange(of: tab) { _, newTab in
                // Re-read the exchange count when the HTTP tab is
                // shown, so its label stays current (upstream
                // watches mitmExchangesProvider).
                if newTab == .http && showHttpTab {
                    Task {
                        if let list = try? await client.mitmExchanges(connection: connection.id) {
                            httpExchanges = list.result.exchanges
                        }
                    }
                }
            }
            // Load the DNS entries so the DNS 查询 row above can
            // resolve the connection's dnsQueries ids to domains,
            // plus the timeline's once-per-open inputs. Then keep
            // the detail live on the same 1 s poll as the page
            // (upstream TrackerSelectedDetail watches the log);
            // the poll stops when the sheet drops or closes.
            .task {
                await dnsStore.refresh()
                await loadTimelineSupport()
                if opensRequests && showHttpTab {
                    tab = .http
                }
                guard !isGone else { dismiss(); return }
                // v0.2.205: scroll-aware tick — same Task.sleep →
                // .default-mode Timer change as the page loop above:
                // the poll paused mid-scroll publishes no longer
                // land in a scroll frame.
                let tickTimer = Timer.publish(every: 1.0, on: .main, in: .default).autoconnect()
                for await _ in tickTimer.values {
                    guard !Task.isCancelled else { break }
                    // S-P16 (v0.2.249): foreground gate, like the
                    // Dashboard loop — the detail's 1 s poll used
                    // to keep refreshing in the background too.
                    guard TunnelManager.shared.isAppForeground else { continue }
                    guard TunnelManager.shared.isRunning || AppCore.shared.isRunning else { continue }
                    await connectionStore.refresh()
                    if isGone { break }
                }
            }
        }
    }

    /// A tab's label: the HTTP tab shows the exchange count when
    /// above zero (upstream tracker_info_detail.dart:288-293).
    private func tabLabel(_ tab: DetailTab) -> String {
        if tab == .http && !httpExchanges.isEmpty {
            return "HTTP 请求 \(httpExchanges.count)"
        }
        return tab.rawValue
    }

    /// The connection's DNS queries, newest first (upstream
    /// `_LinkedQueries.of`: the dns.watch log, newest first;
    /// DnsStore.entries is already newest-first).
    private var resolvedDnsEntries: [ConcordDnsEntry] {
        let ids = Set(liveConnection.dnsQueries)
        return dnsStore.entries.filter { ids.contains($0.dnsId) }
    }

    /// The group that picked this connection's node (upstream
    /// `groupsProvider.getGroup(chains[1])`).
    private var pickedGroup: ProxyGroup? {
        guard liveConnection.chains.count > 1 else { return nil }
        return proxyStore.groups.first { $0.name == liveConnection.chains[1] }
    }

    /// The picked node's last tested delay (upstream
    /// `delayProvider(proxyName: chains.first, testUrl:
    /// pickedBy?.testUrl)`), via the store's existing lookup.
    private var nodeDelayMs: Int32? {
        guard let group = pickedGroup, let node = liveConnection.chains.first else { return nil }
        return proxyStore.latency(forNodeNamed: node, inGroup: group)
    }

    /// Once when the detail opens (upstream `_standingRuleIndex`):
    /// verify the rule at `ruleIndex` is still the same rule
    /// (type + payload) against the current rule table, and fetch
    /// the MITM exchanges for the timeline's HTTP step. When the
    /// rule list cannot be read at all, the raw index is shown
    /// instead of hiding the number.
    private func loadTimelineSupport() async {
        guard !timelineSupportLoaded else { return }
        timelineSupportLoaded = true
        if let index = connection.ruleIndex {
            if let list = try? await client.ruleList() {
                let idx = Int(index)
                if idx >= 0, idx < list.rules.count,
                   list.rules[idx].type == (connection.rule ?? ""),
                   list.rules[idx].payload == (connection.rulePayload ?? "") {
                    standingRuleIndex = idx
                } else {
                    standingRuleIndex = nil
                }
            } else {
                standingRuleIndex = Int(index)
            }
        }
        if showHttpTab {
            if let list = try? await client.mitmExchanges(connection: connection.id) {
                httpExchanges = list.result.exchanges
            }
        }
    }

    /// Overview tab (upstream tracker_info_item.dart _buildOverview):
    /// path section (process / rule / per-hop chain), traffic
    /// summary with live speeds, MITM host action, address
    /// (GeoIP/ASN/remote destination).
    private var overviewList: some View {
        // The live connection, not the opening snapshot.
        let connection = liveConnection
        return List {
            Section("连接") {
                LabeledContent("域名", value: connection.host ?? "—")
                LabeledContent("目标", value: connection.destination)
                LabeledContent("来源", value: connection.source)
                LabeledContent("网络", value: connection.network.uppercased())
                LabeledContent("入站", value: connection.inboundType)
                LabeledContent("创建时间", value: connection.startFullText)
                if let process = connection.process {
                    LabeledContent("进程", value: process)
                }
                if let processPath = connection.processPath {
                    LabeledContent("进程路径", value: processPath)
                }
                if connection.mitm || connection.mitmRefused {
                    LabeledContent("MITM", value: connection.mitmRefused ? "已拒绝" : "已拦截")
                }
            }
            Section("路由") {
                LabeledContent("规则", value: ruleText(connection))
                LabeledContent("代理", value: connection.proxy ?? "—")
                LabeledContent("持续", value: ConcordFormat.duration(seconds: connection.durationSeconds))
                if liveIsLive {
                    // Upstream TrackerTrafficSummary shows live
                    // speeds while the connection is open.
                    LabeledContent("实时速度", value: ConcordFormat.rate(Int64(connection.upSpeed + connection.downSpeed)))
                }
                LabeledContent("上行", value: ConcordFormat.bytes(connection.upload))
                LabeledContent("下行", value: ConcordFormat.bytes(connection.download))
                if let dnsMode = connection.dnsMode, !dnsMode.isEmpty {
                    LabeledContent("DNS 模式", value: dnsMode)
                }
                if !connection.dnsQueries.isEmpty {
                    // Upstream 0c9788f: the dns.watch entries that
                    // gave out the destination's address, by their
                    // numeric id; resolved to domain + type when the
                    // DNS page has loaded them, bare #id otherwise.
                    LabeledContent("DNS 查询", value: dnsQueryText)
                }
                if let specialProxy = connection.specialProxy, !specialProxy.isEmpty {
                    LabeledContent("特殊代理", value: specialProxy)
                }
                if let specialRules = connection.specialRules, !specialRules.isEmpty {
                    LabeledContent("特殊规则", value: specialRules)
                }
            }
            if let failureKind = connection.failureKind {
                // Upstream 0c9788f: a failed dial only ever arrives
                // via the `ended` list (opened + closed in the same
                // delta, zero traffic) — see ConnectionStore.
                Section("拨号失败") {
                    LabeledContent("原因", value: ConcordConnectionFailure.label(for: failureKind))
                    if let message = connection.failureMessage, !message.isEmpty {
                        Text(message)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            // Upstream shows no timing or end sections in the
            // overview (the timing lives in the timeline; the end
            // reason lives in the timeline's status note).
            Section("地址") {
                if !connection.destinationGeoIp.isEmpty {
                    LabeledContent("目标 GeoIP", value: connection.destinationGeoIp.joined(separator: " "))
                }
                if let asn = connection.destinationAsn, !asn.isEmpty {
                    LabeledContent("目标 ASN", value: asn)
                }
                if let remote = connection.remoteDestination, !remote.isEmpty {
                    LabeledContent("远程目标", value: remote)
                }
                if !connection.sourceGeoIp.isEmpty {
                    LabeledContent("来源 GeoIP", value: connection.sourceGeoIp.joined(separator: " "))
                }
                if let asn = connection.sourceAsn, !asn.isEmpty {
                    LabeledContent("来源 ASN", value: asn)
                }
                if connection.destinationGeoIp.isEmpty && connection.destinationAsn == nil
                    && connection.remoteDestination == nil && connection.sourceGeoIp.isEmpty {
                    Text("核心未提供 GeoIP / ASN 信息。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            // The path (upstream tracker_info_detail.dart
            // TrackerPathSection): process row, rule row, then one
            // row per hop — group hops "代理组 · 类型", node hops
            // "代理节点 · 类型" + trailing delay ms.
            Section("路径") {
                if connection.process != nil || (connection.uid ?? 0) != 0 {
                    let processTitle: String = {
                        if let process = connection.process, !process.isEmpty { return process }
                        return "\(connection.uid ?? 0)"
                    }()
                    let uidSuffix: String = {
                        if let uid = connection.uid, uid != 0 { return " · UID \(uid)" }
                        return ""
                    }()
                    pathRow(title: processTitle, subtitle: "进程\(uidSuffix)")
                }
                pathRow(title: ruleText(connection), subtitle: "规则")
                ForEach(Array(connection.chains.reversed().enumerated()), id: \.offset) { _, name in
                    if let group = proxyStore.groups.first(where: { $0.name == name }) {
                        pathRow(title: name, subtitle: "代理组 · \(group.type)")
                    } else {
                        let type = proxyStore.groups.flatMap { $0.nodes }.first(where: { $0.name == name })?.type
                        let delay = name == connection.chains.first ? nodeDelayMs : nil
                        pathRow(title: name, subtitle: type.map { "代理节点 · \($0)" } ?? "代理节点", delayMs: delay)
                    }
                }
            }
            if let change = mitmHostChange(for: connection) {
                // Upstream tracker_mitm_host.dart MitmHostSection:
                // decrypt / exclude this host (confirm first) +
                // the refused-certificate footer.
                Section("HTTPS 解密") {
                    Button(change.title) {
                        pendingMitmHostChange = change
                        showMitmHostConfirm = true
                    }
                    // v0.2.218 P2-6: List section row — Ink.
                    .buttonStyle(UpstreamInkButtonStyle())
                    if connection.mitmRefused {
                        Text("客户端拒绝了证书")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if showHttpTab {
                Section {
                    NavigationLink("MITM 拦截记录（mitm.exchanges）") {
                        MitmView(connectionId: connection.id).modifier(FullScreenDragBack())
                    }
                    Text("断开调用 connection.close；拦截记录调用 mitm.exchanges，需要 MITM 已开启并正在捕获。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    /// One path row: title + subtitle, optional trailing delay.
    private func pathRow(title: String, subtitle: String, delayMs: Int32? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let delayMs, delayMs > 0 {
                Text("\(delayMs) ms")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    /// Rule with its matched payload (upstream TrackerRuleText:
    /// rule + rulePayload).
    private func ruleText(_ connection: LiveConnection) -> String {
        guard let rule = connection.rule else { return "—" }
        if let payload = connection.rulePayload, !payload.isEmpty {
            return "\(rule) (\(payload))"
        }
        return rule
    }

    /// The connection's DNS queries, resolved to domain + type
    /// against the DNS store when it has loaded them.
    private var dnsQueryText: String {
        liveConnection.dnsQueries.map { id in
            if let entry = dnsStore.entries.first(where: { $0.dnsId == id }) {
                return "#\(id) \(entry.domain) \(entry.type)"
            }
            return "#\(id)"
        }.joined(separator: " · ")
    }
}

/// The MuYu bottom floating search bar (v0.2.68): a rounded bar
/// with a magnifier + TextField, overlaid at the bottom of the
/// sheet list. Drives the store's searchText, same as the page's
/// docked pill does.
private struct ConnectionFloatingSearchBar: View {
    @Binding var text: String
    let prompt: String
    /// Runs on submit (return key): the HTTP segment re-queries.
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20))
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .font(.footnote)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { onSubmit?() }
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(UpstreamTintButtonStyle())
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(ConcordTheme.cardBackground, in: Capsule())
        .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 2)
        .padding(.horizontal, 16)
        // v0.2.219: 16, not 12 — upstream
        // BottomInsetScope.dockedSearchMargin is 16, same as the
        // page-mode DockedSearchBar.
        .padding(.bottom, 16)
    }
}
