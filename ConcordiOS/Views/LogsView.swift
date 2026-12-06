import SwiftUI
import Combine // v0.2.205: Timer.publish / .values for the scroll-aware ticks
import UIKit

// MARK: - Logs (FlClash: LogsView, lib/views/logs.dart)
// FlClash logs page: level filter, search, auto-scroll and export
// (no clear button — the rows come from the extension snapshot, so
// clearing the in-memory list would only fake it). Backed by Concord
// log.watch (stream of LogEntry) and core.lastWarnings.
//
// v0.2.139: upstream has NO Events page at all — the 日志/事件 segment
// is deleted (user reversal 2026-11-27 ~00:12, "三处都改回上游的样子").
// This is now the Logs-only page. The EventStore class and the
// events.watch stream stay for the script-notification banner
// (ScriptNotificationBanner) and Dashboard refreshes; only the tab
// UI and its store API are gone.

/// Scroll offset of the Logs list's content (v0.2.241): the
/// LazyVStack's top edge in the ScrollView's own coordinate space.
/// At rest it is 0; scrolling down toward older logs drives it
/// negative. The page follows the newest (live feed) while the
/// offset stays within 8pt of the top, and pauses the feed once
/// the user scrolls further — upstream ScrollToEndBox +
/// autoScrollToEnd (logs.dart), which never prepends rows into a
/// list the user is scrolling.
private struct LogsScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct LogsView: View {
    @EnvironmentObject private var logStore: LogStore
    @EnvironmentObject private var client: ConcordClient
    @EnvironmentObject private var connectionStore: ConnectionStore
    @EnvironmentObject private var settingsStore: SettingsStore
    @State private var exportError: String?
    @State private var showExportError = false
    @State private var showExportSuccess = false
    @State private var exportedFileName: String?
    /// The log row tapped for its detail sheet (C8).
    @State private var selectedEntry: ConcordLogEntry?
    /// Saved VPN snapshots are opt-in diagnostics, never live core log rows.
    @State private var showVPNDiagnostics = false
    /// Persisted diagnostics (v0.2.40): AppCore writes the boot
    /// report and the last delay-test report to disk; they do not
    /// need the tunnel running, so the Logs page shows them while
    /// the VPN is off and the live list is empty.
    @State private var bootReport: String?
    @State private var delayReport: String?
    /// v0.2.139 (L-D6): the one-time scroll that opens the page at
    /// the newest row. v0.2.239 (L2-scroll) removed the
    /// `.defaultScrollAnchor(.top)` that used to pin the list —
    /// it fought the user's scroll (see below); this flag only
    /// covers the first population.
    @State private var didInitialScroll = false
    /// v0.2.241: whether the list follows the newest (live feed).
    /// Set from the scroll-offset reader below; synced to the
    /// store via setFollowing — while false, refresh() holds new
    /// rows instead of prepending them into the scrolled list.
    @State private var isFollowing = true
    /// v0.2.234: the filter popup is custom (see LogFilterPopup
    /// below) — the native Menu closes on pick and cannot toggle
    /// a level off.
    @State private var showFilterPopup = false
    /// S-P13 (v0.2.249): the transient note shown after a
    /// log-level change — applyGeneralToCore's message, which the
    /// page never displayed before, so a VPN-off change looked
    /// like nothing happened. Auto-hidden by token, like the
    /// Requests page's DNS toast.
    @State private var logLevelNotice: String?
    @State private var logLevelNoticeToken = 0

    /// v0.2.234: upstream RecordFeedList(reverse: true) shows the
    /// newest log FIRST. LogStore keeps entries oldest-first, so
    /// the view reverses the filtered list for display (the store
    /// itself is untouched — it belongs to another file).
    private var displayedEntries: [ConcordLogEntry] {
        Array(logStore.filtered.reversed())
    }

