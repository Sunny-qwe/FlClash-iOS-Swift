import SwiftUI
import UIKit

// MARK: - Shortcuts (Tools -> 快捷指令)
// Explains the four AppIntents the app exposes to the Shortcuts app
// (see ConcordIntents.swift) and the concord:// URL actions, which
// are the fallback when an intent cannot act without the app
// running: any Shortcuts "Open URL" action with one of these URLs
// opens Concord and performs the action. Tapping a URL row copies
// it, so it can be pasted into a shortcut.
//
// v0.2.159: upstream has NO counterpart (iOS Shortcuts / URL-scheme
// feature), so there is no upstream layout to match — the page is
// kept whole and restyled to the shared Tools atoms. The 40pt
// accent tiles stay: they are the actions' icons (as in the iOS
// Shortcuts app), not upstream-style leading glyphs.

struct ShortcutsView: View {
    @State private var copiedURL: String?

    private let urlActions: [(url: String, title: String, subtitle: String)] = [
        ("concord://vpn/on", "shortcuts.vpnOn", "shortcuts.vpnOnDesc"),
        ("concord://vpn/off", "shortcuts.vpnOff", "shortcuts.vpnOffDesc"),
        ("concord://vpn/toggle", "shortcuts.toggle", "shortcuts.toggleDesc"),
        ("concord://mode/rule", "shortcuts.modeRule", "shortcuts.modeRuleDesc"),
        ("concord://mode/global", "shortcuts.modeGlobal", "shortcuts.modeGlobalDesc"),
        ("concord://mode/direct", "shortcuts.modeDirect", "shortcuts.modeDirectDesc"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                UpstreamCardSection(header: "shortcuts.actions".l10n) {
                    Text("shortcuts.actionsIntro".l10n)
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    UpstreamDivider(leading: 16)
                    shortcutRow(icon: "power", title: "shortcuts.vpnOn".l10n, subtitle: "shortcuts.vpnOnDesc".l10n)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    UpstreamDivider(leading: 72)
                    shortcutRow(icon: "power.circle", title: "shortcuts.vpnOff".l10n, subtitle: "shortcuts.vpnOffDesc".l10n)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    UpstreamDivider(leading: 72)
                    shortcutRow(icon: "repeat", title: "shortcuts.toggle".l10n, subtitle: "shortcuts.toggleDesc".l10n)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    UpstreamDivider(leading: 72)
                    shortcutRow(icon: "arrow.triangle.2.circlepath", title: "shortcuts.modeRow".l10n, subtitle: "shortcuts.modeRowDesc".l10n)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }

                UpstreamCardSection(header: "shortcuts.explainer".l10n) {
                    Text("shortcuts.explainer1".l10n)
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    UpstreamDivider(leading: 16)
                    Text("shortcuts.explainer2".l10n)
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }

                UpstreamCardSection(header: "shortcuts.urlActions".l10n) {
                    Text("shortcuts.urlHint".l10n)
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    ForEach(Array(urlActions.enumerated()), id: \.element.url) { _, action in
                        UpstreamDivider(leading: 16)
                        Button {
                            UIPasteboard.general.string = action.url
                            copiedURL = action.url
                        } label: {
                            HStack(spacing: 16) {
                                UpstreamRowIcon(systemName: "link")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(action.title.l10n)
                                        .font(.body)
                                        .foregroundStyle(Color(.label))
                                    Text(action.url)
                                        .font(.system(.subheadline, design: .monospaced))
                                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                                }
                                Spacer()
                                if copiedURL == action.url {
                                    Text("common.copied".l10n)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.green)
                                } else {
                                    Image(systemName: "doc.on.doc")
                                        .font(.footnote)
                                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .frame(minHeight: 56)
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "tools.shortcuts".l10n)
    }

    private func shortcutRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(ConcordTheme.accent, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Color(.label))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 56)
    }
}
