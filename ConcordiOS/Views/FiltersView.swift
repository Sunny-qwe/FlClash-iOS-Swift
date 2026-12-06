import SwiftUI

// Filters: Android video layout, local presentation only. Named filters remain
// persisted group-editor presets; per-group YAML/RPC tools live in the add-button menu.

/// One global named filter (FlClash models Filter: label + regex).
struct NamedFilter: Codable, Equatable, Identifiable {
    var id: String
    var label: String
    var regex: String

    init(id: String = UUID().uuidString, label: String = "", regex: String = "") {
        self.id = id
        self.label = label
        self.regex = regex
    }
}

/// The global named-filter list, persisted in the App Group
/// (named-filters.json). The custom group editor reads it for its
/// filter presets (see CustomGroupFormView).
final class NamedFilterStore: ObservableObject {
    static let shared = NamedFilterStore()
    @Published var filters: [NamedFilter] = []

    private var fileURL: URL? {
        ConfigStore.sharedFileURL(name: "named-filters.json")
    }

    init() { load() }

    func load() {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([NamedFilter].self, from: data) else { return }
        filters = decoded
    }

    func save() {
        guard let url = fileURL,
              let data = try? JSONEncoder().encode(filters) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    func upsert(_ filter: NamedFilter) {
        if let index = filters.firstIndex(where: { $0.id == filter.id }) {
            filters[index] = filter
        } else {
            filters.append(filter)
        }
        save()
    }

    func delete(_ ids: Set<String>) {
        filters.removeAll { ids.contains($0.id) }
        save()
    }
}

// BEGIN FILTER VIDEO LOGIC
// Foundation-only; compiled by tools/test_filters_video.py.
// Public defaults, NOT subscription/user records: FlClash deba70d80d2af509171f9c6465de9d14719f0399
// lib/models/config.dart SHA256 dfcd62590f1504a3e3f693665d8560a0e77a4d1a11659e7e900ffa21964d22a9
// lib/views/config/filters.dart SHA256 e4630ab320bbb2674c57ad5413d98a8d6b39024f3909d6ef7d83198e300a6e7f
// Checkboxes select records for deletion; these are group-editor presets, NOT global enable switches.
enum FiltersVideoLogic {
    enum Field: Hashable { case label, regex }
    struct Issue {
        let field: Field
        let message: String
    }

    static func shouldInstallDefaults(hasPersistedFile: Bool, isEmpty: Bool) -> Bool {
        !hasPersistedFile && isEmpty
    }

