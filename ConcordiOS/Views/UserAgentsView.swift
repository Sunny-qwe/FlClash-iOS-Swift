import SwiftUI

// MARK: - User-Agent list (FlClash: lib/views/config/user_agents.dart)
// The saved list (SettingsStore.userAgents) plus the current
// selection (SettingsStore.globalUa; "" = default, the first row).
// The selected UA is written to general-overlay.json as
// "global-ua" by SettingsStore.save() and merged into config.apply's
// overlay; an empty selection means the core's built-in default.
// Add / edit / delete / reorder (long-press drag in sort mode).
//
// v0.2.234 (1:1): add/edit is the centred InputDialog (title
// 添加/编辑， field label 用户代理， 提交 always tappable, inline
// red errors); sort mode per the video (blue-filled sort button,
// back button hidden + centred title, pencils → ≡ drag handles,
// ⊕ disappears, NO red delete circles — the swipe-delete is
// deleted, delete is long-press menu + confirm only); sort is
// available when entries > 1 INCLUDING the 默认 row; the top bar
// is two white circles (+ and sort). The ours-only 应用（重新应用
// 配置） button is DELETED — the function stays reachable via the
// normal config-apply path (save() writes global-ua into
// general-overlay.json; the extension merges it at tunnel start
// and on every live re-apply; applyGeneralToCore() runs from the
// Dashboard mode switch and the 常规 toggles), exactly like
// upstream (selection only saves; the core picks it up at the
// next VPN start).
//
// v0.2.159: upstream UserAgentsView is a header row 默认 + UA rows
// (check + edit button, menu 编辑/删除) + add button. The list
// keeps its List structure (reorder needs it); only fonts/nav-bar
// change.