    var body: some View {
        // No NavigationStack here on purpose: this page is pushed
        // from the Tools tab, whose stack provides the navigation bar.
        // v0.2.63: the page background is a full-screen layer
        // behind the VStack. IMG_1195 showed a ~244pt white gap
        // ABOVE the search box on the Events tab (the Logs tab has
        // none) — the gap sits outside the VStack, so the VStack's
        // own background never paints it and the window behind it
        // is white. A full-screen background makes any such gap
        // the page gray instead of white. The VStack is pinned to
        // the top. (The VStack's children keep their old
        // indentation; only the wrap is new.)
        // v0.2.165 (B): the search is a bottom docked pill now
        // (see the end of this ZStack) — the old permanent top
        // search row (v0.2.62) is deleted; the binding is unchanged
        // ($logStore.searchText), so filtering is unchanged.
        ZStack(alignment: .bottom) {
            ConcordTheme.pageBackground
                .ignoresSafeArea()
            VStack(spacing: 0) {
                if client.mode == .sample {
                    HStack {
                        SampleDataBadge()
                        Text("日志为示例数据")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 6)
                }
                // Upstream (logs.dart, mobile): no permanent level
                // row — the filter lives in the bar menu and only
                // an ACTIVE filter shows as a removable chip under
                // the bar (Scaffold keywords strip).
                // v0.2.233: chip 36pt tall, subheadline emphasized,
                // L16/R12 padding, plain × glyph (was footnote +
                // xmark.circle.fill, h10/v5); lowercase level name.
                if logStore.levelFilter != .all {
                    HStack {
                        // v0.2.234: chip text↔× gap is 6pt
                        // (reaudit-v2: was 4).
                        HStack(spacing: 6) {
                            Text(logStore.levelFilter.rawValue.lowercased())
                            Button { logStore.levelFilter = .all } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(UpstreamTintButtonStyle())
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.leading, 16)
                        .padding(.trailing, 12)
                        .frame(height: 36)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 4)
                }

                // v0.2.239 (L4): the core.lastWarnings card is
                // deleted — upstream logs.dart has no such UI and
                // the video shows none (user video f_006/f_008,
                // "全部帮我修复"). The same warning text stays
                // visible as log rows, and `warnings` is still
                // fetched for the export file (LogStore).

                // Only real, filtered core rows determine the ordinary empty state.
                // Saved VPN snapshots remain available from More → VPN 诊断.
                if logStore.filtered.isEmpty {
                    // The user asked for this order explicitly
                    // (v0.2.49, IMG_1165): the diagnostic cards
                    // sit right under the filters and the
                    // "暂无日志" block goes at the BOTTOM, after
                    // them — not in the middle of the page.
                    // (Upstream FlClash logs.dart shows its empty
                    // state where the list would be, i.e. at the
                    // top; this order is an intentional deviation
                    // — the diagnostics are ours-only content and
                    // the user wants the text at the top.)
                    ScrollView {
                        persistedDiagnosticsView
                        compactEmptyStateView
                    }
                    // v0.2.66: tab-bar clearance for pushed pages.
                    // v0.2.165 (B): 64 for the docked search pill (16 + 48).
                    .contentMargins(.bottom, ConcordTheme.dockedSearchContentInset)
                } else {
                    ScrollViewReader { proxy in
                        ZStack(alignment: .trailing) {
                            // v0.2.233: one separate 24-radius card
                            // per log (8pt gaps), replacing the
                            // insetGrouped List. v0.2.234: the list
                            // is newest-first (displayedEntries),
                            // so the anchoring + the floating
                            // scrollbar follow the TOP end (below).
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 8) {
                                    ForEach(displayedEntries) { entry in
                                        LogRowView(entry: entry, selectedEntry: $selectedEntry)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.top, 8)
                                // v0.2.66: tab-bar clearance for pushed pages.
                                // v0.2.165 (B): 64 for the docked search pill (16 + 48).
                                .padding(.bottom, ConcordTheme.dockedSearchContentInset)
                                // v0.2.241: scroll-offset reader — the
                                // stack's top edge in the ScrollView's
                                // coordinate space (0 at rest, negative
                                // once scrolled down). See
                                // LogsScrollOffsetKey.
                                .background {
                                    GeometryReader { geo in
                                        Color.clear
                                            .preference(key: LogsScrollOffsetKey.self, value: geo.frame(in: .named("logsScroll")).minY)
                                    }
                                }
                            }
                            .coordinateSpace(name: "logsScroll")
                            .scrollIndicators(.hidden)
                            // v0.2.241: follow the newest only while
                            // the list sits at the top (offset within
                            // 8pt); scrolling further pauses the live
                            // feed (see LogStore.setFollowing).
                            .onPreferenceChange(LogsScrollOffsetKey.self) { minY in
                                isFollowing = minY >= -8
                            }
                            .onChange(of: isFollowing) { _, following in
                                logStore.setFollowing(following)
                            }
                            // v0.2.234: upstream's `reverse: true`
                            // (RecordFeedList) — the newest log is
                            // FIRST. v0.2.139 had this backwards
                            // (.bottom, newest last). The one-time
                            // scroll below covers the first
                            // population.
                            // v0.2.239 (L2-scroll): `.defaultScrollAnchor(.top)`
                            // is REMOVED. It was meant to pin new
                            // rows at the top (SwiftUI's equivalent
                            // of FollowEndScrollPhysics), but with
                            // the 1 s poll prepending rows it
                            // fights the user's scroll: a refresh
                            // landing mid-deceleration adjusts the
                            // offset and kills the flick, so the
                            // list feels frozen and "往下滑不了"
                            // (user video, 238). Without the anchor
                            // the list scrolls freely — a prepend
                            // only shifts the visible rows by one
                            // row height, never yanks to the top —
                            // and the one-time scroll still opens
                            // the page at the newest row. (No
                            // main-thread block, scroll lock, or
                            // blocking RPC was found in code:
                            // logEntries is async on both paths,
                            // refresh is async + change-only, the
                            // merge runs detached, and
                            // didInitialScroll is @State-guarded.)

                            .onAppear { scrollToNewestOnce(proxy) }
                            .onChange(of: logStore.filtered.count) { _, _ in
                                scrollToNewestOnce(proxy)
                            }
                            // v0.2.139 (L-M3): floating scrollbar
                            // with a time hint (upstream
                            // FloatingScrollbar + hintBuilder).
                            // v0.2.167: the 166 .frame(maxWidth:
                            // .infinity, alignment: .trailing) was a
                            // no-op — the GeometryReader inside
                            // already fills this ZStack, so the
                            // alignment never reached the strip (the
                            // thumb stayed at the LEFT edge, IMG_1421).
                            // The strip is now pinned by explicit
                            // .position inside the scrollbar itself.
                            if !logStore.filtered.isEmpty {
                                LogsFloatingScrollbar(entries: displayedEntries, proxy: proxy)
                            }
                        }
                    }
                }
            }
            .padding(.top, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // v0.2.165 (B): docked search pill, replacing the old
            // top search row; same $logStore.searchText binding.
            // v0.2.234: Logs-local docked search — the shared
            // DockedSearchBar lives in DesignSystem.swift (owned
            // by the parallel agent in this batch), and its
            // in-use affordance is still the "取消" text button.
            // This copy is the same capsule, but the in-use
            // affordance is a × glyph (upstream scaffold.dart).
            LogsDockedSearchBar(text: $logStore.searchText, prompt: "搜索")
                .padding(.horizontal, 16)
                .padding(.bottom, ConcordTheme.dockedSearchBottomMargin)
        }
        // v0.2.234: custom filter popup, anchored top-trailing
        // under the bar (video reaudit-v2 frame_05). The
        // near-transparent scrim dismisses on tap-outside; the
        // popup itself stays open across picks (see
        // LogFilterPopup) and re-tapping the filter button
        // toggles it closed. Leaving the page closes it too.
        .overlay(alignment: .topTrailing) {
            if showFilterPopup && !logStore.entries.isEmpty {
                ZStack(alignment: .topTrailing) {
                    Color.black.opacity(0.001)
                        .onTapGesture { showFilterPopup = false }
                    // v0.2.239 (L7): the popup's right edge
                    // aligns with the FILTER button's right edge
                    // (video reaudit-v2 frame_10, ~81% of screen
                    // width), not the screen edge — the old
                    // trailing 12 put it ~60pt too far right.
                    LogFilterPopup(levels: filterLevels, levelFilter: $logStore.levelFilter)
                        .padding(.top, 8)
                        .padding(.trailing, 72)
                }
                // v0.2.239 (L8): reveal animation — upstream
                // opens the filter popup with a circular reveal
                // from the filter button; SwiftUI has no circular
                // reveal, so this scales + fades from the
                // top-trailing anchor (the button's corner), the
                // closest native equivalent.
                .transition(.scale(scale: 0.85, anchor: .topTrailing).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: showFilterPopup)
        .onDisappear { showFilterPopup = false }
        // v0.2.63: the keyboard must not shift this page. The gap
        // in IMG_1195 is ~244pt tall — about a keyboard tall — and
        // only on the Events tab, so the likeliest cause is the
        // keyboard pushing the page down and the layout getting
        // stuck. The search box sits at the top, so the keyboard
        // never covers it anyway.
        .ignoresSafeArea(.keyboard)
            .background(ConcordTheme.pageBackground)
            // v0.2.159: upstream nav bar (circular icon-only back
            // button + 17pt semibold left title). The log-level
            // picker relocation is already done: the "日志等级"
            // submenu below writes SettingsStore.logLevel, matching
            // upstream logs.dart:76-100.
            .upstreamNavBar(title: "日志")
            .toolbar {
                // v0.2.233: the filter button is ALWAYS visible
                // while logs exist (upstream logs.dart:148-152 —
                // shown when filter options exist, not only when
                // one is active). White circle, bare filter glyph
                // (no .circle). The popup offers all levels,
                // lowercase, under a "筛选" header, with no "全部" —
                // clearing is via the active-filter chip's × or
                // re-tapping the selected level (v0.2.234 toggle).
                // v0.2.241: the gate is back to raw entries
                // non-empty — the popup now lists ALL levels, so
                // "options exist" is always true and no longer
                // gates anything (v0.2.239's presentLevels gate
                // is deleted with presentLevels).
                if !logStore.entries.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        // v0.2.234: a plain bar button toggling the
                        // custom popup (overlay above) — the native
                        // Menu closed on pick and could not toggle
                        // a level off (re-audit item 3). Same white
                        // circle + filter glyph as v0.2.233.
                        UpstreamBarButton(systemName: "line.3.horizontal.decrease", label: "筛选", whiteCircle: true) {
                            showFilterPopup.toggle()
                        }
                    }
                }
                // v0.2.233: ⋮ is a white circle with VERTICAL dots
                // (Android/MuYu). Keep export and the core-level submenu;
                // VPN 诊断 is an opt-in entry for our saved snapshots.
                // v0.2.239 (L1): `ellipsis.vertical` does not
                // render on iOS 17.6.1 (empty white circle,
                // IMG_1620) — a rotated `ellipsis` is the same
                // vertical ⋮ and renders everywhere.
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamBarButtonMenu(systemName: "ellipsis", label: "更多", whiteCircle: true, glyphRotation: 90) {
                        Button { UpstreamHaptics.tap(); exportLogFile() } label: {
                            Label("导出日志", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            UpstreamHaptics.tap()
                            showVPNDiagnostics = true
                        } label: {
                            Label("VPN 诊断", systemImage: "stethoscope")
                        }
                        // v0.2.86 (item 9): upstream logs.dart
                        // _buildMenuItems puts the CORE log level
                        // in the same bar menu as a submenu
                        // (label = logLevel, subtitle = current
                        // level, checked row = active option) and
                        // writes it via patchClashConfig. This
                        // submenu mirrors it: same label
                        // ("日志等级", arb/intl_zh.arb:122) and
                        // same option names (LogLevel raw values
                        // = Dart enum .name). Unlike the filter
                        // above (display-only, LogStore), a pick
                        // here writes SettingsStore.logLevel —
                        // the .onChange below saves it and
                        // patches the running core. Upstream
                        // default is error; ours is already .error
                        // too (SettingsStore.swift:68 — the "ours
                        // stays info" comment was stale).
                        // v0.2.240: plain option Buttons — the
                        // old header HStack + Divider + Picker
                        // rendered as 4 ghost rows in one panel
                        // (IMG_1632): SwiftUI flattens a Menu
                        // content's container views into separate
                        // rows (the header's sliders / 日志等级 /
                        // error / ⌄ each became a row), and the
                        // Picker inlined its options in the same
                        // panel. Upstream logs.dart _buildMenuItems:
                        // the submenu is just the 5 LogLevel
                        // options, checked on the current one
                        // (video reaudit-v2 frame_42: header row +
                        // debug/info/warning/error ✓/silent, check
                        // trailing). The label below (sliders +
                        // 日志等级 + current level) stays — it is
                        // the submenu row, rendered as one row.
                        Menu {
                            ForEach(LogLevel.allCases) { level in
                                Button {
                                    settingsStore.logLevel = level
                                } label: {
                                    HStack {
                                        Text(level.rawValue)
                                        Spacer()
                                        if settingsStore.logLevel == level {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 14, weight: .semibold))
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 20))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("日志等级")
                                        .font(.subheadline)
                                    Text(settingsStore.logLevel.rawValue)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                // No clear button: the old trash button only
                // emptied the in-memory list and the rows came
                // back on the next refresh from the extension
                // snapshot (audit B27). FlClash has no clear
                // button either — only export.
                // v0.2.192 (L3): no refresh button either —
                // upstream has none (the log is a live stream)
                // and neither do we need one: the .task below
                // polls LogStore.refresh() every 1 s while this
                // page is visible, and pull-to-refresh
                // (.refreshable) is the manual path.
            }
            // v0.2.86 (item 9): the log-level submenu above writes
            // SettingsStore.logLevel; persist it (UserDefaults +
            // general.json, so the extension picks it up at the
            // next VPN start) and patch the running core — the
            // same save + applyGeneralToCore pair the Settings
            // page's "应用通用设置到核心" button uses, and the
            // same .onChange pattern DashboardView uses for mode.
            // With the VPN off applyGeneralToCore returns early
            // by design (it guards on TunnelManager.isRunning),
            // so the level is only saved then. The result is shown
            // as a transient note below (S-P13): with the VPN off
            // the note says the level applies at the next VPN
            // start, and when the in-app core is the log source
            // it adds that the running in-app core keeps the old
            // level until then — patching the in-app core directly
            // is not possible from here (AppCore exposes no
            // log-level patch; its sendRequest is private).
            .onChange(of: settingsStore.logLevel) { _, _ in
                UpstreamHaptics.tap()
                settingsStore.save()
                Task {
                    await settingsStore.applyGeneralToCore()
                    var notice = settingsStore.generalApplyMessage
                    if !TunnelManager.shared.isRunning, AppCore.shared.isRunning,
                       let message = notice {
                        notice = message + "（当前应用内核心仍用旧等级）"
                    }
                    logLevelNotice = notice
                    let token = logLevelNoticeToken + 1
                    logLevelNoticeToken = token
                    try? await Task.sleep(for: .seconds(4))
                    if logLevelNoticeToken == token { logLevelNotice = nil }
                }
            }
            .sheet(isPresented: $showVPNDiagnostics) {
                VPNDiagnosticsSheet(entries: logStore.vpnDiagnosticEntries)
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $selectedEntry) { entry in
                LogEntryDetailView(entry: entry)
                    // Ours-only detail view (no upstream detail):
                    // stays a sheet, with the upstream snap detents
                    // [9/16, 0.9] and a drag handle.
                    .presentationDetents([.fraction(0.5625), .fraction(0.9)])
                    .presentationDragIndicator(.visible)
            }
            // Upstream _handleExport writes the file to disk, then
            // showAlert "exportSuccess" (logs.dart:115-128) — no
            // share sheet.
            .alert("导出成功", isPresented: $showExportSuccess) {
                Button("好", role: .cancel) { UpstreamHaptics.tap() }
            } message: {
                Text("日志已保存到「文件」：\(exportedFileName ?? "")")
            }
            .alert("导出失败", isPresented: $showExportError) {
                Button("好", role: .cancel) { UpstreamHaptics.tap() }
            } message: {
                Text(exportError ?? "未知错误")
            }
            .refreshable {
                loadPersistedReports()
                await logStore.refresh()
            }
            // Live feed (audit B26/B35): poll every 1 s like
            // FlClash, only while this page is visible. The old
            // `guard TunnelManager.isRunning` stopped all
            // polling with the VPN off — but the app core runs (and
            // logs) without the tunnel, so LogStore.refresh() now
            // reads the app core's log.watch buffer when it is up
            // and no-ops when neither core runs (Issue 2).
            .task {
                loadPersistedReports()
                // v0.2.239 (L2): the initial refresh must NOT gate
                // the 1 s poll loop. If the first call hangs (e.g.
                // on a lock-stuck core, up to the 60 s watch
                // timeout), the loop never started and the page
                // looked dead — no rows, no spinner — until the
                // timeout. The refresh runs as a child task; the
                // loop starts immediately. The refreshInFlight
                // guard keeps the two from overlapping. (No
                // definite main-thread block was found in code —
                // this removes the gating, it does not claim a
                // root cause.)
                if logStore.entries.isEmpty {
                    Task { await logStore.refresh() }
                }
                // v0.2.205: scroll-aware tick — the poll used to
                // sleep on Task.sleep, which is not run-loop aware:
                // it fired mid-scroll and published (log refresh)
                // straight into a scroll frame. A .default-mode
                // Timer only fires when the run loop is in the
                // default mode, so the tick pauses while scrolling
                // and fires once on release — the same v0.2.193
                // treatment as the TrafficStore timer.
                let tickTimer = Timer.publish(every: 1.0, on: .main, in: .default).autoconnect()
                for await _ in tickTimer.values {
                    guard !Task.isCancelled else { break }
                    // S-P16 (v0.2.249): foreground gate, like the
                    // Dashboard loop (TunnelManager.isAppForeground)
                    // — the 1 s poll used to keep reading snapshots
                    // in the background.
                    guard TunnelManager.shared.isAppForeground else { continue }
                    await logStore.refresh()
                }
            }
            // S-P13 (v0.2.249): the transient log-level note (see
            // logLevelNotice above).
            .overlay(alignment: .top) {
                if let logLevelNotice {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.secondary)
                        Text(logLevelNotice)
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
            .animation(.easeOut(duration: 0.25), value: logLevelNotice)
    }

    /// Opens the page at the newest row, once: the first time the
    /// list is populated (or on appear when it already holds rows).
    /// v0.2.234: the newest row is now displayedEntries.first
    /// (newest-on-top), scrolled to anchor .top. Deferred to the
    /// next runloop (v0.2.82: never scroll synchronously inside
    /// onChange/layout).
    private func scrollToNewestOnce(_ proxy: ScrollViewProxy) {
        guard !didInitialScroll, let first = displayedEntries.first else { return }
        didInitialScroll = true
        DispatchQueue.main.async {
            proxy.scrollTo(first.id, anchor: .top)
        }
    }

    /// Reads the persisted diagnostics AppCore wrote to disk
    /// (boot report + last delay-test report). They do not need
    /// the tunnel running, so the Logs page can show them while
    /// the VPN is off and the live list is empty.
    private func loadPersistedReports() {
        bootReport = AppCore.lastBootReportText()
        delayReport = AppCore.lastDelayTestReportText()
    }

    /// Compact bounded empty state (FlClash NullStatus): a small
    /// icon + two lines, fixed height — the diagnostics below sit
    /// right under the filters instead of a giant gap.
    private var compactEmptyStateView: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.text")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("暂无日志")
                .font(.headline)
            Text("日志级别或搜索条件可能过滤掉了全部条目")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    /// Persisted diagnostics (v0.2.40): when the live list is
    /// empty — no core running, or the level/search filter hides
    /// every row — show the reports AppCore already wrote to disk
    /// ABOVE the compact empty state (v0.2.49: the user wants the
    /// text right under the filters, the empty block at the
    /// bottom), instead of a blank page.
    /// "暂无记录" when a report was never written.
    @ViewBuilder
    private var persistedDiagnosticsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            diagnosticsBlock(title: "应用内核心启动诊断", text: bootReport)
            diagnosticsBlock(title: "最近一次测速诊断", text: delayReport)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func diagnosticsBlock(title: String, text: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
            if let text = text, !text.isEmpty {
                Text(text)
                    .font(.system(.caption2, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
            } else {
                Text("暂无记录")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// Writes the bundled log export to a .txt file in Documents
    /// (visible in the Files app) and shows a success dialog.
    /// Upstream _handleExport (logs.dart:115-128): write to disk,
    /// then showAlert "exportSuccess" — no share sheet.
    private func exportLogFile() {
        do {
            // Connection diagnostics for the export (v0.2.60):
            // failed dials + recently ended connections.
            logStore.connectionDiagnosticText = connectionStore.diagnosticExportText
            let tmpURL = try logStore.exportLogFile()
            if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let dest = docs.appendingPathComponent(tmpURL.lastPathComponent)
                if FileManager.default.fileExists(atPath: dest.path) {
                    try? FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.moveItem(at: tmpURL, to: dest)
                exportedFileName = dest.lastPathComponent
            } else {
                exportedFileName = tmpURL.lastPathComponent
            }
            showExportSuccess = true
        } catch {
            exportError = error.localizedDescription
            showExportError = true
        }
    }

    /// Levels offered by the filter popup (v0.2.241): every
    /// filterable level — debug/info/warning/error — not just the
    /// ones present in the loaded logs. Upstream record_filter.dart
    /// offer() only provides values the loaded logs take, so debug
    /// never appeared while the core's default level is error; the
    /// user asked for debug to be listed, so the full list wins over
    /// upstream here. Picking a level with no rows shows the empty
    /// state. "全部" is not offered; clearing is via the
    /// active-filter chip's × or re-tapping the selected level.
    /// LogLevelFilter has no silent (the ⋮ submenu's core level
    /// does — that one is untouched).
    private var filterLevels: [LogLevelFilter] {
        LogLevelFilter.allCases.filter { $0 != .all }
    }

    /// One core log row. C8: a row opens its detail sheet (full
    /// text, selectable, with copy); VPN snapshots use a separate
    /// read-only sheet so they never open a nested detail sheet.
    /// L-D3: the level pill is tappable and adds a level filter,
    /// like upstream (logs.dart:256-259); tapping the rest of the
    /// row opens the detail sheet.
    ///
    /// v0.2.128 item 4: the row was a Button containing a nested
    /// Button (the level pill). A Button inside a Button makes the
    /// List mis-measure the cell height, so multi-line rows
    /// overlapped and the text garbled (video 1). The row is now
    /// a plain HStack with an onTapGesture (detail) and the pill
    /// is the only Button (level filter).
    ///
    /// v0.2.216 P1-11: the row still is NOT a Button — the nested
    /// Button trap above still applies — but it now shows the same
    /// Ink state layer a Button + UpstreamInkButtonStyle would.
    /// The pill keeps its Tint button style. The Ink corners are
    /// 24pt, the card's radius (v0.2.233: was 10pt, the
    /// insetGrouped cell's radius).
    /// v0.2.242: the press used to be tracked with a simultaneous
    /// zero-distance SwiftUI DragGesture (the row's onTapGesture
    /// and the pill Button still fired) — but on iOS 17 that drag
    /// recognises at touch-down on EVERY row and claims the touch
    /// before the ScrollView's pan can start tracking, so dragging
    /// the list did nothing at all and only the scrollbar's
    /// proxy.scrollTo could move it (user: "只能边上滑条滑动",
    /// "整个屏幕任何地方都可以滑动"). Upstream has no drag on its
    /// rows at all (logs.dart LogItem: RecordListItem onTap +
    /// RecordLabel onPressed — tap-only, InkWell splash). The
    /// press is now tracked at the UIKit level with
    /// PressTrackerView (DesignSystem.swift): a zero-duration
    /// UILongPressGestureRecognizer with simultaneous recognition
    /// and cancelsTouchesInView false, which coexists with the
    /// scroll view's pan the way UIControl presses do — the same
    /// mechanism 241 used for the ⋮ Menu label. The 150 ms reveal
    /// timer (G0-2) and the >10pt scroll-cancel
    /// (allowableMovement) keep the exact old behaviour; the
    /// overlay uses the style's exact values (label @ 10%,
    /// easeInOut 200 ms in, linear 200 ms out).
    private struct LogRowView: View {
        let entry: ConcordLogEntry
        @Binding var selectedEntry: ConcordLogEntry?
        @EnvironmentObject private var logStore: LogStore
        @State private var pressed = false
        /// UIKit press tracking (v0.2.242): true from touch-down
        /// until lift-off or a move past 10pt (the scroll-cancel).
        /// Drives the 150 ms reveal timer below; the ScrollView's
        /// pan is untouched because the tracker recognises
        /// simultaneously with it.
        @State private var tracking = false
        /// Pending 150 ms press-reveal timer (v0.2.234, G0-2).
        @State private var pressRevealWorkItem: DispatchWorkItem?

        /// Cancels a pending press reveal (scroll / lift-off /
        /// disappear before the 150 ms elapsed).
        private func cancelPressReveal() {
            pressRevealWorkItem?.cancel()
            pressRevealWorkItem = nil
        }

        var body: some View {
            // v0.2.233: one separate card per log (radius 24,
            // padding 16/10/16/12, 6pt header–body gap). The header
            // line is timestamp LEFT + level chip immediately
            // right of it (upstream RecordHeader:
            // [RecordTimestamp, RecordLabel], left-aligned, no
            // Spacer); the fixed 64pt time column is gone.
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(Self.fullDateTime(entry.time))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button {
                        // "WARN" and "WARNING" are the same level.
                        let level = entry.level.uppercased() == "WARN" ? "WARNING" : entry.level.uppercased()
                        if let filter = LogLevelFilter(rawValue: level) {
                            logStore.levelFilter = filter
                        }
                    } label: {
                        Text(displayLevel(entry.level))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(levelColor(entry.level).opacity(0.15), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .foregroundStyle(levelColor(entry.level))
                    }
                    // P2-9 (v0.2.218): the level pill is an ink TonalChip
                    // (the × button in the filter chip above stays Tint).
                    // v0.2.234: 150 ms reveal delay (list row, G0-2)
                    // and cornerRadius 8, the chip's own radius.
                    .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 8, revealDelay: .milliseconds(150)))
                }
                // v0.2.128 item 4: the body takes its ideal height, so
                // the List cannot compress a multi-line row into a
                // single-line cell (the overlap in video 1). The width
                // stays flexible so the text wraps to the row.
                logBody(entry)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 16)
            .padding(.top, 10)
            .padding(.trailing, 16)
            .padding(.bottom, 12)
            // v0.2.239 (L3): force full width — the LazyVStack
            // is .leading-aligned and the row sized to its
            // content, so short messages got narrow cards
            // (IMG_1620). Upstream cards are all full width.
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(Rectangle())
            .overlay {
                Color(.label)
                    .opacity(pressed ? 0.1 : 0)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .allowsHitTesting(false)
            }
            .animation(pressed ? .easeInOut(duration: 0.2) : .linear(duration: 0.2), value: pressed)
            // v0.2.242: press tracking at the UIKit level — see the
            // LogRowView header comment. The tracker overlay is a
            // transparent UIView whose zero-duration long-press
            // recogniser fires .began on touch-down and
            // .ended/.cancelled/.failed on lift-off or a move past
            // 10pt (the scroll-cancel); it recognises simultaneously
            // with the ScrollView's pan and never cancels touches,
            // so dragging anywhere on the list scrolls it (upstream
            // LogItem has no drag on its rows). The 150 ms reveal
            // (G0-2) and the tap-up flash below are unchanged.
            .overlay {
                PressTrackerView(pressed: $tracking)
            }
            .onChange(of: tracking) { _, nowTracking in
                if nowTracking {
                    if !pressed && pressRevealWorkItem == nil {
                        // v0.2.234 (G0-2): upstream reveals the
                        // press layer 150 ms after touch-down in
                        // lists, so a scroll that starts on the row
                        // never flashes the highlight. A real tap
                        // still shows it (the tap lands after the
                        // delay); a scroll past 10pt or lift-off
                        // cancels it first (tracking goes false).
                        let workItem = DispatchWorkItem { pressed = true }
                        pressRevealWorkItem = workItem
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: workItem)
                    }
                } else {
                    cancelPressReveal()
                    pressed = false
                }
            }
            .onTapGesture {
                UpstreamHaptics.tap()
                selectedEntry = entry
                // Quick tap (< 150 ms): the reveal timer never
                // fired, so flash the highlight briefly on tap-up
                // — upstream shows its splash on release too. A
                // hold already shows it via the timer above.
                pressed = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    pressed = false
                }
            }
            .onDisappear {
                cancelPressReveal()
                pressed = false
            }
            .id(entry.id)
        }

        /// Parsed route body (L-M2, upstream logs.dart _LogBody):
        /// destination as the title, the error in the error colour,
        /// `rule → proxy`, and the tag/source line. A line that does not
        /// match the route/dial patterns falls back to the raw text.
        /// (Moved here from LogsView with the row — it uses no
        /// LogsView state.)
        @ViewBuilder
        private func logBody(_ entry: ConcordLogEntry) -> some View {
            let payload = LogPayload.parse(entry.text)
            if let route = payload.route {
                // v0.2.239 (L12): upstream _LogBody is ONE
                // TextSpan — destination / error / rule → proxy /
                // source in a single text, natural line height, no
                // per-line truncation. See routeText below.
                routeText(payload: payload, route: route, level: entry.level)
            } else {
                // v0.2.233 correction: the message is one TextSpan
                // with line breaks — no added spacing between lines
                // and no truncation (upstream shows the full text).
                VStack(alignment: .leading, spacing: 0) {
                    Text(payload.message)
                        .font(.subheadline)
                    if !payload.tag.isEmpty {
                        Text(payload.tag)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }

        /// The route body as ONE Text (v0.2.239, L12): upstream
        /// _LogBody is a single TextSpan — each segment keeps its
        /// own font/colour, lines break on "\n", nothing
        /// truncates. SwiftUI Text concatenation is the same
        /// single text view (the old VStack of 4 Texts added
        /// 2pt gaps and cut long lines off at 1–2 lines).
        private func routeText(payload: LogPayload, route: LogPayload.Route, level: String) -> Text {
            var text = Text(route.destination)
                .font(.subheadline)
                .fontWeight(.semibold)
            if !route.error.isEmpty {
                // The error line follows the log level (warning →
                // orange, error → red), not a hardcoded red.
                text = text + Text("\n\(route.error)")
                    .font(.subheadline)
                    .foregroundStyle(levelColor(level))
            }
            let rulePart: Text = route.rule.isEmpty
                ? Text("")
                : Text(route.rule)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    + Text(" → ")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            text = text + Text("\n") + rulePart
                + Text(route.proxy)
                .font(.footnote)
                .fontWeight(.semibold)
                .foregroundStyle(ConcordTheme.accent)
            let sourceText = [payload.tag, route.source, route.sourceDetail]
                .filter { !$0.isEmpty }.joined(separator: "  ·  ")
            if !sourceText.isEmpty {
                text = text + Text("\n\(sourceText)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            return text
        }

        /// Lowercase display level ("warn" → "warning", like the
        /// filter mapping above). Upstream shows lowercase names.
        private func displayLevel(_ level: String) -> String {
            level.uppercased() == "WARN" ? "warning" : level.lowercased()
        }

        /// Full date-time for the header ("2026-11-26 23:15:29"):
        /// DateFormatter setup is expensive, so one instance serves
        /// every call (main thread only — all callers are view code).
        private static let fullDateTimeFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            return formatter
        }()

        private static func fullDateTime(_ epochMillis: Int64) -> String {
            fullDateTimeFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(epochMillis) / 1000))
        }

        /// v0.2.233: info/debug/silent → neutral grey; warning/
        /// error → container colours (colour at 15% + colour text).
        /// Was: green info / purple debug / orange warning / red
        /// error.
        private func levelColor(_ level: String) -> Color {
            switch level.uppercased() {
            case "ERROR": return .red
            case "WARNING", "WARN": return .orange
            default: return .secondary
            }
        }
    }
}

/// Saved VPN snapshots are shown in full here, not as live log rows.
/// No LogRowView / selectedEntry binding: reading a snapshot cannot
/// open a second detail sheet or change the core list's filters.
private struct VPNDiagnosticsSheet: View {
    let entries: [ConcordLogEntry]
    @Environment(\.dismiss) private var dismiss

    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    private static func timestamp(_ epochMillis: Int64) -> String {
        timestampFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(epochMillis) / 1000))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("这里展示最近保存的历史快照，时间为原始记录时间；不代表当前 VPN 运行状态，也不表示新发生的报错。诊断仍保留在完整日志导出中。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if entries.isEmpty {
                        Text("暂无 VPN 诊断记录")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(entries) { entry in
                            VStack(alignment: .leading, spacing: 8) {
                                Text("时间：\(Self.timestamp(entry.time))")
                                    .font(.caption.monospacedDigit())
                                Text("等级：\(entry.level)")
                                    .font(.caption)
                                Text(entry.text)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .background(ConcordTheme.pageBackground)
            .navigationTitle("VPN 诊断")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") {
                        UpstreamHaptics.tap()
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Floating scrollbar with a time hint (upstream logs.dart
/// FloatingScrollbar + hintBuilder, and record_feed.dart
/// `recordAtFraction`: the hint is the date-time of the log at the
/// dragged fraction of the list; dragging scrubs the list there).
/// v0.2.167: the thumb/track are pinned by explicit .position
/// against the GeometryReader's measured width — alignment
/// modifiers cannot pin them, because the GeometryReader lays its
/// child out at the top-leading corner (the thumb ended up on the
/// LEFT edge, IMG_1421, and the 166 .frame fix changed nothing).
/// SwiftUI's List exposes no scroll offset on iOS 17
/// (`.onScrollGeometryChange` is iOS 18+), so the thumb does NOT
/// track manual list scrolling — it rests at the last scrub
/// position (initially the top = newest, v0.2.234 flip: entries
/// arrive newest-first now). Tapping the track jumps the list to
/// that fraction, like upstream's scrollbar.
private struct LogsFloatingScrollbar: View {
    let entries: [ConcordLogEntry]
    let proxy: ScrollViewProxy

    /// Thumb position, 0 = top (newest) … 1 = bottom (oldest).
    /// v0.2.234 flip: the list is newest-first, so the thumb
    /// starts at the TOP (fraction 0), as upstream.
    @State private var fraction: CGFloat = 0
    @State private var hint: String?
    @State private var scrubbing = false
    @State private var hideToken = 0
    @State private var lastScrubScroll = Date.distantPast

    private static let thumbHeight: CGFloat = 56
    private static let stripWidth: CGFloat = 28

    /// The log at the current fraction (upstream recordAtFraction).
    private var hintEntry: ConcordLogEntry? {
        guard !entries.isEmpty else { return nil }
        let index = Int((fraction * CGFloat(entries.count - 1)).rounded())
        return entries[max(0, min(entries.count - 1, index))]
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let thumbY = fraction * max(0, height - Self.thumbHeight)
            // v0.2.167: explicit geometry, no alignment. The old
            // body relied on ZStack(alignment: .trailing) — but a
            // GeometryReader lays its child out at the TOP-LEADING
            // corner and the inner ZStack shrank to its widest
            // child (the 28pt track), so the whole strip sat at
            // the LEFT edge (IMG_1421); the outer alignment and
            // the 166 .frame modifier only moved the already
            // full-width GeometryReader itself. Upstream
            // (prism_ui scroll.dart) puts the thumb at the
            // trailing edge with a 2pt cross-axis margin, so the
            // 5pt thumb's centre is 2 + 5/2 = 4.5pt in from the
            // right edge; the 28pt hit strip is centred on the
            // same edge. .position is absolute inside the
            // full-size ZStack below, so the thumb is provably
            // at the right edge regardless of alignment.
            let thumbCenterX = width - 2 - 2.5
            let stripCenterX = width - Self.stripWidth / 2
            ZStack {
                // Track: transparent hit strip at the trailing edge.
                // minimumDistance 0, so a tap on the track jumps
                // the list to that fraction; a drag scrubs it.
                Color.clear
                    .frame(width: Self.stripWidth, height: height)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                scrubbing = true
                                let y = value.location.y - Self.thumbHeight / 2
                                fraction = min(1, max(0, y / max(1, height - Self.thumbHeight)))
                                hint = hintEntry.map { Self.fullDateTime($0.time) }
                                scrub(to: hintEntry, force: false)
                            }
                            .onEnded { _ in
                                scrub(to: hintEntry, force: true)
                                let token = hideToken + 1
                                hideToken = token
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                                    if hideToken == token {
                                        scrubbing = false
                                        hint = nil
                                    }
                                }
                            }
                    )
                    .position(x: stripCenterX, y: height / 2)
                // Thumb, pinned by explicit .position: its centre
                // is thumbCenterX, so its right edge is 2pt from
                // the screen's right edge. Hit-testing off: the
                // track above owns the touches in this strip.
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(Color.secondary.opacity(scrubbing ? 0.9 : 0.55))
                    .frame(width: 5, height: Self.thumbHeight)
                    .position(x: thumbCenterX, y: thumbY + Self.thumbHeight / 2)
                    .allowsHitTesting(false)
                // Time hint, shown while scrubbing: trailing-aligned
                // in a full-width frame, 8pt left of the thumb
                // (2pt margin + 5pt thumb + 8pt gap).
                if scrubbing, let hint {
                    Text(hint)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                        .padding(.trailing, 2 + 5 + 8)
                        .frame(width: width, height: Self.thumbHeight, alignment: .trailing)
                        .position(x: width / 2, y: thumbY + Self.thumbHeight / 2)
                        .allowsHitTesting(false)
                }
            }
            // The ZStack must be exactly the GeometryReader's size:
            // a bare ZStack would shrink to its widest child and
            // drag the .position coordinates with it — the same
            // trap that put the thumb on the left.
            .frame(width: width, height: height)
        }
    }

    /// Scrolls to the entry at the current fraction, throttled
    /// while scrubbing (v0.2.82: never scroll synchronously inside
    /// a gesture/layout pass — defer to the next runloop).
    private func scrub(to entry: ConcordLogEntry?, force: Bool) {
        guard let entry else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastScrubScroll) > 0.1 else { return }
        lastScrubScroll = now
        DispatchQueue.main.async {
            proxy.scrollTo(entry.id, anchor: .top)
        }
    }

    /// Full date-time for the hint ("2026-11-26 23:15:29"):
    /// DateFormatter setup is expensive, so one instance serves
    /// every call (main thread only — all callers are view code).
    private static let fullDateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private static func fullDateTime(_ epochMillis: Int64) -> String {
        fullDateTimeFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(epochMillis) / 1000))
    }
}

/// Custom filter popup (v0.2.234, re-audit item 3): the native
/// SwiftUI Menu closes on every pick and cannot toggle a level
/// off, but upstream's record_filter.dart toggle() keeps the
/// popup OPEN after a pick, and tapping the selected level turns
/// the filter off. A floating white card under the filter bar
/// button (video reaudit-v2 frame_05: header "筛选", lowercase
/// level rows, checkmark on the selected row) with a
/// tap-outside scrim to dismiss (the scrim lives in LogsView's
/// overlay). The ⋮ menu's 日志等级 submenu stays native —
/// upstream closes that one on pick.
private struct LogFilterPopup: View {
    let levels: [LogLevelFilter]
    @Binding var levelFilter: LogLevelFilter

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("筛选")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 4)
            ForEach(levels) { level in
                LogFilterLevelRow(level: level, isSelected: levelFilter == level) {
                    UpstreamHaptics.tap()
                    // Upstream toggle(): re-tapping the selected
                    // level clears the filter; the popup stays open.
                    levelFilter = (levelFilter == level) ? .all : level
                }
            }
        }
        .padding(.bottom, 8)
        // v0.2.240: fixed compact width (video reaudit-v2
        // frame_10: the card spans ~38%-81% of screen width,
        // ≈170pt, right edge at the filter button). The old
        // minWidth let the rows' Spacer stretch the popup to
        // ~85% of the screen (IMG_1631: a huge left-hugging
        // white board). v0.2.241: the level list is ALL levels
        // (debug/info/warning/error) — a deliberate deviation
        // from video frame_10 + upstream record_filter.dart
        // offer() (only values the loaded logs take): the core's
        // default level is error, so debug never appeared, and
        // the user asked for it to be listed.
        .frame(width: 170)
        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.15), radius: 12, x: 0, y: 4)
    }
}