    static func inputIssue(label: String, regex: String, reservedLabels: Set<String>) -> Issue? {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return Issue(field: .label, message: "请填写标签") }
        if reservedLabels.contains(name) { return Issue(field: .label, message: "名称「\(name)」已被使用") }
        if regex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Issue(field: .regex, message: "请填写正则")
        }
        return nil
    }

    static let upstreamDefaults: [NamedFilter] = [
        NamedFilter(label: "Hong Kong", regex: #"(?i)🇭🇰|港|(?<![a-z])hk(?![a-z])|hong\s*kong"#),
        NamedFilter(label: "Taiwan", regex: #"(?i)🇹🇼|台湾|台灣|台北|新北|彰化|(?<![a-z])tw(?![a-z])|taiwan"#),
        NamedFilter(label: "Japan", regex: #"(?i)🇯🇵|日本|东京|東京|大阪|埼玉|(?<![a-z])jp(?![a-z])|japan|tokyo|osaka"#),
        NamedFilter(label: "Singapore", regex: #"(?i)🇸🇬|新加坡|狮城|獅城|(?<![a-z])sg(?![a-z])|singapore"#),
        NamedFilter(label: "United States", regex: #"(?i)🇺🇸|美国|美國|美西|美东|美東|洛杉矶|圣何塞|西雅图|硅谷|纽约|(?<![a-z])usa?(?![a-z])|united\s*states"#),
        NamedFilter(label: "South Korea", regex: #"(?i)🇰🇷|韩国|韓國|首尔|首爾|(?<![a-z])kr(?![a-z])|korea|seoul"#),
        NamedFilter(label: "United Kingdom", regex: #"(?i)🇬🇧|英国|英國|伦敦|倫敦|(?<![a-z])(uk|gb)(?![a-z])|united\s*kingdom|britain|london"#),
        NamedFilter(label: "Remaining Traffic", regex: #"(?i)剩余|剩餘|已用|流量\s*[:：]|traffic|remaining"#),
        NamedFilter(label: "Expiry Date", regex: #"(?i)到期|过期|過期|有效期|expir"#),
        NamedFilter(label: "Traffic Reset", regex: #"(?i)重置|reset"#),
        NamedFilter(label: "Website & Notices", regex: #"(?i)官网|官網|网址|網址|域名|公告|套餐|客服|群组|群組|频道|頻道|website|telegram|(?<![a-z])tg(?![a-z])"#),
    ]
}
// END FILTER VIDEO LOGIC

private enum FiltersVideoStyle {
    static var background: Color {
        (!ThemeStore.shared.isDark && ConcordTheme.usesUpstreamDefaultPalette)
            ? ConcordTheme.pageBackground
            : (ThemeStore.shared.isDark ? ConcordTheme.pageBackground : Color(red: 238 / 255, green: 236 / 255, blue: 239 / 255))
    }
    static var card: Color { ConcordTheme.sheetBackground }
    static var regex: Color {
        ThemeStore.shared.isDark ? Color(red: 204 / 255, green: 166 / 255, blue: 226 / 255) : Color(red: 120 / 255, green: 65 / 255, blue: 143 / 255)
    }
}

struct FiltersView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var profileStore: ProfileStore
    @EnvironmentObject private var ruleStore: RuleStore
    @StateObject private var proxyStore = CustomProxyStore()
    @ObservedObject private var namedStore = NamedFilterStore.shared
    @State private var filters: [(group: String, filter: String)] = []
    @State private var loadError: String?
    @State private var editingGroup: String?
    @State private var editingFilter = ""
    @State private var message: String?
    @State private var editingNamed: NamedFilter?
    @State private var namedSearch = ""
    @State private var selectedNamed: Set<String> = []
    @State private var showNamedDeleteConfirm = false
    @State private var showGroupFilters = false
    @State private var showReorder = false
    @State private var showHelp = false

    private func toggleSelectAllNamed() {
        if selectedNamed.count == namedStore.filters.count {
            selectedNamed.removeAll()
        } else {
            selectedNamed = Set(namedStore.filters.map(\.id))
        }
    }

    private var visibleNamed: [NamedFilter] {
        guard !namedSearch.isEmpty else { return namedStore.filters }
        return namedStore.filters.filter {
            $0.label.localizedCaseInsensitiveContains(namedSearch)
                || $0.regex.localizedCaseInsensitiveContains(namedSearch)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            pageHeader
            namedFiltersList
        }
        .background(FiltersVideoStyle.background)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            DockedSearchBar(text: $namedSearch, prompt: "搜索")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .task {
            installUpstreamDefaultsIfNeeded()
            await load()
        }
        .sheet(item: $editingNamed) { filter in
            NamedFilterFormView(filter: filter, reservedLabels: Set(namedStore.filters.filter { $0.id != filter.id }.map(\.label))) { saved in
                namedStore.upsert(saved)
            }
            .presentationDetents([.height(220), .fraction(0.5625), .fraction(0.9)])
            .presentationBackground(FiltersVideoStyle.background)
            .presentationCornerRadius(32)
            .presentationDragIndicator(.visible)
            .presentationContentInteraction(.resizes)
        }
        .sheet(isPresented: $showGroupFilters) { groupFiltersSheet }
        .sheet(isPresented: $showReorder) { reorderSheet }
        .alert("筛选", isPresented: $showHelp) {
            Button("好", role: .cancel) {}
        } message: {
            Text("筛选是可在自定义订阅的代理组编辑器中选择应用的正则预设，不会自动启用。点击条目编辑；右侧圆圈用于多选删除。长按右上角加号可打开代理组过滤器和调整顺序。验证优先使用核心；核心不可用时进行本地正则检查。")
        }
        .alert("删除所选的 \(selectedNamed.count) 个过滤器？", isPresented: $showNamedDeleteConfirm) {
            Button("删除", role: .destructive) {
                UpstreamHaptics.tap()
                namedStore.delete(selectedNamed)
                selectedNamed.removeAll()
            }
            Button("取消", role: .cancel) { UpstreamHaptics.tap() }
        }
    }

    private var pageHeader: some View {
        HStack(spacing: 8) {
            headerButton("arrow.left", label: selectedNamed.isEmpty ? "返回" : "取消选择") {
                if selectedNamed.isEmpty { dismiss() } else { selectedNamed.removeAll() }
            }
            Text("筛选")
                .font(.system(size: 18))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if selectedNamed.isEmpty {
                // A primary-action menu preserves the reference's single ⊕;
                // long press exposes non-upstream per-group tools, without a permanent segment/card.
                Menu {
                    Button("添加筛选", systemImage: "plus") { editingNamed = NamedFilter() }
                    Button("代理组过滤器", systemImage: "line.3.horizontal.decrease.circle") { showGroupFilters = true }
                    Button("调整顺序", systemImage: "arrow.up.arrow.down") { showReorder = true }
                    Button("筛选说明", systemImage: "info.circle") { showHelp = true }
                } label: {
                    headerIcon("plus.circle")
                } primaryAction: {
                    UpstreamHaptics.tap()
                    editingNamed = NamedFilter()
                }
                .menuIndicator(.hidden)
                .accessibilityLabel("添加筛选")
                .accessibilityHint("轻点添加，长按打开更多操作")
            } else {
                headerButton("trash", label: "删除所选") { showNamedDeleteConfirm = true }
                headerButton("checkmark.circle", label: "全选或取消全选") { toggleSelectAllNamed() }
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .frame(height: 64)
    }

    private func headerIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 21, weight: .regular))
            .frame(width: 44, height: 44)
            .background(FiltersVideoStyle.card, in: Circle())
    }

    private func headerButton(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button { UpstreamHaptics.tap(); action() } label: { headerIcon(systemName) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
    }

    private var namedFiltersList: some View {
        ScrollView {
            if visibleNamed.isEmpty {
                Text(namedStore.filters.isEmpty ? "暂无筛选" : "没有匹配的过滤器")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 180)
                    .accessibilityIdentifier("filters.empty")
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(visibleNamed) { filter in
                        namedFilterRow(filter)
                        if filter.id != visibleNamed.last?.id {
                            Divider().padding(.horizontal, 16)
                        }
                    }
                }
                .background(FiltersVideoStyle.card)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }

    private func namedFilterRow(_ filter: NamedFilter) -> some View {
        let selected = selectedNamed.contains(filter.id)
        return HStack(spacing: 8) {
            Button {
                UpstreamHaptics.tap()
                if selectedNamed.isEmpty { editingNamed = filter } else { toggleSelection(filter.id) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(filter.label)
                        .font(.system(size: 17))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(filter.regex)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(FiltersVideoStyle.regex)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                UpstreamHaptics.tap()
                toggleSelection(filter.id)
            } label: {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19))
                    .foregroundStyle(selected ? FiltersVideoStyle.regex : ConcordTheme.onSurfaceVariant)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("选择 \(filter.label)")
            .accessibilityValue(selected ? "已选择" : "未选择")
            .animation(.easeOut(duration: 0.15), value: selected)
        }
        .frame(minHeight: 63)
        .padding(.leading, 16)
        .padding(.trailing, 2)
        .background(selected ? FiltersVideoStyle.regex.opacity(0.08) : Color.clear)
        .contextMenu {
            Button("编辑", systemImage: "pencil") { editingNamed = filter }
            Button("调整顺序", systemImage: "arrow.up.arrow.down") { showReorder = true }
            Button("删除", systemImage: "trash", role: .destructive) {
                selectedNamed = [filter.id]
                showNamedDeleteConfirm = true
            }
        }
    }

    private func toggleSelection(_ id: String) {
        if selectedNamed.contains(id) { selectedNamed.remove(id) } else { selectedNamed.insert(id) }
    }

    private func installUpstreamDefaultsIfNeeded() {
        // File absence is first-use; an existing [] (intentional deletion), malformed file,
        // or an unavailable App Group must NEVER be replaced or reseeded.
        guard let url = ConfigStore.sharedFileURL(name: "named-filters.json"),
              FiltersVideoLogic.shouldInstallDefaults(
                hasPersistedFile: FileManager.default.fileExists(atPath: url.path),
                isEmpty: namedStore.filters.isEmpty
              ) else { return }
        namedStore.filters = FiltersVideoLogic.upstreamDefaults
        namedStore.save()
    }

    private var reorderSheet: some View {
        NavigationStack {
            List {
                ForEach(namedStore.filters) { filter in Text(filter.label) }
                    .onMove { from, to in
                        namedStore.filters.move(fromOffsets: from, toOffset: to)
                        namedStore.save()
                    }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("调整顺序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { showReorder = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var groupFiltersSheet: some View {
        NavigationStack {
            perGroupFiltersList
                .navigationTitle("代理组过滤器")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { showGroupFilters = false } } }
                .alert("编辑过滤器", isPresented: Binding(
                    get: { editingGroup != nil },
                    set: { if !$0 { editingGroup = nil } }
                )) {
                    TextField("正则表达式", text: $editingFilter)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Button("保存") { UpstreamHaptics.tap(); saveFilter() }
                    Button("取消", role: .cancel) { UpstreamHaptics.tap() }
                } message: {
                    if let group = editingGroup { Text("代理组 \(group) 的过滤器（正则，匹配节点名）。") }
                }
        }
        .presentationDetents([.large])
    }

    // MARK: - Per-group filters (ours-only, unchanged behaviour)

    private var perGroupFiltersList: some View {
        List {
            Section {
                Text("过滤器决定一个代理组里出现哪些节点（正则表达式，匹配节点名）。改动会写入当前配置并保存为覆盖项，订阅更新后仍保留。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if filters.isEmpty {
                Section {
                    Text(loadError ?? "当前配置里没有带过滤器的代理组。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section(header: Text("代理组过滤器").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
                    ForEach(filters, id: \.group) { item in
                        Button {
                            editingGroup = item.group
                            editingFilter = item.filter
                        } label: {
                            HStack {
                                Text(item.group)
                                Spacer()
                                Text(item.filter)
                                    .font(.system(.subheadline, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                    }
                }
            }
            if let message {
                Section {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
    }

    private func load() async {
        switch await profileStore.extractActiveProfileFilters() {
        case .success(let pairs):
            filters = pairs
            loadError = nil
        case .failure(let error):
            loadError = error.localizedDescription
        }
    }

    private func saveFilter() {
        guard let group = editingGroup else { return }
        let filter = editingFilter.trimmingCharacters(in: .whitespaces)
        // B19: validate locally (regex syntax) — no core needed.
        // An empty filter clears the group's filter; anything else
        // must compile as a regular expression. The core still
        // validates on the next apply when it is reachable.
        if !filter.isEmpty {
            do {
                _ = try NSRegularExpression(pattern: filter)
            } catch {
                message = "过滤器无效（正则表达式错误）：\(error.localizedDescription)"
                return
            }
        }
        Task {
            // Record the override, then rewrite the active file.
            proxyStore.filterOverrides[group] = filter
            proxyStore.save()
            guard var text = profileStore.activeProfileYAML() else {
                message = "没有可编辑的当前配置"
                return
            }
            text = CustomProxyStore.bakeFilterOverrides(proxyStore.filterOverrides, into: text)
            message = await profileStore.saveActiveProfileYAML(text)
            await load()
            editingGroup = nil
        }
    }
}

// MARK: - Named-filter form (FlClash _FilterForm)

/// Small draggable sheet: one X / title / check row, then the two white grouped fields.
/// Upstream form checks empty/unique label first; errors do not dismiss or persist.
private struct NamedFilterFormView: View {
    @State private var filter: NamedFilter
    private let original: NamedFilter
    @State private var showDiscardConfirm = false
    let reservedLabels: Set<String>
    var onSave: (NamedFilter) -> Void
    @EnvironmentObject private var ruleStore: RuleStore
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @State private var issueField: FiltersVideoLogic.Field?
    @State private var isChecking = false
    @FocusState private var focusedField: FiltersVideoLogic.Field?

    init(filter: NamedFilter, reservedLabels: Set<String>, onSave: @escaping (NamedFilter) -> Void) {
        _filter = State(initialValue: filter)
        self.original = filter
        self.reservedLabels = reservedLabels
        self.onSave = onSave
    }

    private var isDirty: Bool { filter != original }
    private var isNew: Bool { original.label.isEmpty && original.regex.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                formAction("xmark", label: "取消") {
                    focusedField = nil
                    if isDirty { showDiscardConfirm = true } else { dismiss() }
                }
                Spacer()
                Text(isNew ? "添加" : "编辑")
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if isChecking {
                    ProgressView().frame(width: 44, height: 44)
                } else {
                    formAction("checkmark", label: "保存") { Task { await save() } }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .disabled(isChecking)

            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 16) {
                        Text("标签")
                            .foregroundStyle(issueField == .label ? Color.red : Color.primary)
                        TextField("必填", text: $filter.label)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .focused($focusedField, equals: .label)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .regex }
                            .accessibilityLabel("标签，必填")
                    }
                    .frame(minHeight: 52)
                    Divider()
                    HStack(spacing: 16) {
                        Text("正则")
                            .foregroundStyle(issueField == .regex ? Color.red : Color.primary)
                        TextField(#"(?i)hk|hong\s*kong"#, text: $filter.regex)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .focused($focusedField, equals: .regex)
                            .submitLabel(.done)
                            .onSubmit { Task { await save() } }
                            .accessibilityLabel("正则表达式")
                    }
                    .frame(minHeight: 52)
                }
                .font(.system(size: 16))
                .padding(.horizontal, 16)
                .background(FiltersVideoStyle.card)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .disabled(isChecking)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .accessibilityIdentifier("filters.form.error")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .padding(.horizontal, 16)
        }
        .background(FiltersVideoStyle.background)
        .task { if isNew { focusedField = .label } }
        .onChange(of: filter.label) { _, _ in clearIssue() }
        .onChange(of: filter.regex) { _, _ in clearIssue() }
        .discardChangesGuard(isDirty: isDirty || isChecking, showConfirm: $showDiscardConfirm) { dismiss() }
    }

    private func formAction(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button { UpstreamHaptics.tap(); action() } label: {
            Image(systemName: icon)
                .font(.system(size: 21))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(FiltersVideoStyle.card, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func clearIssue() {
        errorMessage = nil
        issueField = nil
    }

    @MainActor
    private func save() async {
        guard !isChecking else { return }
        if let issue = FiltersVideoLogic.inputIssue(label: filter.label, regex: filter.regex, reservedLabels: reservedLabels) {
            errorMessage = issue.message
            issueField = issue.field
            focusedField = issue.field
            return
        }
        let label = filter.label.trimmingCharacters(in: .whitespacesAndNewlines)
        let regex = filter.regex.trimmingCharacters(in: .whitespacesAndNewlines)
        clearIssue()
        isChecking = true
        defer { isChecking = false }
        // Preserve RPC validation and its offline fallback; these are expressions,
        // never a global enable list and never applied just by selecting a circle.
        await ruleStore.validateFilters([regex])
        if ruleStore.lastError != nil {
            do {
                _ = try NSRegularExpression(pattern: regex)
            } catch {
                issueField = .regex
                errorMessage = "正则表达式无效：\(error.localizedDescription)"
                return
            }
        } else if !ruleStore.filterIssues.isEmpty {
            issueField = .regex
            errorMessage = ruleStore.filterIssues.map { $0.message }.joined(separator: "\n")
            return
        }
        var saved = filter
        saved.label = label
        saved.regex = regex
        onSave(saved)
        focusedField = nil
        dismiss()
    }
}
