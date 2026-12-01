import SwiftUI

// MARK: - Shared UI pieces
// Used by several FlClash-like pages. Sample data is always labelled:
// every page that shows mock data carries a "示例数据" badge so it is
// never mistaken for live core data.

/// Small badge shown on any card/section that displays sample data.
struct SampleDataBadge: View {
    var body: some View {
        Text("示例数据")
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.orange.opacity(0.2), in: Capsule())
            .foregroundStyle(.orange)
    }
}

// MARK: - String list editor (DNS / sniffer / override pages)
// A compact add-row + per-row delete list bound to a [String].
// Used wherever a config list (nameservers, skip-domains, …) is
// edited inline inside a Form/List section. Deletion is an explicit
// button, not swipe-to-delete: onDelete does not fire when the
// ForEach lives inside a custom subview.
//
// v0.2.191 (separators): the editor draws its own row separators
// because the two hosts disagree — in a List/Form the system draws
// them, EXCEPT the add row, whose empty leading TextField
// mis-anchors the system separator's inset (DNS page, IMG_1488:
// only the tail segment under the 添加 button showed), so the add
// row hides the system line and draws its own at the row boundary;
// in an UpstreamCardSection (embeddedInCard) the card draws
// nothing, so the editor draws a hairline under every item row
// (none after the add row, the card's last row — cf.
// OverrideNumberListPage, which already draws its own
// UpstreamDividers). Item rows in a List keep the system
// separator: they start with a Text, so its inset is full.

/// One hairline between list-editor rows in a card host: the same
/// 1px label@14% as UpstreamDivider, spanning the editor's full
/// width (the editor already sits 16pt inside the card edge, so no
/// extra leading/trailing insets here).
private struct EditorRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color(.label).opacity(0.14))
            .frame(height: 1 / UIScreen.main.scale)
    }
}

struct StringListEditor: View {
    @Binding var items: [String]
    var placeholder: String
    var onChange: (() -> Void)? = nil
    /// True when hosted in an UpstreamCardSection (Sniffer /
    /// Override list pages). False (default) in a List/Form.
    var embeddedInCard = false
    @State private var newItem = ""
    @State private var error: String?

    var body: some View {
        ForEach(items, id: \.self) { item in
            if embeddedInCard {
                VStack(spacing: 0) {
                    itemRow(item)
                    EditorRowDivider()
                }
            } else {
                itemRow(item)
            }
        }
        if embeddedInCard {
            addRow
        } else {
            addRow
                .listRowSeparator(.hidden)
                .overlay(alignment: .bottom) {
                    // At the row boundary: the row's bottom inset
                    // is ~8pt, so a 10pt drop lands the hairline
                    // on (or a hair under) the boundary, aligned
                    // with the neighbouring system separators. A
                    // few points either way still reads as a normal
                    // separator.
                    Divider().offset(y: 10)
                }
        }
        if let error {
            if embeddedInCard {
                EditorRowDivider()
            }
            Text(error)
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }

    private func itemRow(_ item: String) -> some View {
        HStack {
            Text(item)
                .font(.system(.body, design: .monospaced))
            Spacer()
            Button {
                items.removeAll { $0 == item }
                onChange?()
            } label: {
                Image(systemName: "minus.circle")
                    .foregroundStyle(.red)
            }
            // v0.2.216 P1-14: the delete circle swells on press.
            .buttonStyle(UpstreamSwellButtonStyle())
        }
    }

    private var addRow: some View {
        HStack {
            TextField(placeholder, text: $newItem)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("添加") {
                let value = newItem.trimmingCharacters(in: .whitespaces)
                guard !value.isEmpty else { return }
                guard !items.contains(value) else {
                    error = "这条已存在"
                    return
                }
                error = nil
                items.append(value)
                onChange?()
                newItem = ""
            }
            // v0.2.216 P1-14: the row-inline 添加 button swells.
            .buttonStyle(UpstreamSwellButtonStyle())
            .disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}

// MARK: - Key=value map editor (DNS policy maps)
// Edits a [String: String] as "key = value" lines, one row per
// entry plus an add row with separate key / value fields.

struct KeyValueListEditor: View {
    @Binding var items: [String: String]
    var keyPlaceholder: String
    var valuePlaceholder: String
    var onChange: (() -> Void)? = nil
    /// Same host split as StringListEditor (v0.2.191): true in
    /// an UpstreamCardSection, false (default) in a List/Form —
    /// the add row's two empty leading TextFields mis-anchor the
    /// system separator's inset the same way (DNS page, IMG_1488).
    var embeddedInCard = false
    @State private var newKey = ""
    @State private var newValue = ""
    @State private var error: String?

    private var sortedKeys: [String] { items.keys.sorted() }

    var body: some View {
        ForEach(sortedKeys, id: \.self) { key in
            if embeddedInCard {
                VStack(spacing: 0) {
                    itemRow(key)
                    EditorRowDivider()
                }
            } else {
                itemRow(key)
            }
        }
        if embeddedInCard {
            addRow
        } else {
            addRow
                .listRowSeparator(.hidden)
                .overlay(alignment: .bottom) {
                    Divider().offset(y: 10)
                }
        }
        if let error {
            if embeddedInCard {
                EditorRowDivider()
            }
            Text(error)
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }

    private func itemRow(_ key: String) -> some View {
        HStack {
            Text(key)
                .font(.system(.body, design: .monospaced))
            Text("=")
                .foregroundStyle(.secondary)
            Text(items[key] ?? "")
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                items.removeValue(forKey: key)
                onChange?()
            } label: {
                Image(systemName: "minus.circle")
                    .foregroundStyle(.red)
            }
            // v0.2.216 P1-14: the delete circle swells on press.
            .buttonStyle(UpstreamSwellButtonStyle())
        }
    }

    private var addRow: some View {
        HStack {
            TextField(keyPlaceholder, text: $newKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Text("=")
                .foregroundStyle(.secondary)
            TextField(valuePlaceholder, text: $newValue)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("添加") {
                let key = newKey.trimmingCharacters(in: .whitespaces)
                let value = newValue.trimmingCharacters(in: .whitespaces)
                guard !key.isEmpty, !value.isEmpty else { return }
                guard items[key] == nil else {
                    error = "这个键已存在"
                    return
                }
                error = nil
                items[key] = value
                onChange?()
                newKey = ""
                newValue = ""
            }
            // v0.2.216 P1-14: the row-inline 添加 button swells.
            .buttonStyle(UpstreamSwellButtonStyle())
            .disabled(newKey.trimmingCharacters(in: .whitespaces).isEmpty
                      || newValue.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}
