import SwiftUI

// MARK: - Override framework UI (FlClash: lib/views/config/override.dart)
// One page per FlClash OverrideView: pick a scope (global, or one
// subscription), enable keys per section (general / DNS / TUN /
// sniffer / NTP), edit their values, and see the YAML the override
// produces. Only enabled keys exist in the override — a key that is
// not enabled leaves the profile's own value alone. A profile's
// keys win over the global ones; the extension merges them into
// config.apply's overlay (see OverrideStore).
//
// The same section editor is reused by TunOverrideView (the TUN
// section on its own page).
//
// v0.2.159: upstream has NO override hub — OverrideView is one
// page per section (General / DNS / TUN / NTP / Sniffer), with an
// app-bar add button and a quick-edit (YAML) app-bar button. The
// hub is kept (it is the override editor's navigation unit in
// this app), restyled to upstream cards; the per-section pages
// match upstream's one-page-per-section shape. The per-profile
// inline section mirrors FlClash's DnsView.profile /
// NtpView.profile / SnifferView.profile (same page, profile
// target). Override keys are NOT added/removed here — only
// restyled (the map did not compare key specs against upstream
// *OverrideKey enums).

struct OverrideView: View {
    @ObservedObject private var store = OverrideStore.shared
    @EnvironmentObject private var profileStore: ProfileStore
    @State private var scope: String? = nil
    /// YAML at page entry, for the apply-on-leave check (FlClash
    /// edits update the target live; ours applies when leaving
    /// with changes, or on 应用覆盖）.
    @State private var baselineYAML: String?
    /// YAML quick-edit sheet (v0.2.165 D): the inline quick-edit
    /// TextEditor is gone — upstream override.dart opens the YAML
    /// editor from the ✎ bar button instead, so the hub ✎ opens
    /// this sheet for the whole scope (section = nil).
    @State private var showYamlSheet = false

    init(scope: String? = nil) {
        _scope = State(initialValue: scope)
    }

