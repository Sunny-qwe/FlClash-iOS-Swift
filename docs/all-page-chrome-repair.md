# Shared all-page navigation boundary repair

## Production policy

Native owners explicitly request a visible bar. `upstreamNavBar` does this for its 28 existing call sites; `concordNativeNavigationChrome()` is a separate opt-in for manual native owners. The generic background helper remains visibility-neutral. Page-owned bars and hidden Library/Config/Script/Module editors remain hidden with their existing actions/guards. No new stack is introduced.

Manual opt-ins: CustomProfileOverrideListView (DNS/NTP/sniffer), sniffer protocol, dialer, Hosts, UserAgents, EditProfile, ExtendConfig/global rules, legacy NodeSources, Profiles deleted fallbacks and existing preview inner stack. Removed native resolvers around hidden custom-profile destinations (Profiles/CustomProxies/VisualConfig) and from the module editor tail. Existing pagebar, save, pending-file, rename and dirty-back closures are unchanged.

The scoped resolver synchronously sanitizes four appearances on its own navigation bar plus its owner and eligible from/to participants in the SAME navigation controller. Copies preserve title/button attributes; only page background/effect/image/shadow change. Fallback copies the existing bar appearance, not a fresh default title/button style. Existing bounded transition display-link and lifecycle cleanup remain; interaction-state changes also refresh, including cancel. It does not own delegates, visibility, gestures or dismissal. No permanent timer/private API/covering overlay is added.

`private enum NavigationChromeColors {` evaluates semantic colors inside actual effective traits (app preference wins, else SwiftUI environment), then resolves UIColor. Native toolbar and UIKit use that same color. Native defaults resolve per nav trait. Custom accent/color-style changes also refresh defaults. Render extraction runners must include this exact helper signature; the existing View extension must include `concordNativeNavigationChrome`.

FullScreenDragBack still offsets CONTENT ONLY and uses the original threshold/velocity/dismiss behavior; it is NOT percent-driven native pop and does not animate the native bar. GestureState now resets cancelled recognition without dismissal. Existing gesture-versus-dirty-button asymmetries (e.g. Hosts) are NOT silently changed.

## Evidence and limits

This is preventive ownership/boundary hardening based on source-visible risks, NOT proof of the unique black-line cause or a guarantee about already-captured UIKit snapshots. No Swift SDK here: no compile, app, gesture or pixel PASS. Existing 58 stack construction points/modal families retain their native/page-owned structure; this does not claim all paths were executed. Actual scheme change, push/pop/cancel, scroll-edge, modal re-entry and dirty-data tests remain required across the read-only audit's reachable paths, subject to real data/Core/VPN/camera gates. No hardware/VPN/CA changes, dispatch, push or branch move performed.

Source-only checks: new `tools/test_all_page_chrome.py --source-only`; `git diff --check`. Historical presentation assertions require strict reviewed a102-to-new inverse metadata, not weakened old SHA constants. Tests observed during concurrent integration: custom-profile-pages passes 44 frozen contracts; navigation-chrome fails its old unresolved-toolbar-color literal; advanced-page fails reviewed DesignSystem presentation fragment; secondary-editor fails Hosts outside-scope SHA; DNS-profile/MITM-editor currently await parent's AllPageNavigationBaselineA102337.json. These are not runtime findings.