struct UserAgentsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    /// Single source for the add/edit input dialog (upstream
    /// _showInputDialog → InputDialog, a centred dialog, not a
    /// sheet): the value being edited (nil = add) + the text.
    @State private var uaDraft: UserAgentDraft?
    @State private var showDeleteConfirm: String?
    /// Sort mode (B-104, upstream user_agents.dart:202-206 canSort):
    /// entries = saved UAs + the 默认 row, so sorting is available
    /// from 1 stored UA. While sorting the back button hides, the
    /// title centres, pencils become ≡ drag handles, ⊕ disappears.
    @State private var isSorting = false

    private struct UserAgentDraft: Identifiable {
        let id = UUID()
        var original: String?
        var text: String
    }

    private var selected: String { settingsStore.globalUa }

    private func saveUserAgent() {
        guard let draft = uaDraft else { return }
        let value = draft.text.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return }
        if let original = draft.original {
            if let index = settingsStore.userAgents.firstIndex(of: original) {
                settingsStore.userAgents[index] = value
            }
            if selected == original {
                settingsStore.globalUa = value
            }
        } else {
            settingsStore.userAgents.append(value)
        }
        settingsStore.save()
        uaDraft = nil
    }

    var body: some View {
        List {
            Section("User-Agent") {
                userAgentRow(label: "默认", value: "")
                ForEach(settingsStore.userAgents, id: \.self) { ua in
                    userAgentRow(label: ua, value: ua)
                }
                .onMove { from, to in
                    settingsStore.userAgents.move(fromOffsets: from, toOffset: to)
                    settingsStore.save()
                }
            }
        }
        // v0.2.66: tab-bar clearance for pushed pages
        // v0.2.234: no EditButton and no swipe-delete — the red
        // delete circles came from .onDelete + editMode, and the
        // swipe-delete is deleted (delete is long-press menu +
        // confirm only). Sort mode shows the ≡ drag handles only.
        .environment(\.editMode, .constant(isSorting ? .active : .inactive))
        .contentMargins(.top, 16)
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        .listStyle(.insetGrouped)
        // v0.2.234: no .upstreamNavBar — sort mode hides the back
        // button and centres the title, so the bar is built here
        // like HostsView / EditProfileView do.
        .navigationBarBackButtonHidden(true)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .concordNativeNavigationChrome()
        .toolbar {
            if !isSorting {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 16) {
                        UpstreamBackButton()
                        Text("User-Agent")
                            .font(.headline)
                            .foregroundStyle(Color(.label))
                    }
                }
            } else {
                // Sort mode: no back button, centred title.
                ToolbarItem(placement: .principal) {
                    Text("User-Agent")
                        .font(.headline)
                        .foregroundStyle(Color(.label))
                }
            }
            if isSorting {
                // v0.2.234: in sort mode the sort button is a blue
                // filled circle and the ⊕ disappears. SwellTint is
                // kept (G0-3 — do NOT de-tint).
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isSorting = false
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 16))
                            .foregroundStyle(Color.white)
                            .frame(width: 44, height: 44)
                            .background(ConcordTheme.accent, in: Circle())
                    }
                    .buttonStyle(UpstreamSwellTintButtonStyle())
                    .accessibilityLabel("完成排序")
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamBarButton(systemName: "plus", label: "添加 User-Agent", whiteCircle: true) {
                        showDeleteConfirm = nil
                        uaDraft = UserAgentDraft(original: nil, text: "")
                    }
                }
                // Sort is available when entries > 1 INCLUDING the
                // 默认 row — i.e. from 1 stored UA.
                if settingsStore.userAgents.count >= 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        UpstreamBarButton(systemName: "line.3.horizontal.decrease", label: "排序", whiteCircle: true) {
                            isSorting = true
                        }
                    }
                }
            }
        }
        // v0.2.234: add / edit is a centred InputDialog (upstream
        // _showInputDialog) — title 添加/编辑， field label
        // 用户代理， 提交 always tappable, inline red errors. The
        // old system .alert ("添加 User-Agent", 保存 disabled on
        // error, error as the alert message) is gone.
        .overlay {
            if uaDraft != nil {
                UpstreamInputDialog(
                    title: uaDraft?.original == nil ? "添加" : "编辑",
                    fieldLabel: "用户代理",
                    maxLength: 512,
                    text: Binding(
                        get: { uaDraft?.text ?? "" },
                        set: { uaDraft?.text = $0 }
                    ),
                    validate: { value in
                        let trimmed = value.trimmingCharacters(in: .whitespaces)
                        if trimmed.isEmpty { return "用户代理不能为空" }
                        if trimmed != uaDraft?.original, settingsStore.userAgents.contains(trimmed) {
                            return "用户代理当前已存在"
                        }
                        return nil
                    },
                    onSubmit: { _ in saveUserAgent() },
                    onCancel: { uaDraft = nil }
                )
            }
        }
        .alert("提示", isPresented: Binding(
            get: { showDeleteConfirm != nil },
            set: { if !$0 { showDeleteConfirm = nil } }
        )) {
            Button("删除", role: .destructive) {
                UpstreamHaptics.tap()
                if let ua = showDeleteConfirm {
                    settingsStore.userAgents.removeAll { $0 == ua }
                    if selected == ua {
                        settingsStore.globalUa = ""
                    }
                    settingsStore.save()
                }
                showDeleteConfirm = nil
            }
            Button("取消", role: .cancel) {
                UpstreamHaptics.tap()
                showDeleteConfirm = nil
            }
        } message: {
            Text("确定删除当前用户代理吗？")
        }
    }

    private func userAgentRow(label: String, value: String) -> some View {
        HStack {
            Button {
                settingsStore.globalUa = value
                settingsStore.save()
            } label: {
                HStack {
                    // B-106: upstream SelectionCheck — a 24pt
                    // checkmark, accent colour, no filled circle.
                    // Unselected rows keep the (empty) check frame
                    // so the labels stay aligned.
                    // P2-4 (v0.2.218): the check draws progressively
                    // (trim, 150 ms easeOut) instead of appearing
                    // instantly via an opacity swap.
                    UpstreamAnimatedCheckmark(isSelected: selected == value, kind: .plain, size: 24)
                    Text(label)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
            }
            .buttonStyle(UpstreamInkButtonStyle())
            Spacer()
            if !value.isEmpty, !isSorting {
                // B-103: a visible pencil edit button (upstream
                // user_agents.dart DetailButton) plus a long-press
                // menu — the visible ⋯ menu is gone. Hidden while
                // sorting: the List's ≡ drag handle takes its place.
                Button {
                    showDeleteConfirm = nil
                    uaDraft = UserAgentDraft(original: value, text: value)
                } label: {
                    Image(systemName: "pencil")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(UpstreamTintButtonStyle())
                .accessibilityLabel("编辑 \(label)")
            }
        }
        .contextMenu {
            if !value.isEmpty {
                Button {
                    showDeleteConfirm = nil
                    uaDraft = UserAgentDraft(original: value, text: value)
                } label: {
                    Label("编辑", systemImage: "square.and.pencil")
                }
                Button(role: .destructive) {
                    uaDraft = nil
                    showDeleteConfirm = value
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
        }
    }
}