    /// Leading icon per override section (the hub rows are nav
    /// rows, so each needs a grey UpstreamRowIcon).
    private func sectionIcon(_ section: OverrideSection) -> String {
        switch section {
        case .general: return "slider.horizontal.3"
        case .dns: return "network"
        case .tun: return "cable.connector"
        case .sniffer: return "antenna.radiowaves.left.and.right"
        case .ntp: return "clock"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("覆盖只对启用的项生效：没启用的项用订阅自己的值。全局覆盖对所有订阅生效，单个订阅的覆盖优先于全局。改动在离开本页时自动应用（VPN 运行时立即生效，否则下次启动 VPN 时生效）。")
                    .font(.footnote)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                UpstreamCardSection(header: "作用范围") {
                    // v0.2.216 P1-13: the whole row is a Button with
                    // Ink (the state layer); the menu is still
                    // opened by the Picker inside — the Button's
                    // action is intentionally empty, there is no
                    // programmatic way to open a Menu Picker.
                    Button {} label: {
                        HStack(spacing: 16) {
                            Text("作用范围")
                                .font(.body)
                                .foregroundStyle(Color(.label))
                            Spacer()
                            Picker("", selection: $scope) {
                                Text("全局（全部订阅）").tag(nil as String?)
                                ForEach(profileStore.profiles) { profile in
                                    Text(profile.name).tag(profile.id.uuidString as String?)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(minHeight: 56)
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                }
                // One page per section (FlClash DnsView / NtpView /
                // SnifferView / TunView + general overrides, each its
                // own OverrideView with its own title and app-bar add
                // button). Tapping a row pushes that section's editor.
                UpstreamCardSection(header: "覆盖分组") {
                    ForEach(OverrideSection.allCases) { section in
                        if section != OverrideSection.allCases.first { UpstreamDivider() }
                        NavigationLink {
                            OverrideSectionPage(section: section, scope: scope).modifier(FullScreenDragBack())
                                .concordNavBarBackground()
                        } label: {
                            UpstreamNavRowContent(
                                icon: sectionIcon(section),
                                title: section.label,
                                value: "\(store.state(scope: scope, section: section).count) 项已启用"
                            )
                        }
                        // v0.2.234 (Part 3): upstream rows are ink
                        // only — no morph (scale + opacity).
                        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
                    }
                }
                // B-131: no YAML preview section (upstream
                // override pages have none — quick-edit opens the
                // editor directly). The ✎ bar button stays: it is
                // the editor entry.
                // B-135 (v0.2.192, P2): no "应用覆盖" button —
                // upstream override pages apply live; leaving the
                // page applies via .onDisappear below
                // (applyOverrides is idempotent). The apply
                // message still shows below when set.
                // v0.2.165 (D): the inline YAML quick-edit card is
                // gone — upstream override.dart opens the YAML
                // editor from the ✎ bar button, so editing now
                // lives in OverrideYamlQuickEditSheet (hub ✎ =
                // whole scope, section-page ✎ = that section).
                if let message = store.applyMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "覆盖")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButton(systemName: "square.and.pencil", label: "快速编辑 YAML") {
                    showYamlSheet = true
                }
            }
        }
        .sheet(isPresented: $showYamlSheet) {
            OverrideYamlQuickEditSheet(scope: scope, section: nil)
                .formSheetChrome()
        }
        .task {
            baselineYAML = store.yamlText(scope: scope)
        }
        .onChange(of: scope) { _, newScope in
            baselineYAML = store.yamlText(scope: newScope)
        }
        .onDisappear {
            // FlClash applies override edits live; ours applies on
            // leaving when anything changed (the explicit 应用覆盖
            // button below does the same on demand).
            if baselineYAML != store.yamlText(scope: scope) {
                Task { await store.applyOverrides() }
            }
        }
    }

    // MARK: - YAML 快速编辑校验（v0.2.55，v0.2.165 D 改为共享静态方法）

    // The hub inline editor is gone; the same validation now serves
    // OverrideYamlQuickEditSheet (whole scope, or one section via
    // flattenOverrideKeys). Only the edited scope / section is
    // replaced — the rest of the stored state is kept.

    /// 把 YAML 文本解析成 scope 的完整覆盖状态（section -> key -> value）。
    /// test-url 是客户端专用的测速地址兜底，预览里不显示，保存时原样保留。
    fileprivate static func validateOverrideYAML(_ text: String, scope: String?) throws -> [String: [String: JSONValue]] {
        let doc = try YamlParser.parse(text)
        // 空文档（或只有注释，如预览的 "# 暂无覆盖项"）= 清空本范围的覆盖
        let top: [String: JSONValue]
        switch doc {
        case .null:
            top = [:]
        case .object(let dict):
            top = dict
        default:
            throw YamlParserError(line: nil, message: "顶层必须是映射（key: value 形式）")
        }
        var out: [String: [String: JSONValue]] = [:]
        for (sectionName, sectionValue) in top {
            guard let section = OverrideSection(rawValue: sectionName) else {
                throw YamlParserError(line: nil, message: "未知的分组「\(sectionName)」，只能是 general、dns、tun、sniffer、ntp")
            }
            guard case .object(let sectionDict) = sectionValue else {
                throw YamlParserError(line: nil, message: "分组「\(sectionName)」的值必须是映射")
            }
            var flat: [String: JSONValue] = [:]
            try flattenOverrideKeys(section: section, dict: sectionDict, prefix: "", into: &flat)
            if !flat.isEmpty {
                out[sectionName] = flat
            }
        }
        if let testURL = OverrideStore.shared.testURL(scope: scope) {
            var general = out["general"] ?? [:]
            general["test-url"] = .string(testURL)
            out["general"] = general
        }
        return out
    }

    /// 把一个分组的嵌套映射展平成点分键（fallback-filter.geoip、
    /// sniff.HTTP），并按该分组的 key spec 逐项校验。stringMap
    /// （nameserver-policy）和 sniff 协议对象整体校验，不再展开。
    fileprivate static func flattenOverrideKeys(section: OverrideSection, dict: [String: JSONValue], prefix: String, into out: inout [String: JSONValue]) throws {
        let specs = OverrideStore.specs(for: section)
        for (key, value) in dict {
            let fullKey = prefix.isEmpty ? key : "\(prefix).\(key)"
            if key.contains(".") {
                guard let spec = specs.first(where: { $0.key == fullKey }) else {
                    throw YamlParserError(line: nil, message: "未知的覆盖项「\(fullKey)」")
                }
                out[fullKey] = try validateOverrideValue(value, spec: spec, key: fullKey)
                continue
            }
            if let spec = specs.first(where: { $0.key == fullKey }) {
                switch spec.kind {
                case .stringMap, .sniff:
                    out[fullKey] = try validateOverrideValue(value, spec: spec, key: fullKey)
                default:
                    if case .object(let nested) = value {
                        try flattenOverrideKeys(section: section, dict: nested, prefix: fullKey, into: &out)
                    } else {
                        out[fullKey] = try validateOverrideValue(value, spec: spec, key: fullKey)
                    }
                }
                continue
            }
            if case .object(let nested) = value {
                try flattenOverrideKeys(section: section, dict: nested, prefix: fullKey, into: &out)
            } else {
                throw YamlParserError(line: nil, message: "未知的覆盖项「\(fullKey)」")
            }
        }
    }

    /// 按 key spec 的 kind 校验一个值（类型、选项范围、数字上下限）。
    fileprivate static func validateOverrideValue(_ value: JSONValue, spec: OverrideKeySpec, key: String) throws -> JSONValue {
        switch spec.kind {
        case .toggle:
            guard case .bool = value else {
                throw YamlParserError(line: nil, message: "「\(key)」应为 true/false")
            }
            return value
        case .text:
            guard case .string = value else {
                throw YamlParserError(line: nil, message: "「\(key)」应为字符串")
            }
            return value
        case .number:
            guard case .int(let number) = value else {
                throw YamlParserError(line: nil, message: "「\(key)」应为整数")
            }
            if let min = spec.min, number < Int64(min) {
                throw YamlParserError(line: nil, message: "「\(key)」不能小于 \(min)")
            }
            if let max = spec.max, number > Int64(max) {
                throw YamlParserError(line: nil, message: "「\(key)」不能大于 \(max)")
            }
            return value
        case .stringList:
            guard case .array(let items) = value else {
                throw YamlParserError(line: nil, message: "「\(key)」应为字符串列表")
            }
            for item in items {
                guard case .string = item else {
                    throw YamlParserError(line: nil, message: "「\(key)」里的每一项都必须是字符串")
                }
            }
            return value
        case .numberList:
            guard case .array(let items) = value else {
                throw YamlParserError(line: nil, message: "「\(key)」应为数字列表")
            }
            for item in items {
                guard case .int = item else {
                    throw YamlParserError(line: nil, message: "「\(key)」里的每一项都必须是整数")
                }
            }
            return value
        case .stringMap:
            guard case .object(let dict) = value else {
                throw YamlParserError(line: nil, message: "「\(key)」应为映射")
            }
            for (_, item) in dict {
                guard case .string = item else {
                    throw YamlParserError(line: nil, message: "「\(key)」的值都必须是字符串")
                }
            }
            return value
        case .options:
            guard case .string(let text) = value else {
                throw YamlParserError(line: nil, message: "「\(key)」应为字符串")
            }
            guard spec.options?.contains(text) == true else {
                throw YamlParserError(line: nil, message: "「\(key)」的值「\(text)」不在可选范围：\((spec.options ?? []).joined(separator: "、"))")
            }
            return value
        case .sniff:
            guard case .object(let dict) = value else {
                throw YamlParserError(line: nil, message: "「\(key)」应为映射")
            }
            let allowed: Set<String> = ["ports", "override-destination"]
            for child in dict.keys where !allowed.contains(child) {
                throw YamlParserError(line: nil, message: "「\(key)」含有无法识别的字段「\(child)」")
            }
            if let ports = dict["ports"] {
                guard case .array(let items) = ports else {
                    throw YamlParserError(line: nil, message: "「\(key)」的 ports 应为列表")
                }
                for item in items {
                    guard case .string = item else {
                        throw YamlParserError(line: nil, message: "「\(key)」的 ports 里的每一项都必须是字符串")
                    }
                }
            }
            if let dest = dict["override-destination"] {
                guard case .bool = dest else {
                    throw YamlParserError(line: nil, message: "「\(key)」的 override-destination 应为 true/false")
                }
            }
            return value
        }
    }
}

// MARK: - YAML quick-edit sheet (FlClash override.dart _handleQuickEdit)

/// The override as YAML text, edited in a sheet opened from the ✎
/// bar button (v0.2.165 D — upstream has no inline YAML editor on
/// the page; the editor is a separate surface). `section == nil`
/// edits the whole scope (hub ✎); otherwise only that section's
/// mapping, and only that section is replaced on save — every
/// other section is kept. Validation is the hub's old inline
/// rule set (OverrideView.validateOverrideYAML /
/// flattenOverrideKeys); an error is shown and the stored state
/// is left untouched. test-url never appears in the text and is
/// preserved on save, as before.
private struct OverrideYamlQuickEditSheet: View {
    let scope: String?
    let section: OverrideSection?
    @ObservedObject private var store = OverrideStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    @State private var error: String?
    /// EditorPage top bar (B-134, upstream editor.dart:376-440):
    /// the plain-text editor's controller (undo/redo/find) plus
    /// the find bar, font size and wrap state for the ⋯ menu.
    @StateObject private var editorController = OverrideYamlEditorController()
    @State private var showFind = false
    @State private var findText = ""
    @State private var findIndex = 0
    /// Shared press for the find prev/next pair (v0.2.218 P2-6):
    /// upstream puts both chevrons in one TonalButtonGroup, so
    /// the pair swells as one unit (UpstreamSharedPressButtonStyle).
    @State private var findBarPressed = false
    @State private var editorFontSize: CGFloat = 14
    @State private var editorWraps = true
    /// The text as opened, for the dirty check on ✓.
    private let originalText: String

    init(scope: String?, section: OverrideSection?) {
        self.scope = scope
        self.section = section
        let initial = Self.initialText(scope: scope, section: section)
        self.originalText = initial
        _draft = State(initialValue: initial)
    }

    private var isDirty: Bool { draft != originalText }

    private var title: String {
        if let section { return "\(section.label) YAML" }
        return "覆盖 YAML"
    }

    private var note: String {
        if let section {
            return "只接受\(section.label)的已知覆盖项；未知项或类型不对会报错并保留原文本。留空会清空该分组的覆盖。"
        }
        return "只接受 general、dns、tun、sniffer、ntp 五个分组和已知的覆盖项；未知项或类型不对会报错并保留原文本。test-url 不在这里编辑（它只保存在 App 内用作测速地址兜底）。"
    }

    /// The text the sheet opens with: one section's mapping, or
    /// the whole scope's YAML for the hub.
    private static func initialText(scope: String?, section: OverrideSection?) -> String {
        let store = OverrideStore.shared
        guard let section else { return store.yamlText(scope: scope) }
        let values = store.state(scope: scope, section: section)
        guard !values.isEmpty else { return "# 暂无覆盖项\n" }
        return YAMLValue.lines(for: .object(OverrideStore.expanded(values)), indent: 0)
            .joined(separator: "\n") + "\n"
    }

    /// Parse + validate one section's mapping into its flat
    /// key/value state (same rules as the whole-scope validator).
    private static func sectionValues(_ text: String, section: OverrideSection, scope: String?) throws -> [String: JSONValue] {
        let doc = try YamlParser.parse(text)
        let top: [String: JSONValue]
        switch doc {
        case .null:
            top = [:]
        case .object(let dict):
            top = dict
        default:
            throw YamlParserError(line: nil, message: "顶层必须是映射（key: value 形式）")
        }
        var flat: [String: JSONValue] = [:]
        try OverrideView.flattenOverrideKeys(section: section, dict: top, prefix: "", into: &flat)
        if section == .general, let testURL = OverrideStore.shared.testURL(scope: scope) {
            flat["test-url"] = .string(testURL)
        }
        return flat
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                if showFind {
                    findBar
                }
                OverrideYamlEditorView(text: $draft, fontSize: editorFontSize, wraps: editorWraps, controller: editorController)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let error {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Color(.label))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        // v0.2.218 P2-6: toolbar text button — Tint.
                        .buttonStyle(UpstreamTintButtonStyle())
                }
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamBarButton(systemName: "magnifyingglass", label: "查找") {
                        showFind.toggle()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamBarButton(systemName: "checkmark", label: "保存") {
                        save()
                    }
                    .disabled(!isDirty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    editorMoreMenu
                }
            }
        }
    }

