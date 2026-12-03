import SwiftUI

// MARK: - Font picker (FlClash: FontFamilyView, lib/views/font_family.dart)
// Two sections: the system default, then every family installed on
// the device (UIFont.familyNames). Each row previews its own name
// in its own family. Tapping saves immediately (FontStore) and the
// app root re-renders with the new default font. The search field
// filters the long installed list. Footer states the CJK limit:
// most iOS families are Latin-only, so Chinese text falls back to
// the system font for CJK glyphs.
// v0.2.159: upstream nav bar; the 13pt semibold container font is
// gone — rows render at the 17pt body size upstream's SelectionSheet
// uses, each name in its own family.

struct FontPickerView: View {
    @EnvironmentObject private var fontStore: FontStore
    @State private var searchText = ""
    /// The installed families, loaded off the main thread
    /// (v0.2.192 F3): nil while loading, so the page can show
    /// upstream's loading state instead of an empty list
    /// (font_family.dart:61-64 — NullStatus font illustration).
    @State private var families: [String]?

    private var filteredFamilies: [String] {
        let all = families ?? []
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return all }
        return all.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        // v0.2.165 (B): the docked search pill lives in this
        // ZStack, replacing the top .searchable field. It only
        // shows when there are at least 10 families (upstream
        // sheetSearchMinItemCount = 10).
        ZStack(alignment: .bottom) {
        if let families {
        List {
            Section {
                Button {
                    fontStore.select(nil)
                } label: {
                    HStack(spacing: 12) {
                        Text("common.default".l10n)
                            .foregroundStyle(Color(.label))
                        Spacer()
                        if fontStore.selectedFamily == nil {
                            Image(systemName: "checkmark")
                                .foregroundStyle(ConcordTheme.accent)
                        }
                    }
                }
                .buttonStyle(UpstreamInkButtonStyle())
            } footer: {
                Text("font.defaultNote".l10n)
                    .font(.footnote)
            }

            Section {
                ForEach(filteredFamilies, id: \.self) { family in
                    Button {
                        fontStore.select(family)
                    } label: {
                        HStack(spacing: 12) {
                            Text(family)
                                .font(fontStore.font(family: family, size: 17))
                                .foregroundStyle(Color(.label))
                            Spacer()
                            if fontStore.selectedFamily == family {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(ConcordTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                }
            } header: {
                Text("font.installed".l10n)
                    .font(.headline)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            } footer: {
                // v0.2.249 (S-P19): honest scope — the pick only
                // reaches text with no explicit font (the root
                // .environment(\.font) in ConcordiOSApp). Most of
                // the app sets its size explicitly, so titles and
                // body text are unaffected; only the minority of
                // labels that use the default font change. Chinese
                // always falls back to the system font on top of
                // that (most iOS families are Latin-only).
                Text("font.scopeNote".l10n)
                    .font(.footnote)
            }
        }
        // v0.2.66: tab-bar clearance for pushed pages.
        // v0.2.165 (B): 64 for the docked search pill (16 + 48);
        // the pill only shows with >= 10 families, but the inset
        // is unconditional (harmless when the pill is hidden).
        .contentMargins(.bottom, ConcordTheme.dockedSearchContentInset)
        .scrollContentBackground(.hidden)
        .padding(.top, 16)
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "settings.font".l10n)
        } else {
            // v0.2.192 (F3): loading state — upstream
            // font_family.dart:61-64 shows a NullStatus font
            // illustration while loading; ours is the same
            // ContentUnavailableView + a spinner.
            ContentUnavailableView {
                Label("font.loading".l10n, systemImage: "textformat")
            } description: {
                Text("font.loadingDesc".l10n)
            } actions: {
                ProgressView()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ConcordTheme.pageBackground)
            .upstreamNavBar(title: "settings.font".l10n)
        }
        if (families?.count ?? 0) >= 10 {
            DockedSearchBar(text: $searchText, prompt: "font.search".l10n)
                .padding(.horizontal, 16)
                .padding(.bottom, ConcordTheme.dockedSearchBottomMargin)
        }
        }
        .task {
            guard families == nil else { return }
            families = await Task.detached(priority: .userInitiated) {
                UIFont.familyNames.sorted()
            }.value
        }
    }
}