/// One level row in the custom filter popup: lowercase level
/// name, checkmark when selected, and its own PressRegion grey
/// overlay (light 0x66BCBCBC = alpha 0x66 over 0xBCBCBC, 50 ms
/// fade-in) + haptics on tap (fired by the caller).
private struct LogFilterLevelRow: View {
    let level: LogLevelFilter
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack {
                Text(level.rawValue.lowercased())
                    .font(.subheadline)
                    .foregroundStyle(Color(.label))
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(.label))
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(LogFilterRowPressStyle())
    }
}

/// Press style for a filter-popup row: the grey state layer only
/// (no ink, no scale), fading in over 50 ms while held.
private struct LogFilterRowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                Color(red: 188 / 255, green: 188 / 255, blue: 188 / 255)
                    .opacity(configuration.isPressed ? 0.4 : 0)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .allowsHitTesting(false)
            }
            .animation(.linear(duration: 0.05), value: configuration.isPressed)
    }
}

/// Logs-local docked search (v0.2.234): the same capsule as the
/// shared DockedSearchBar (magnifier, TextField, 48pt capsule,
/// card shadow), but the in-use affordance is a × glyph
/// (upstream scaffold.dart), not the shared bar's "取消" text
/// button. v0.2.239 (L10): the × is an independent circular
/// button OUTSIDE the capsule (upstream _buildDockedSearch),
/// not a glyph inside it. Local because DesignSystem.swift is
/// owned by the parallel agent in this batch — do not edit it.
/// If the shared bar ever gains the × glyph, this copy should
/// be deleted and LogsView should use DockedSearchBar again.
private struct LogsDockedSearchBar: View {
    @Binding var text: String
    var prompt: String = "搜索"
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20))
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                TextField(prompt, text: $text)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($isFocused)
            }
            .font(.body)
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(ConcordTheme.cardBackground, in: Capsule())
            .shadow(color: ConcordTheme.cardShadow, radius: 8, x: 0, y: 2)
            if isFocused || !text.isEmpty {
                // v0.2.239 (L10): upstream _buildDockedSearch —
                // the × is an independent circular button OUTSIDE
                // the capsule (the capsule shortens to make
                // room), not a glyph inside it. 36pt, like the
                // page's other round buttons (size inferred —
                // the video never shows the ×).
                Button {
                    text = ""
                    isFocused = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .background(ConcordTheme.cardBackground, in: Circle())
                        .shadow(color: ConcordTheme.cardShadow, radius: 8, x: 0, y: 2)
                }
                .buttonStyle(UpstreamTintButtonStyle())
                .accessibilityLabel("取消搜索")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: isFocused || !text.isEmpty)
    }
}