    /// The ⋯ menu (upstream editor.dart:376-440): undo / redo /
    /// font size (标准·大·特大) / auto-wrap.
    private var editorMoreMenu: some View {
        // v0.2.219 (P4 F): the raw Menu label had no press
        // feedback — UpstreamBarButtonMenu wraps it in
        // UpstreamPressEffect (swell+tint), like every other
        // top-bar ⋯ menu.
        UpstreamBarButtonMenu(systemName: "ellipsis", label: "更多") {
            Button { editorController.undo() } label: {
                Label("撤销", systemImage: "arrow.uturn.backward")
            }
            .disabled(!editorController.canUndo)
            Button { editorController.redo() } label: {
                Label("重做", systemImage: "arrow.uturn.forward")
            }
            .disabled(!editorController.canRedo)
            Menu("字号") {
                ForEach([("标准", CGFloat(14)), ("大", CGFloat(17)), ("特大", CGFloat(20))], id: \.0) { name, size in
                    Button {
                        editorFontSize = size
                    } label: {
                        HStack {
                            Text(name)
                            if editorFontSize == size {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
            Toggle("自动换行", isOn: $editorWraps)
            // v0.2.219 (P4 F): the same menu Toggle in the
            // MitmModules / Scripts editors already carries the
            // style; this one was the odd one out.
            .toggleStyle(UpstreamToggleStyle())
        }
    }

    /// All matches of the find text (case-insensitive, literal) —
    /// the same computation as ConfigEditorView's find bar.
    private var findMatches: [NSRange] {
        guard !findText.isEmpty else { return [] }
        var out: [NSRange] = []
        var searchFrom = draft.startIndex
        while searchFrom < draft.endIndex,
              let range = draft.range(of: findText, options: [.caseInsensitive], range: searchFrom..<draft.endIndex) {
            out.append(NSRange(range, in: draft))
            searchFrom = range.upperBound
        }
        return out
    }

    private var findBar: some View {
        HStack(spacing: 8) {
            TextField("查找", text: $findText)
                .font(.footnote.weight(.semibold))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: findText) { _, _ in findIndex = 0; jumpToFindMatch() }
            if !findText.isEmpty {
                Text(findMatches.isEmpty ? "无匹配" : "\(findIndex + 1)/\(findMatches.count)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            // v0.2.218 P2-6: upstream TonalButtonGroup — the pair
            // is one press unit (SharedPress): either chevron held
            // swells + tints the pair together. The TextField and
            // the count stay outside the group, so they never scale.
            MergedPressEffect(isPressed: findBarPressed, longestSide: 44) {
                HStack(spacing: 0) {
                    Button { stepFind(by: -1) } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $findBarPressed))
                    .disabled(findMatches.isEmpty)
                    Button { stepFind(by: 1) } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $findBarPressed))
                    .disabled(findMatches.isEmpty)
                }
            }
        }
    }

    private func jumpToFindMatch() {
        guard !findMatches.isEmpty else { return }
        editorController.select(findMatches[findIndex])
    }

    private func stepFind(by delta: Int) {
        guard !findMatches.isEmpty else { return }
        findIndex = (findIndex + delta + findMatches.count) % findMatches.count
        jumpToFindMatch()
    }

    private func save() {
        do {
            if let section {
                let values = try Self.sectionValues(draft, section: section, scope: scope)
                store.replaceSection(scope: scope, section: section, values: values)
            } else {
                let values = try OverrideView.validateOverrideYAML(draft, scope: scope)
                store.replaceScope(scope: scope, values: values)
            }
            error = nil
            dismiss()
        } catch let saveError {
            error = saveError.localizedDescription
        }
    }
}

/// One section on its own page (FlClash override.dart: one
/// OverrideView per section).
private struct OverrideSectionPage: View {
    let section: OverrideSection
    let scope: String?
    @State private var editableScope: String?

    init(section: OverrideSection, scope: String?) {
        self.section = section
        self.scope = scope
        _editableScope = State(initialValue: scope)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // B-128: an independent section page has no inline
                // "添加覆盖项" row — add lives in the top bar ⊕
                // only (upstream override.dart:560-580). B-129:
                // quick-edit ✎ exists only for NTP and Sniffer
                // (the specs with the OverrideQuickEdit mixin);
                // TUN / general / DNS-global have none.
                OverrideSectionEditorCard(section: section, scope: $editableScope, showToolbarAdd: true, showToolbarQuickEdit: section == .ntp || section == .sniffer, showInlineAddRow: false)
            }
            .padding(.horizontal, 16)
            .padding(.top, 40)
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: section.label)
    }
}

// MARK: - One section's override editor (shared by OverrideView
// and TunOverrideView)

struct OverrideSectionEditor: View {
    let section: OverrideSection
    @Binding var scope: String?
    /// Show the + add button in the page's top-right bar (v0.2.165
    /// C): off by default — the editor is also embedded in pages
    /// that must not gain a bar button (e.g. the inline section on
    /// the DNS page enables it; other embeddings leave it off).
    let showToolbarAdd: Bool
    /// Show the ✎ quick-edit button next to it (v0.2.165 D):
    /// upstream OverrideView carries add + quick-edit together.
    /// Off by default, enabled at the same call sites as the +.
    let showToolbarQuickEdit: Bool
    /// Show the inline "添加覆盖项" row (B-128): upstream's
    /// independent OverrideView pages add from the top bar ⊕ only;
    /// the inline row exists only in embedded OverrideSections
    /// (override.dart:614-655).
    let showInlineAddRow: Bool
    @ObservedObject private var store = OverrideStore.shared
    @State private var showAddSheet = false
    @State private var showYamlSheet = false

    init(section: OverrideSection, scope: Binding<String?>, showToolbarAdd: Bool = false, showToolbarQuickEdit: Bool = false, showInlineAddRow: Bool = true) {
        self.section = section
        self._scope = scope
        self.showToolbarAdd = showToolbarAdd
        self.showToolbarQuickEdit = showToolbarQuickEdit
        self.showInlineAddRow = showInlineAddRow
    }

    private var enabledKeys: [String] {
        store.state(scope: scope, section: section).keys.sorted()
    }

