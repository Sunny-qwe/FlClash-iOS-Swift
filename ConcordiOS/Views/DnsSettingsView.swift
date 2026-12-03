import SwiftUI

// MARK: - DNS settings (FlClash: Tools -> 进阶配置 -> DNS)
//
// v0.2.247 (Package E): this page is now upstream's GLOBAL DnsView
// (concord-flutter lib/views/config/dns.dart:128-155) — the patch
// override list ONLY. The old full DNS editor (options / Fake-IP /
// Nameserver / Fallback过滤 sections, every setting as an
// always-visible row) is deleted: upstream has no global full DNS
// editor, and the audit's #1 delete-extras item was this page.
//
// COMPONENT DECISION (evidenced correction to the brief): the page
// does NOT use InlineProfileOverrideSection (OverrideView.swift
// :1025). That component is the PER-PROFILE picker: it renders
// Section("按订阅覆盖") + a subscription Picker, and with no
// subscription picked it shows only a prompt — no DNS settings at
// all. Upstream's global DnsView has NO picker: it is the patch
// list (PatchOverrideTarget, override.dart:57-101; the per-profile
// DnsView.profile is the separate ProfileOverrideTarget,
// override.dart:103-165). So this page embeds OverrideSectionEditor
// with scope nil (the global patch state) directly. The
// InlineProfileOverrideSection component itself is NOT deleted —
// Package C relocates it to the custom profile's DNS row for §7
// (per-profile, full 31 keys).
//
// KEYS: the global add sheet offers only the 15 upstream
// normalProfileKeys (lib/enum/enum.dart:287-303,
// OverrideStore.dnsGlobalKeys) — see OverrideSectionEditor
// .remainingSpecs. The other 16 keys are per-profile only (§7).
//
// NO QUICK EDIT on this page (deliberate, upstream): the global
// _DnsOverrideSpec does NOT mix in OverrideQuickEdit, only the
// per-profile _ProfileDnsOverrideSpec does (dns.dart:145-160 vs
// :247-262); override.dart:546 shows the ✎ button only when
// `spec is OverrideQuickEdit`. The task brief's
// showToolbarQuickEdit: true is therefore NOT followed here —
// upstream is the authority, and a ✎ on the global page would be
// a feature upstream's global page doesn't have. Quick edit stays
// available from the generic Override hub (whole-scope ✎) and
// from the per-profile DNS page (Package C). Add (+) is in the
// top bar only (showInlineAddRow: false) — upstream's independent
// OverrideView pages add from the top bar (override.dart:545).
//
// BASE vs PATCH (item 5 verdict, traced, no migration needed):
// the user's EXISTING global DNS settings keep applying as an
// uneditable base. SettingsStore.save() -> saveSharedFiles()
// (SettingsStore.swift:719, :921) rewrites dns.json from the
// frozen dns* values on every settings save (autosave,
// :415-417), and the extension merges dns.json as the overlay's
// "dns" base (PacketTunnelProvider.buildApplyOverlay :2818,
// effectiveDnsWithModules :3019-3040). The global patch merges
// OVER that base key-by-key (deepMerge), and the active profile's
// overrides win over global (effectiveOverrides :3175-3190).
// Nothing is silently dropped: deleting the editor UI removes
// only the editing surface, not the values, the dns.json writer,
// or the merge. The 15 patch keys are now the only global
// editing surface — exactly upstream's shape. (One consequence
// to know: `enable` is NOT among the 15, so a user whose frozen
// base has DNS disabled cannot re-enable it from this page;
// per-profile DNS (§7, full 31 keys incl. enable) can. The
// listen-routing-mark @AppStorage value, if previously set, also
// keeps flowing into dns.json via SettingsStore.saveSharedFiles
// but is no longer editable here.)
//
// The page stays a List: OverrideSectionEditor emits SwiftUI
// Sections, which only render inside a List/Form.

struct DnsSettingsView: View {
    @ObservedObject private var overrideStore = OverrideStore.shared

    /// Upstream ListFooter (override.dart:618-625): the patch
    /// target's description, shown under the list once at least
    /// one key is set. When nothing is set the empty state
    /// already carries the same text, so the footer is hidden
    /// then (upstream shows NullStatus instead of the list).
    private var hasGlobalDnsOverrides: Bool {
        !overrideStore.state(scope: nil, section: .dns).isEmpty
    }

    @ViewBuilder
    private var descriptionFooterSection: some View {
        Section {
            Text("添加的项覆写 URL 和文件配置的 DNS。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var applyMessageSection: some View {
        // B-23: no save button upstream (real-time apply); the
        // apply message line is kept so failures stay visible.
        // Sourced from the override store now: edits persist live
        // via setValue→save, and leaving the page applies them
        // (OverrideStore.applyOverrides — B-135 pattern, same as
        // the generic OverrideView hub).
        if let message = overrideStore.applyMessage {
            Section {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    var body: some View {
        List {
            // The global patch editor: scope nil = global patch
            // state (PatchOverrideTarget). No quick edit — see
            // the header comment (upstream global DnsView has
            // none); no inline add row — upstream's independent
            // OverrideView pages add from the top bar ⊕ only.
            OverrideSectionEditor(section: .dns, scope: .constant(nil), showToolbarAdd: true, showToolbarQuickEdit: false, showInlineAddRow: false)
            if hasGlobalDnsOverrides {
                descriptionFooterSection
            }
            applyMessageSection
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .contentMargins(.top, 16)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "DNS")
        .onDisappear {
            Task { await overrideStore.applyOverrides() }
        }
    }
}