/// One log row, full text selectable, with a copy button (C8):
/// the list truncates rows to 3 lines, so long rows are only
/// fully readable here.
/// v0.2.234: time row is the full date-time (was HH:mm:ss
/// only), level is lowercase (was uppercase), content is
/// subheadline 15 non-mono selectable (was caption 12 mono).
private struct LogEntryDetailView: View {
    let entry: ConcordLogEntry
    @State private var copied = false

    /// Full date-time ("2026-12-02 15:15:10"): the row header
    /// already shows it; the detail time row showed HH:mm:ss
    /// only. Same shared-instance pattern as LogRowView.
    private static let fullDateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private static func fullDateTime(_ epochMillis: Int64) -> String {
        fullDateTimeFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(epochMillis) / 1000))
    }

    var body: some View {
        NavigationStack {
            List {
                // v0.2.192 (L6): upstream logs.dart:343-399 —
                // 基本信息 is two DetailRows (time, level), not
                // one merged "时间 · LEVEL" line.
                Section("基本信息") {
                    HStack {
                        Text("时间")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(Self.fullDateTime(entry.time))
                    }
                    .font(.caption)
                    HStack {
                        Text("等级")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(entry.level.uppercased() == "WARN" ? "warning" : entry.level.lowercased())
                    }
                    .font(.caption)
                }
                Section("内容") {
                    Text(entry.text)
                        .font(.subheadline)
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("日志详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // v0.2.192 (L6): upstream has no "完成" text
                // button on the detail sheet and copy is a bare
                // top-bar icon (_showLogDetail / _copyLog,
                // logs.dart:343-399). The sheet dismisses by
                // swipe / drag handle; copy shows 已复制 feedback.
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamBarButton(systemName: copied ? "checkmark" : "doc.on.doc", label: "common.copy".l10n) {
                        UIPasteboard.general.string = "[\(ConcordFormat.time(entry.time))] \(entry.level.uppercased()) \(entry.text)"
                        copied = true
                    }
                }
            }
        }
    }
}