    private var remainingSpecs: [OverrideKeySpec] {
        let enabled = Set(enabledKeys)
        return OverrideStore.specs(for: section).filter { spec in
            guard !enabled.contains(spec.key) else { return false }
            // v0.2.234: the general section offers only the four
            // upstream items (see OverrideSectionEditorCard).
            if section == .general, (spec.key == "routing-mark" || spec.key == "geodata-loader") {
                return false
            }
            // v0.2.247 (Package E): the GLOBAL DNS page offers
            // only the 15 upstream normalProfileKeys
            // (OverrideStore.dnsGlobalKeys). The other 16 keys
            // are per-profile only (scope != nil keeps all 31).
            // Only the add path is closed: an already-enabled key
            // stays visible and removable (same precedent as the
            // v0.2.234 general filter).
            if section == .dns, scope == nil, !OverrideStore.dnsGlobalKeys.contains(spec.key) {
                return false
            }
            // C13-c2 (MuYu tunCongestionAvailable): the
            // congestion-controller key is only offered when the
            // core reports a congestion controller. Unknown (never
            // queried — nil) still offers it: the TUN page
            // refreshes on appear, and hiding the key before any
            // query would orphan it for users who never open the
            // TUN page. An already-enabled key stays editable even
            // when the core reports none (removing it silently
            // would lose the user's value).
            if section == .tun, spec.key == "congestion-controller",
               let controllers = store.congestionControllers, controllers.isEmpty {
                return false
            }
            return true
        }
    }

    /// v0.2.247 (Package E): upstream's add-entry label depends on
    /// the target (override.dart:81 vs :138). The global patch
    /// target says "添加覆写项" (addOverrideEntry, l10n_zh:1032);
    /// a per-profile target says "添加设置项" (addSettingEntry,
    /// l10n_zh:1041). The old code said "添加覆写项" everywhere
    /// (right for global, wrong for per-profile) and the toolbar
    /// said "添加覆盖项", which is not an upstream string at all.
    private var addEntryLabel: String {
        scope == nil ? "添加覆写项" : "添加设置项"
    }

    /// v0.2.247 (Package E): upstream's empty state
    /// (override.dart:553-560 — NullStatus label =
    /// nullTip(target.entries), description = target.description).
    /// Global DNS: "暂无覆写项" + dnsOverrideDesc (l10n_zh:1029
    /// overrideEntries + :1692 nullTip + :1035 dnsOverrideDesc);
    /// per-profile DNS: "暂无设置项" + profileSettingsDesc
    /// (l10n_zh:1038 settingEntries + :1692 + :1044).
    /// Other sections keep the existing strings (follow-up, not
    /// this package).
    private var emptyStateTitle: String {
        guard section == .dns else { return "暂无已启用的覆盖项" }
        return scope == nil ? "暂无覆写项" : "暂无设置项"
    }

    private var emptyStateDescription: String {
        guard section == .dns else {
            return showInlineAddRow ? "点下面的「添加覆写项」启用一项。" : "点右上角 ⊕ 添加一项。"
        }
        return scope == nil
            ? "添加的项覆写 URL 和文件配置的 DNS。"
            : "仅作用于当前配置，未添加的项使用默认值。"
    }

    var body: some View {
        Section(section.label) {
            // B-130: upstream NullStatus — an empty section shows
            // an illustration + a tonal "添加…" button (upstream
            // override.dart:581-596), not a footnote.
            if enabledKeys.isEmpty {
                VStack(spacing: 12) {
                    ContentUnavailableView(
                        emptyStateTitle,
                        systemImage: "square.stack",
                        description: Text(emptyStateDescription)
                    )
                    Button(addEntryLabel) {
                        showAddSheet = true
                    }
                    .font(.headline)
                    .foregroundStyle(Color(.label))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(ConcordTheme.tonalFill, in: Capsule())
                    // v0.2.216 P1-14: a tonal capsule button swells
                    // on press. Longest side is the capsule's
                    // ~90pt width.
                    .buttonStyle(UpstreamSwellButtonStyle(longestSide: 90))
                    .disabled(remainingSpecs.isEmpty)
                }
                .frame(maxWidth: .infinity)
            }
            ForEach(enabledKeys, id: \.self) { key in
                if let spec = OverrideStore.specs(for: section).first(where: { $0.key == key }) {
                    OverrideKeyRow(section: section, scope: $scope, spec: spec)
                }
            }
            // v0.2.234: hidden, not disabled, when nothing
            // remains to add (upstream listed.length <
            // spec.values.length).
            if showInlineAddRow, !remainingSpecs.isEmpty {
                Button {
                    showAddSheet = true
                } label: {
                    Label(addEntryLabel, systemImage: "plus.circle")
                }
                // v0.2.216 P1-14: the row-inline 添加 button
                // swells. Longest side is the label's ~120pt width
                // (icon + 添加覆写项）.
                .buttonStyle(UpstreamSwellButtonStyle(longestSide: 120))
            }
        }
        .sheet(isPresented: $showAddSheet) {
            OverrideAddSheet(section: section, scope: $scope, specs: remainingSpecs) {
                showAddSheet = false
            }
            .formSheetChrome()
        }
        .sheet(isPresented: $showYamlSheet) {
            OverrideYamlQuickEditSheet(scope: scope, section: section)
                .formSheetChrome()
        }
        .toolbar {
            if showToolbarAdd {
                ToolbarItem(placement: .topBarTrailing) {
                    // v0.2.198: tonal pill via tonal: true (painted
                    // inside the label by the component).
                    // User request, IMG_1509.
                    UpstreamBarButton(systemName: "plus", label: addEntryLabel, tonal: true) {
                        showAddSheet = true
                    }
                    .disabled(remainingSpecs.isEmpty)
                }
            }
            if showToolbarQuickEdit {
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamBarButton(systemName: "square.and.pencil", label: "快速编辑 YAML") {
                        showYamlSheet = true
                    }
                }
            }
        }
    }
}

/// Card version of OverrideSectionEditor (v0.2.159): the same
/// enabled-key rows + add button inside an UpstreamCardSection,
/// for the ScrollView pages (OverrideSectionPage, the per-profile
/// inline card). The Section version above is kept unchanged for
/// TunOverrideView, which still embeds it in a List.
/// Upstream display labels for the general section (override.dart
/// _generalOverrideSpec). The store's labels differ — 测速地址 /
/// 统一延迟测试 / TCP 并发 / the ipv6 + test-url descriptions —
/// and OverrideStore is NOT in this task's file set, so the
/// mapping lives at the display sites (the add sheet + the key
/// row) instead of in the spec.
private func generalOverrideDisplayLabel(section: OverrideSection, spec: OverrideKeySpec) -> String {
    guard section == .general else { return spec.label }
    switch spec.key {
    case "test-url": return "测速链接"
    case "unified-delay": return "统一延迟"
    case "tcp-concurrent": return "TCP并发"
    default: return spec.label
    }
}

private func generalOverrideDisplayDescription(section: OverrideSection, spec: OverrideKeySpec) -> String? {
    guard section == .general else { return spec.description }
    switch spec.key {
    case "test-url": return nil
    case "ipv6": return "开启 IPv6 后才会接收 IPv6 流量。"
    default: return spec.description
    }
}

struct OverrideSectionEditorCard: View {
    let section: OverrideSection
    @Binding var scope: String?
    /// Show the + add button in the page's top-right bar (v0.2.165
    /// C): off by default — the card is also embedded in the
    /// Settings 常规 page, which must not gain a bar button.
    let showToolbarAdd: Bool
    /// Show the ✎ quick-edit button next to it (v0.2.165 D):
    /// upstream OverrideView carries add + quick-edit together.
    /// Off by default, enabled at the same call sites as the +.
    let showToolbarQuickEdit: Bool
    /// Show the inline "添加覆盖项" row (B-128): upstream's
    /// independent OverrideView pages add from the top bar ⊕ only;
    /// the inline row exists only in embedded OverrideSections
    /// (override.dart:614-655).
    let showInlineAddRow: Bool
    /// Embedded in another card (v0.2.234): render the enabled
    /// rows + the inline add row WITHOUT the card wrapper, the
    /// header, the empty state, or the tonal "添加…" button —
    /// the host card (Settings 常规 → 核心） owns the chrome.
    /// The SettingsView 常规 page passes true.
    let embedded: Bool
    @ObservedObject private var store = OverrideStore.shared
    @State private var showAddSheet = false
    @State private var showYamlSheet = false

