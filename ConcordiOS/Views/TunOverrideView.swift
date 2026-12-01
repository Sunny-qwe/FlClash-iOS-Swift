import SwiftUI

// MARK: - TUN override page (FlClash: lib/views/config/tun.dart)
// The TUN override keys beyond the base enable / stack / MTU in
// 网络设置：拥塞控制、严格路由、路由地址、DNS 劫持、UDP 超时、
// ICMP 转发、GSO、网卡与 UID / 端口过滤。FlClash's tun.dart is
// itself an override page (global patch + per-profile), so this
// page is the Override framework's TUN section on its own page,
// with the same scope picker. Upstream tun.dart has no YAML
// preview, no congestion-capability check button and no save
// button (B-38/B-39/B-40): edits save live via
// OverrideStore.setValue, and the capability gate is silent
// (OverrideSectionEditor hides the key when the core reports
// none).
//
// How the keys reach the core: the extension merges the effective
// tun overrides into config.apply's overlay as "tun" (the core
// parses them into TunConfig), and mtu + congestion-controller
// are additionally folded into tun.start via tunnel.json
// (readTunnelSettings). BUT on iOS only mtu +
// congestion-controller have any effect: the rest only enter
// Applied.tun, whose DeviceSource::Create path never runs on
// iOS (config B12) — the packet-channel TUN is the only data
// plane. The per-key descriptions in OverrideStore say so, this
// page says so, and the save button below deliberately does NOT
// live-apply (a live config.apply touching the tun triple would
// close the channel runner and never restart it — config B1).
// enable / device / stack / auto-route stay owned by the
// extension and are never overridden here: on iOS the device is
// the packet channel, not a named interface.
//
// v0.2.141 (C13-c1): the button below routes through
// OverrideStore.applyTunOverrides() — the same save path as the
// sibling pages' apply buttons, but it never live-applies to a
// running tunnel (config B1). v0.2.141 (C13-c2): the
// congestion-controller key is gated on the core's capability
// (MuYu tunCongestionAvailable) — see OverrideStore /
// OverrideSectionEditor; the capability is refreshed on appear.
// v0.2.192 (B-40): the 应用覆盖 button is gone (upstream has no
// save button); edits already persist via setValue→save, and the
// onDisappear apply below keeps the saved-then-applied contract.
//
// v0.2.159: upstream nav bar + 17pt body rows (the 13pt container
// font is gone) + 17pt semibold grey section headers. The page
// stays a List: OverrideSectionEditor (OverrideView.swift, another
// agent's file) emits SwiftUI Sections, which only render inside
// a List/Form — so the 24pt UpstreamCardSection conversion is
// blocked here; the List uses insetGrouped cards on the page
// background instead. No override keys were added or removed
// (the map notes the key specs were not compared key-by-key).

struct TunOverrideView: View {
    @ObservedObject private var store = OverrideStore.shared
    @EnvironmentObject private var profileStore: ProfileStore
    @State private var scope: String? = nil
    /// v0.2.219 (P4 C): press tracking for the scope row below —
    /// the LogRowView pattern (LogsView.swift), not a nested Button
    /// (a Button inside a List row miscalculates row heights).
    @State private var scopePressed = false

    var body: some View {
        List {
            Section(header: sectionHeader("作用范围")) {
                Picker("作用范围", selection: $scope) {
                    Text("全局（全部订阅）").tag(nil as String?)
                    ForEach(profileStore.profiles) { profile in
                        Text(profile.name).tag(profile.id.uuidString as String?)
                    }
                }
                .pickerStyle(.menu)
                // v0.2.219 (P4 C): the in-row Menu Picker gets no
                // ButtonStyle and no List highlight, so the row had
                // zero press feedback. Upstream ListItem.options
                // (list_item.dart:351-359) opens the menu on a tap
                // anywhere on the row behind a PressSurface, and the
                // hub's identical scope row already got Button +
                // Ink in v0.2.216 (P1-13, OverrideView:88). This
                // page is a List, so the LogRowView pattern instead:
                // a simultaneous zero-distance drag tracks the press
                // and an Ink overlay paints it; the Menu still
                // receives the tap. A drag past 10pt is a list
                // scroll and drops the Ink. Corner radius 10 fits
                // the insetGrouped cell (same as LogRowView).
                .overlay {
                    Color(.label)
                        .opacity(scopePressed ? 0.1 : 0)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .allowsHitTesting(false)
                }
                .animation(scopePressed ? .easeInOut(duration: MotionDuration.seconds(0.2)) : .linear(duration: MotionDuration.seconds(0.2)), value: scopePressed)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if abs(value.translation.width) > 10 || abs(value.translation.height) > 10 {
                                scopePressed = false
                            } else if !scopePressed {
                                scopePressed = true
                            }
                        }
                        .onEnded { _ in scopePressed = false }
                )
            }
            // B-38 (v0.2.192): no "拥塞控制支持" check section —
            // upstream tun.dart:30-35 gates the option silently on
            // the core's capability (the add sheet hides the key
            // when the core reports none — OverrideSectionEditor,
            // C13-c2). The capability is still refreshed on appear
            // below so the gate has a value.
            OverrideSectionEditor(section: .tun, scope: $scope, showToolbarAdd: true, showToolbarQuickEdit: false, showInlineAddRow: false)
        }
        // v0.2.66: tab-bar clearance for pushed pages
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .contentMargins(.top, 16)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "TUN 覆盖")
        .task {
            // C13-c2: refresh the congestion capability on appear
            // so the add sheet's gate has a value (unknown still
            // offers the key — see OverrideSectionEditor).
            if store.congestionControllers == nil {
                await store.refreshCongestionCapability()
            }
        }
        .onDisappear {
            // B-40 (P2): no save button — every edit already
            // persisted via setValue→save; the leave-time apply
            // keeps the hub page's contract (applyTunOverrides is
            // idempotent and never live-applies to a running
            // tunnel, config B1).
            Task { await store.applyTunOverrides() }
        }
    }

    /// Upstream section header: 17pt semibold, onSurfaceVariant grey.
    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(ConcordTheme.onSurfaceVariant)
    }
}