/// Parsed log line (upstream lib/common/log_payload.dart, mirroring
/// the wording of the routing and dial-failure lines in mihomo's
/// tunnel/tunnel.go): a `[TAG] message` line whose message matches a
/// route or dial pattern yields destination / rule → proxy / error /
/// source; a line that stops matching falls back to plain text.
private struct LogPayload {
    struct Route {
        let source: String
        let sourceDetail: String
        let destination: String
        let rule: String
        let proxy: String
        let error: String
    }

    let tag: String
    let message: String
    let route: Route?

    // v0.2.239 (L5): upstream log_payload.dart uses `concord`
    // here, not `mihomo` — the core emits `concord` as the
    // source, so dial/route lines never matched and fell back
    // to plain text (reaudit-v2 frame_33: 4-line coloured
    // structure lost).
    private static let endpoint = #"((?:\[[^\]]+\]|[^\s\[\]()]+):\d+|concord)(?:\((.*)\))?"#

    private static func regex(_ pattern: String, dotAll: Bool = false) -> NSRegularExpression? {
        try? NSRegularExpression(
            pattern: pattern,
            options: dotAll ? [.dotMatchesLineSeparators] : [])
    }

    private static let tagRegex = regex(#"^\[([^\]]+)\] (.+)$"#, dotAll: true)

    private static let routeRegex: NSRegularExpression? = regex("^" + endpoint + #" --> (\S+) (?:(?:match (.+?)|(doesn't match any rule)) )?using (.+)$"#)

    private static let dialRegex: NSRegularExpression? = regex(#"^dial (.+?) (?:\(match (.+?)\) )?"# + endpoint + #" --> (\S+) error: (.+)$"#, dotAll: true)

    private static func group(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> String {
        let range = match.range(at: index)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else { return "" }
        return String(text[swiftRange])
    }

    static func parse(_ payload: String) -> LogPayload {
        let fullRange = NSRange(payload.startIndex..., in: payload)
        guard let tagMatch = tagRegex?.firstMatch(in: payload, range: fullRange) else {
            return LogPayload(tag: "", message: payload, route: nil)
        }
        let tag = group(tagMatch, 1, in: payload)
        let message = group(tagMatch, 2, in: payload)
        return LogPayload(tag: tag, message: message, route: parseRoute(message))
    }

    private static func parseRoute(_ message: String) -> Route? {
        let range = NSRange(message.startIndex..., in: message)
        if let match = routeRegex?.firstMatch(in: message, range: range) {
            let rule = group(match, 4, in: message)
            return Route(
                source: group(match, 1, in: message),
                sourceDetail: group(match, 2, in: message),
                destination: group(match, 3, in: message),
                rule: rule.isEmpty ? group(match, 5, in: message) : rule,
                proxy: group(match, 6, in: message),
                error: "")
        }
        if let match = dialRegex?.firstMatch(in: message, range: range) {
            return Route(
                source: group(match, 3, in: message),
                sourceDetail: group(match, 4, in: message),
                destination: group(match, 5, in: message),
                rule: group(match, 2, in: message),
                proxy: group(match, 1, in: message),
                error: group(match, 6, in: message))
        }
        return nil
    }
}