    init(section: OverrideSection, scope: Binding<String?>, showToolbarAdd: Bool = false, showToolbarQuickEdit: Bool = false, showInlineAddRow: Bool = true, embedded: Bool = false) {
        self.section = section
        self._scope = scope
        self.showToolbarAdd = showToolbarAdd
        self.showToolbarQuickEdit = showToolbarQuickEdit
        self.showInlineAddRow = showInlineAddRow
        self.embedded = embedded
    }

    private var enabledKeys: [String] {
        store.state(scope: scope, section: section).keys.sorted()
    }

    private var remainingSpecs: [OverrideKeySpec] {
        let enabled = Set(enabledKeys)
        return OverrideStore.specs(for: section).filter { spec in
            guard !enabled.contains(spec.key) else { return false }
            // v0.2.234: the general section has exactly FOUR
            // upstream items — routing-mark and geodata-loader
            // are dead UI on iOS (no effect) and are NOT offered
            // in the add sheet. Already-enabled rows of those
            // two keys stay visible (user data; their row delete
            // still works) — only the add path is closed.
            if section == .general, (spec.key == "routing-mark" || spec.key == "geodata-loader") {
                return false
            }
            // v0.2.247 (Package E): the GLOBAL DNS page offers
            // only the 15 upstream normalProfileKeys
            // (OverrideStore.dnsGlobalKeys). The other 16 keys
            // are per-profile only (scope != nil keeps all 31).
            // Only the add path is closed: an already-enabled key
            // stays visible and removable (same precedent as the
            // general filter above). This Card variant serves the
            // generic Override hub's DNS section page, so the
            // filter must live here too — otherwise the hub would
            // offer the 16 per-profile-only keys globally.
            if section == .dns, scope == nil, !OverrideStore.dnsGlobalKeys.contains(spec.key) {
                return false
            }
            if section == .tun, spec.key == "congestion-controller",
               let controllers = store.congestionControllers, controllers.isEmpty {
                return false
            }
            return true
        }
    }

    /// v0.2.247 (Package D): same scope-dependent treatment
    /// E gave the Section editor — upstream's add-entry label
    /// depends on the target (override.dart:81 vs :138). The
    /// global patch target says "添加覆写项"
    /// (addOverrideEntry, l10n_zh:1032); a per-profile target
    /// says "添加设置项" (addSettingEntry, l10n_zh:1041).
    private var addEntryLabel: String {
        scope == nil ? "添加覆写项" : "添加设置项"
    }

    /// v0.2.247 (Package D): same as the Section editor.
    /// Global DNS: "暂无覆写项" + dnsOverrideDesc; per-profile
    /// DNS: "暂无设置项" + profileSettingsDesc. Other sections
    /// keep the existing strings.
    private var emptyStateTitle: String {
        guard section == .dns else { return "暂无已启用的覆盖项" }
        return scope == nil ? "暂无覆写项" : "暂无设置项"
    }

    private var emptyStateDescription: String {
        guard section == .dns else {
            return showInlineAddRow ? "点下面的「添加覆写项」启用一项。" : "点右上角 ⊕ 添加一项。"
        }
        return scope == nil
            ? "添加的项覆写 URL 和文件配置的 DNS。"
            : "仅作用于当前配置，未添加的项使用默认值。"
    }

    /// The enabled rows + the inline add row, shared by the
    /// card mode and the embedded mode.
    @ViewBuilder
    private var editorRows: some View {
        ForEach(Array(enabledKeys.enumerated()), id: \.element) { index, key in
            if index > 0 { UpstreamDivider(leading: 16) }
            if let spec = OverrideStore.specs(for: section).first(where: { $0.key == key }) {
                OverrideKeyRow(section: section, scope: $scope, spec: spec)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
        }
        // v0.2.234: upstream's add row is an accent ⊕ + accent
        // text (addEntryLabel, scope-dependent since v0.2.247 D)
        // — and it is HIDDEN, not disabled,
        // when nothing remains to add (upstream listed.length <
        // spec.values.length).
        if showInlineAddRow, !remainingSpecs.isEmpty {
            if !enabledKeys.isEmpty { UpstreamDivider(leading: 16) }
            Button {
                showAddSheet = true
            } label: {
                HStack(spacing: 16) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 22))
                        .foregroundStyle(ConcordTheme.accent)
                    Text(addEntryLabel)
                        .font(.body)
                        .foregroundStyle(ConcordTheme.accent)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 56)
            }
            .buttonStyle(UpstreamInkButtonStyle())
        }
    }

    var body: some View {
        Group {
            if embedded {
                editorRows
            } else {
                UpstreamCardSection(header: section.label) {
                    // B-130: upstream NullStatus — an empty section shows
                    // an illustration + a tonal "添加…" button (upstream
                    // override.dart:581-596), not a footnote.
                    if enabledKeys.isEmpty {
                        VStack(spacing: 12) {
                            ContentUnavailableView(
                                emptyStateTitle,
                                systemImage: "square.stack",
                                description: Text(emptyStateDescription)
                            )
                            Button(addEntryLabel) {
                                showAddSheet = true
                            }
                            .font(.headline)
                            .foregroundStyle(Color(.label))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(ConcordTheme.tonalFill, in: Capsule())
                            // v0.2.216 P1-14: a tonal capsule button swells
                            // on press. Longest side is the capsule's
                            // ~90pt width.
                            .buttonStyle(UpstreamSwellButtonStyle(longestSide: 90))
                            .disabled(remainingSpecs.isEmpty)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    editorRows
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            OverrideAddSheet(section: section, scope: $scope, specs: remainingSpecs) {
                showAddSheet = false
            }
            .formSheetChrome()
        }
        .sheet(isPresented: $showYamlSheet) {
            OverrideYamlQuickEditSheet(scope: scope, section: section)
                .formSheetChrome()
        }
        .toolbar {
            if showToolbarAdd {
                ToolbarItem(placement: .topBarTrailing) {
                    // v0.2.198: tonal pill via tonal: true (painted
                    // inside the label by the component).
                    // User request, IMG_1509.
                    UpstreamBarButton(systemName: "plus", label: addEntryLabel, tonal: true) {
                        showAddSheet = true
                    }
                    .disabled(remainingSpecs.isEmpty)
                }
            }
            if showToolbarQuickEdit {
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamBarButton(systemName: "square.and.pencil", label: "快速编辑 YAML") {
                        showYamlSheet = true
                    }
                }
            }
        }
    }
}

// MARK: - Inline per-profile override section (C7-c1 / C9-c1 / C12-c1)

/// The per-profile half of a settings page (FlClash: DnsView.profile
/// / NtpView.profile / SnifferView.profile — each is an OverrideView
/// with a profile target, global patch + per-profile keys on the
/// same page). The page's own base fields are the global patch; this
/// section edits ONE subscription's overrides in place, instead of
/// linking out to the generic OverrideView. Pick a subscription to
/// reveal its editor; the overrides save immediately (the store
/// writes overrides.json on every edit) and are applied when
/// leaving the page (B-135: no "应用覆盖" button).
struct InlineProfileOverrideSection: View {
    let section: OverrideSection
    @EnvironmentObject private var profileStore: ProfileStore
    @ObservedObject private var store = OverrideStore.shared
    @State private var scope: String? = nil
    /// v0.2.219 (P4 F): press tracking for the scope row below —
    /// the LogRowView pattern (LogsView.swift), not a nested Button
    /// (a Button inside a List row miscalculates row heights).
    /// Same fix C group made in TunOverrideView:55-103.
    @State private var scopePressed = false

    var body: some View {
        Section("按订阅覆盖") {
            Picker("订阅", selection: $scope) {
                Text("选择订阅…").tag(nil as String?)
                ForEach(profileStore.profiles) { profile in
                    Text(profile.name).tag(profile.id.uuidString as String?)
                }
            }
            .pickerStyle(.menu)
            // v0.2.219 (P4 F): the in-row Menu Picker gets no
            // ButtonStyle and no List highlight, so the row had
            // zero press feedback. Upstream ListItem.options
            // (list_item.dart:351-359) opens the menu on a tap
            // anywhere on the row behind a PressSurface, and the
            // card twin of this row already got Button + Ink in
            // v0.2.216 (P1-13, below). This page is a List, so the
            // LogRowView pattern instead: a simultaneous
            // zero-distance drag tracks the press and an Ink
            // overlay paints it; the Menu still receives the tap.
            // A drag past 10pt is a list scroll and drops the Ink.
            // Corner radius 10 fits the insetGrouped cell (same as
            // LogRowView; same fix as TunOverrideView:55-103).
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
            if scope == nil {
                Text("选一个订阅，在这里单独覆盖\(section.label)；没有覆盖的订阅用上面的全局设置。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        if scope != nil {
            Group {
                OverrideSectionEditor(section: section, scope: $scope, showToolbarAdd: true, showToolbarQuickEdit: true)
                Section {
                    Text("覆盖只对该订阅生效；没有覆盖的项用上面的全局设置。VPN 运行时立即生效，否则下次启动 VPN 时生效。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            // B-135 (P2): no "应用覆盖" button — edits persist
            // live via setValue→save, and leaving the page applies
            // them (applyOverrides is idempotent: save, then
            // configApply when the VPN is running).
            .onDisappear {
                Task { await store.applyOverrides() }
            }
        }
    }
}

/// Card version of InlineProfileOverrideSection (v0.2.159) for the
/// ScrollView pages (NTP, Sniffer). The Section version above is
/// kept unchanged for DnsSettingsView, which still embeds it in a
/// List.
struct InlineProfileOverrideCard: View {
    let section: OverrideSection
    /// Show the + add button in the page's top-right bar (v0.2.165
    /// C): the NTP page enables it; the Sniffer page leaves it off.
    let showToolbarAdd: Bool
    /// Show the ✎ quick-edit button next to it (v0.2.165 D):
    /// same call sites as the +.
    let showToolbarQuickEdit: Bool
    @EnvironmentObject private var profileStore: ProfileStore
    @ObservedObject private var store = OverrideStore.shared
    @State private var scope: String? = nil

    init(section: OverrideSection, showToolbarAdd: Bool = false, showToolbarQuickEdit: Bool = false) {
        self.section = section
        self.showToolbarAdd = showToolbarAdd
        self.showToolbarQuickEdit = showToolbarQuickEdit
    }

    var body: some View {
        UpstreamCardSection(header: "按订阅覆盖") {
            // v0.2.216 P1-13: the whole row is a Button with Ink
            // (the state layer); the menu is still opened by the
            // Picker inside — the Button's action is intentionally
            // empty, there is no programmatic way to open a Menu
            // Picker.
            Button {} label: {
                HStack(spacing: 16) {
                    Text("订阅")
                        .font(.body)
                        .foregroundStyle(Color(.label))
                    Spacer()
                    Picker("", selection: $scope) {
                        Text("选择订阅…").tag(nil as String?)
                        ForEach(profileStore.profiles) { profile in
                            Text(profile.name).tag(profile.id.uuidString as String?)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 56)
            }
            .buttonStyle(UpstreamInkButtonStyle())
            if scope == nil {
                UpstreamDivider(leading: 16)
                Text("选一个订阅，在这里单独覆盖\(section.label)；没有覆盖的订阅用上面的全局设置。")
                    .font(.footnote)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
        }
        if scope != nil {
            Group {
                OverrideSectionEditorCard(section: section, scope: $scope, showToolbarAdd: showToolbarAdd, showToolbarQuickEdit: showToolbarQuickEdit)
                Text("覆盖只对该订阅生效；没有覆盖的项用上面的全局设置。VPN 运行时立即生效，否则下次启动 VPN 时生效。")
                    .font(.footnote)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
            }
            // B-135 (P2): no "应用覆盖" button — edits persist
            // live via setValue→save, and leaving the page applies
            // them (applyOverrides is idempotent: save, then
            // configApply when the VPN is running).
            .onDisappear {
                Task { await store.applyOverrides() }
            }
        }
    }
}

/// The add sheet: the section's remaining keys with their
/// descriptions. Tapping one enables it at its default value.
/// Add-override sheet (upstream showOverrideAddSheet /
/// SelectionSheet, override.dart:520-560): tapping an item adds it
/// at its default and REMOVES that row from the sheet — the sheet
/// closes only when the LAST item is picked (removeOnSelect).
private struct OverrideAddSheet: View {
    let section: OverrideSection
    @Binding var scope: String?
    let specs: [OverrideKeySpec]
    let onDone: () -> Void
    @ObservedObject private var store = OverrideStore.shared
    @Environment(\.dismiss) private var dismiss
    /// The items still offered — a picked item leaves this list
    /// (upstream removeOnSelect); the sheet closes when empty.
    @State private var visibleSpecs: [OverrideKeySpec]

    init(section: OverrideSection, scope: Binding<String?>, specs: [OverrideKeySpec], onDone: @escaping () -> Void) {
        self.section = section
        self._scope = scope
        self.specs = specs
        self.onDone = onDone
        self._visibleSpecs = State(initialValue: specs)
    }

    var body: some View {
        NavigationStack {
            List {
                // Upstream SelectionSheet section label.
                Section("选项") {
                    ForEach(visibleSpecs, id: \.key) { spec in
                        Button {
                            store.addKey(scope: scope, section: section, key: spec.key)
                            visibleSpecs.removeAll { $0.key == spec.key }
                            if visibleSpecs.isEmpty {
                                dismiss()
                                onDone()
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(generalOverrideDisplayLabel(section: section, spec: spec))
                                if let description = generalOverrideDisplayDescription(section: section, spec: spec) {
                                    Text(description)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(UpstreamInkButtonStyle(revealDelay: .milliseconds(150)))
                    }
                }
            }
            // v0.2.247 (Package E): the sheet title is the
            // target's add-entry label (override.dart:425) —
            // "添加覆写项" for a global patch target, "添加设置项"
            // for a per-profile target.
            .navigationTitle(scope == nil ? "添加覆写项" : "添加设置项")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // v0.2.234: × white circle (was a text 取消）.
                    UpstreamWhiteCircleBarButton(systemName: "xmark", label: "取消") {
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - One enabled key's editor row

private struct OverrideKeyRow: View {
    let section: OverrideSection
    @Binding var scope: String?
    let spec: OverrideKeySpec
    @ObservedObject private var store = OverrideStore.shared

    private var value: JSONValue? {
        store.state(scope: scope, section: section)[spec.key]
    }

    /// Upstream display label/description for the general section
    /// (see generalOverrideDisplayLabel above — the store's
    /// labels are mapped at the display site, not in the spec).
    private var displayLabel: String {
        generalOverrideDisplayLabel(section: section, spec: spec)
    }

    private var displayDescription: String? {
        generalOverrideDisplayDescription(section: section, spec: spec)
    }

    var body: some View {
        // v0.2.216 P1-13: an options row (Menu Picker value) is
        // whole-row tappable — the row is a Button with Ink and
        // the menu is still opened by the Picker inside (the
        // Button's action is intentionally empty). Only the
        // .options kind is wrapped: the shared row also hosts
        // TextFields and Toggles for the other kinds, which must
        // not sit under a Button.
        if spec.kind == .options {
            Button {} label: {
                rowContent
            }
            .buttonStyle(UpstreamInkButtonStyle())
        } else {
            rowContent
        }
    }

    /// The row itself (shared by the wrapped .options case and
    /// every other kind).
    private var rowContent: some View {
        // B-132: upstream ConfigToggleItem/ConfigTextItem
        // (override.dart:200-280) — title left, control right, one
        // row. The sniff editor is a stacked control (segmented
        // picker + port list) that cannot sit in one row, so it
        // alone stays below the label.
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    store.removeKey(scope: scope, section: section, key: spec.key)
                } label: {
                    Image(systemName: "minus.circle")
                        .foregroundStyle(.red)
                }
                // v0.2.216 P1-14: the delete circle swells on press.
                .buttonStyle(UpstreamSwellButtonStyle())
                Text(displayLabel)
                if spec.kind != .sniff {
                    Spacer()
                    editor
                }
            }
            if spec.kind == .sniff {
                editor
            }
            if let description = displayDescription {
                Text(description)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var editor: some View {
        switch spec.kind {
        case .toggle:
            Toggle(displayLabel, isOn: boolBinding())
                .labelsHidden()
                .toggleStyle(UpstreamToggleStyle(hidesLabel: true))
        case .text:
            TextField(displayLabel, text: stringBinding())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .multilineTextAlignment(.trailing)
        case .number:
            HStack {
                TextField(displayLabel, value: intBinding(), format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
        case .stringList:
            NavigationLink("编辑列表（\(stringListBinding().wrappedValue.count) 项）") {
                OverrideStringListPage(title: displayLabel, items: stringListBinding()).modifier(FullScreenDragBack())
            }
        case .numberList:
            NavigationLink("编辑列表（\(numberListBinding().wrappedValue.count) 项）") {
                OverrideNumberListPage(title: displayLabel, items: numberListBinding()).modifier(FullScreenDragBack())
            }
        case .stringMap:
            NavigationLink("编辑映射（\(stringMapBinding().wrappedValue.count) 项）") {
                OverrideStringMapPage(title: displayLabel, items: stringMapBinding()).modifier(FullScreenDragBack())
            }
        case .options:
            Picker(displayLabel, selection: stringBinding()) {
                ForEach(spec.options ?? [], id: \.self) { option in
                    Text(spec.optionLabels?[option] ?? option).tag(option)
                }
            }
            .pickerStyle(.menu)
        case .sniff:
            SniffOverrideEditor(
                ports: sniffPortsBinding(),
                overrideDest: sniffDestBinding()
            )
        }
    }

    private func boolBinding() -> Binding<Bool> {
        Binding(
            get: {
                if case .bool(let v) = value { return v }
                if case .bool(let d) = spec.defaultValue { return d }
                return false
            },
            set: { store.setValue(scope: scope, section: section, key: spec.key, value: .bool($0)) }
        )
    }

    private func stringBinding() -> Binding<String> {
        Binding(
            get: {
                if case .string(let v) = value { return v }
                if case .string(let d) = spec.defaultValue { return d }
                return ""
            },
            set: { store.setValue(scope: scope, section: section, key: spec.key, value: .string($0)) }
        )
    }

    private func intBinding() -> Binding<Int> {
        Binding(
            get: {
                if case .int(let v) = value { return Int(v) }
                if case .int(let d) = spec.defaultValue { return Int(d) }
                return 0
            },
            set: { new in
                var clamped = new
                if let min = spec.min { clamped = max(min, clamped) }
                if let max = spec.max { clamped = min(max, clamped) }
                store.setValue(scope: scope, section: section, key: spec.key, value: .int(Int64(clamped)))
            }
        )
    }

    private func stringListBinding() -> Binding<[String]> {
        Binding(
            get: {
                guard case .array(let items) = value else { return [] }
                return items.compactMap { if case .string(let s) = $0 { return s } else { return nil } }
            },
            set: { store.setValue(scope: scope, section: section, key: spec.key, value: .array($0.map(JSONValue.string))) }
        )
    }

    private func numberListBinding() -> Binding<[Int]> {
        Binding(
            get: {
                guard case .array(let items) = value else { return [] }
                return items.compactMap { if case .int(let n) = $0 { return Int(n) } else { return nil } }
            },
            set: { store.setValue(scope: scope, section: section, key: spec.key, value: .array($0.map { JSONValue.int(Int64($0)) })) }
        )
    }

    private func stringMapBinding() -> Binding<[String: String]> {
        Binding(
            get: {
                guard case .object(let dict) = value else { return [:] }
                var out: [String: String] = [:]
                for (k, v) in dict {
                    if case .string(let s) = v { out[k] = s }
                }
                return out
            },
            set: { store.setValue(scope: scope, section: section, key: spec.key, value: .object($0.mapValues(JSONValue.string))) }
        )
    }

    private func sniffPortsBinding() -> Binding<[String]> {
        Binding(
            get: {
                guard case .object(let dict) = value,
                      case .array(let ports) = dict["ports"] else { return [] }
                return ports.compactMap { if case .string(let s) = $0 { return s } else { return nil } }
            },
            set: { ports in
                var dict: [String: JSONValue] = [:]
                if case .object(let current) = value { dict = current }
                dict["ports"] = .array(ports.map(JSONValue.string))
                store.setValue(scope: scope, section: section, key: spec.key, value: .object(dict))
            }
        )
    }

    private func sniffDestBinding() -> Binding<Bool?> {
        Binding(
            get: {
                guard case .object(let dict) = value,
                      case .bool(let b) = dict["override-destination"] else { return nil }
                return b
            },
            set: { dest in
                var dict: [String: JSONValue] = [:]
                if case .object(let current) = value { dict = current }
                if let dest {
                    dict["override-destination"] = .bool(dest)
                } else {
                    dict.removeValue(forKey: "override-destination")
                }
                store.setValue(scope: scope, section: section, key: spec.key, value: .object(dict))
            }
        )
    }
}

/// One sniff protocol's override editor: ports + the
/// override-destination choice (inherit / on / off).
private struct SniffOverrideEditor: View {
    @Binding var ports: [String]
    @Binding var overrideDest: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("覆盖目标地址", selection: $overrideDest) {
                Text("跟随").tag(nil as Bool?)
                Text("覆盖开").tag(true as Bool?)
                Text("覆盖关").tag(false as Bool?)
            }
            .pickerStyle(.segmented)
            StringListEditor(items: $ports, placeholder: "端口或范围，如 8080", embeddedInCard: true)
        }
    }
}

// MARK: - Override list / map editor pages

private struct OverrideStringListPage: View {
    let title: String
    @Binding var items: [String]
    /// Draft (B-133, upstream list_edit_view.dart:180-230): edits
    /// land in the draft; ✓ writes it back, ↺ resets it, ⊕ adds
    /// a blank row. Leaving without ✓ discards the draft.
    @State private var draft: [String]

    init(title: String, items: Binding<[String]>) {
        self.title = title
        self._items = items
        _draft = State(initialValue: items.wrappedValue)
    }

    private var isDirty: Bool { draft != items }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                UpstreamCardSection(header: nil) {
                    StringListEditor(items: $draft, placeholder: "添加一项", embeddedInCard: true)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 40)
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButtonGroup(
                    firstSystemName: "checkmark",
                    firstLabel: "保存",
                    firstAction: { items = draft },
                    firstDisabled: !isDirty,
                    secondSystemName: "arrow.counterclockwise",
                    secondLabel: "重置",
                    secondAction: { draft = items },
                    secondDisabled: !isDirty
                )
            }
            ToolbarItem(placement: .topBarTrailing) {
                // v0.2.198: tonal pill via tonal: true (painted
                // inside the label by the component).
                // User request, IMG_1509.
                UpstreamBarButton(systemName: "plus", label: "新增", tonal: true) {
                    draft.append("")
                }
            }
        }
    }
}

private struct OverrideNumberListPage: View {
    let title: String
    @Binding var items: [Int]
    /// Draft (B-133): see OverrideStringListPage.
    @State private var draft: [Int]
    @State private var newItem = ""
    @State private var error: String?
    /// The ⊕ add dialog (number rows are not editable inline, so
    /// ⊕ asks for the number instead of appending a blank row).
    @State private var showAddDialog = false
    @State private var addDialogText = ""

    init(title: String, items: Binding<[Int]>) {
        self.title = title
        self._items = items
        _draft = State(initialValue: items.wrappedValue)
    }

    private var isDirty: Bool { draft != items }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                UpstreamCardSection(header: nil) {
                    ForEach(Array(draft.enumerated()), id: \.offset) { index, number in
                        if index > 0 { UpstreamDivider(leading: 16) }
                        HStack {
                            Text("\(number)")
                                .font(.system(.body, design: .monospaced))
                            Spacer()
                            Button {
                                draft.remove(at: index)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .foregroundStyle(.red)
                            }
                            // v0.2.216 P1-14: the delete circle swells
                            // on press.
                            .buttonStyle(UpstreamSwellButtonStyle())
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(minHeight: 56)
                    }
                    if !draft.isEmpty { UpstreamDivider(leading: 16) }
                    HStack {
                        TextField("数字", text: $newItem)
                            .keyboardType(.numberPad)
                        Button("添加") {
                            guard let number = Int(newItem.trimmingCharacters(in: .whitespaces)) else {
                                error = "请输入数字"
                                return
                            }
                            guard !draft.contains(number) else {
                                error = "这个数字已存在"
                                return
                            }
                            error = nil
                            draft.append(number)
                            newItem = ""
                        }
                        // v0.2.216 P1-14: the row-inline 添加 button
                        // swells.
                        .buttonStyle(UpstreamSwellButtonStyle())
                        .disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 56)
                    if let error {
                        UpstreamDivider(leading: 16)
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 40)
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButtonGroup(
                    firstSystemName: "checkmark",
                    firstLabel: "保存",
                    firstAction: { items = draft },
                    firstDisabled: !isDirty,
                    secondSystemName: "arrow.counterclockwise",
                    secondLabel: "重置",
                    secondAction: { draft = items },
                    secondDisabled: !isDirty
                )
            }
            ToolbarItem(placement: .topBarTrailing) {
                // v0.2.198: tonal pill via tonal: true (painted
                // inside the label by the component).
                // User request, IMG_1509.
                UpstreamBarButton(systemName: "plus", label: "新增", tonal: true) {
                    addDialogText = ""
                    showAddDialog = true
                }
            }
        }
        .alert("添加数字", isPresented: $showAddDialog) {
            TextField("数字", text: $addDialogText)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("添加") {
                guard let number = Int(addDialogText.trimmingCharacters(in: .whitespaces)) else {
                    error = "请输入数字"
                    DispatchQueue.main.async { showAddDialog = true }
                    return
                }
                guard !draft.contains(number) else {
                    error = "这个数字已存在"
                    DispatchQueue.main.async { showAddDialog = true }
                    return
                }
                error = nil
                draft.append(number)
                addDialogText = ""
            }
        } message: {
            Text("输入一个整数。")
        }
    }
}

private struct OverrideStringMapPage: View {
    let title: String
    @Binding var items: [String: String]
    /// Draft (B-133): see OverrideStringListPage.
    @State private var draft: [String: String]

    init(title: String, items: Binding<[String: String]>) {
        self.title = title
        self._items = items
        _draft = State(initialValue: items.wrappedValue)
    }

    private var isDirty: Bool { draft != items }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                UpstreamCardSection(header: nil) {
                    KeyValueListEditor(items: $draft, keyPlaceholder: "匹配", valuePlaceholder: "服务器", embeddedInCard: true)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 40)
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButtonGroup(
                    firstSystemName: "checkmark",
                    firstLabel: "保存",
                    firstAction: { items = draft },
                    firstDisabled: !isDirty,
                    secondSystemName: "arrow.counterclockwise",
                    secondLabel: "重置",
                    secondAction: { draft = items },
                    secondDisabled: !isDirty
                )
            }
            ToolbarItem(placement: .topBarTrailing) {
                // v0.2.198: tonal pill via tonal: true (painted
                // inside the label by the component).
                // User request, IMG_1509.
                UpstreamBarButton(systemName: "plus", label: "新增", tonal: true) {
                    draft[""] = ""
                }
            }
        }
    }
}

// MARK: - Plain-text editor (EditorPage, editor.dart:376-440)

/// Carries undo/redo + find-jump for OverrideYamlEditorView through
/// the text view's own undoManager (the same shape as
/// YamlEditorController in ConfigEditorView).
private final class OverrideYamlEditorController: ObservableObject {
    var undoHandler: (() -> Void)?
    var redoHandler: (() -> Void)?
    var selectHandler: ((NSRange) -> Void)?
    @Published var canUndo = false
    @Published var canRedo = false

    func undo() { undoHandler?() }
    func redo() { redoHandler?() }

    /// Select a range in the text view (find jumps) and scroll it
    /// into view.
    func select(_ range: NSRange) { selectHandler?(range) }
}

/// A monospace UITextView for plain text. YamlEditorView
/// (ConfigEditorView) is YAML-highlighted at a fixed 14pt and
/// cannot change size or wrap, so this sheet owns a plain variant
/// whose font size and auto-wrap are parameters — the ⋯ menu
/// drives them.
private struct OverrideYamlEditorView: UIViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat
    var wraps: Bool
    var controller: OverrideYamlEditorController

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.spellCheckingType = .no
        textView.backgroundColor = UIColor(ConcordTheme.pageBackground)
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        textView.delegate = context.coordinator
        textView.text = text
        context.coordinator.lastAppliedText = text
        applyWrap(textView)
        context.coordinator.lastAppliedWraps = wraps
        controller.undoHandler = { [weak textView] in
            guard let textView else { return }
            textView.undoManager?.undo()
            context.coordinator.refreshUndoState(textView)
        }
        controller.redoHandler = { [weak textView] in
            guard let textView else { return }
            textView.undoManager?.redo()
            context.coordinator.refreshUndoState(textView)
        }
        controller.selectHandler = { [weak textView] range in
            guard let textView else { return }
            textView.selectedRange = range
            textView.scrollRangeToVisible(range)
        }
        context.coordinator.refreshUndoState(textView)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        textView.backgroundColor = UIColor(ConcordTheme.pageBackground)
        if textView.font?.pointSize != fontSize {
            textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
        if context.coordinator.lastAppliedWraps != wraps {
            applyWrap(textView)
            context.coordinator.lastAppliedWraps = wraps
        }
        // External change: the binding moved without a user edit,
        // so replace the text and keep the caret.
        if context.coordinator.lastAppliedText != text {
            let caret = textView.selectedRange
            textView.text = text
            textView.selectedRange = caret
            context.coordinator.lastAppliedText = text
        }
    }

    private func applyWrap(_ textView: UITextView) {
        if wraps {
            textView.textContainer.widthTracksTextView = true
        } else {
            textView.textContainer.widthTracksTextView = false
            textView.textContainer.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: OverrideYamlEditorView
        var lastAppliedText = ""
        var lastAppliedWraps: Bool?

        init(_ parent: OverrideYamlEditorView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            let plain = textView.text ?? ""
            lastAppliedText = plain
            parent.text = plain
            refreshUndoState(textView)
        }

        func refreshUndoState(_ textView: UITextView) {
            parent.controller.canUndo = textView.undoManager?.canUndo ?? false
            parent.controller.canRedo = textView.undoManager?.canRedo ?? false
        }
    }
}
