import SwiftUI

// MARK: - Added rules (FlClash: Tools -> 进阶配置 -> 附加规则)
// Extra Clash rules prepended before the profile's own rules via
// the config.apply overlay (see AddedRulesStore). Rules are edited
// with the structured RuleForm (type picker with descriptions,
// content field with payload validation, rule-provider picker with
// validity check, target picker, no-resolve/src toggles —
// FlClash views/config/rules.dart + features/form/rule_form.dart),
// with multi-select batch delete and the RulePresetSheet quick
// actions (features/form/rule_preset.dart).

struct AddedRulesView: View {
    @EnvironmentObject private var profileStore: ProfileStore
    @EnvironmentObject private var client: ConcordClient
    @EnvironmentObject private var moduleStore: MitmModuleStore
    @StateObject private var rulesStore = AddedRulesStore()
    @StateObject private var proxyStore = CustomProxyStore()
    @State private var searchText = ""
    /// S-P6 (v0.2.249): the restart tip, shown only when a live
    /// re-apply failed while the VPN is running — the same banner
    /// the MITM module switch shows.
    @State private var showRestartTip = false
    @State private var isRestartingVpn = false
    @State private var restartError: String?
    /// Structured add/edit sheet (nil = closed).
    @State private var editingRule: RuleFormDraft?
    @State private var showPresets = false
    /// Multi-select mode (FlClash rules.dart itemsProvider): tap to
    /// select, select-all, batch delete with confirm.
    @State private var selectedRules: Set<String> = []
    @State private var showDeleteConfirm = false

    /// Search filters the shown rows (FlClash rules.dart search);
    /// drag reorder only applies to the unfiltered list.
    private var visibleRules: [String] {
        guard !searchText.isEmpty else { return rulesStore.rules }
        return rulesStore.rules.filter { $0.localizedCaseInsensitiveContains(searchText) }
    }

    private var isSelecting: Bool { !selectedRules.isEmpty }

    /// Upstream section header: 17pt semibold, onSurfaceVariant grey.
    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(ConcordTheme.onSurfaceVariant)
    }

    var body: some View {
        List {
            if !rulesStore.rules.isEmpty {
                Section {
                    if searchText.isEmpty {
                        ForEach(rulesStore.rules, id: \.self) { rule in
                            ruleRow(rule)
                        }
                        .onDelete { offsets in
                            rulesStore.rules.remove(atOffsets: offsets)
                            saveRules()
                        }
                        .onMove { from, to in
                            rulesStore.rules.move(fromOffsets: from, toOffset: to)
                            saveRules()
                        }
                    } else {
                        if visibleRules.isEmpty {
                            Text("没有匹配的规则")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(visibleRules, id: \.self) { rule in
                            ruleRow(rule)
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                let rule = visibleRules[index]
                                rulesStore.rules.removeAll { $0 == rule }
                            }
                            saveRules()
                        }
                    }
                }
                .listRowBackground((!ThemeStore.shared.isDark && ConcordTheme.usesUpstreamDefaultPalette) ? ConcordTheme.cardBackground : nil)
            }
            if !rulesStore.disabledRules.isEmpty {
                Section(header: sectionHeader("已停用（\(rulesStore.disabledRules.count) 条）")) {
                    ForEach(rulesStore.disabledRules, id: \.self) { rule in
                        HStack {
                            ruleRowContent(rule)
                            Spacer()
                            if let parsed = RuleFormDraft.parse(rule) {
                                Text(parsed.target)
                                    .font(.system(.subheadline, design: .monospaced))
                                    .foregroundStyle(targetColor(parsed.target))
                                    .lineLimit(1)
                            }
                            Button("启用") {
                                rulesStore.setRule(rule, disabled: false)
                                // setRule saves internally — the
                                // live re-apply still goes here.
                                Task { await liveApplyAfterSave() }
                            }
                                // v0.2.219 (P4 F): in-row text button — Tint.
                                .buttonStyle(UpstreamTintButtonStyle())
                                .font(.footnote.weight(.semibold))
                        }
                    }
                    Text("已停用的规则不在生效列表里，可在「扩展配置 → 编辑全局规则」里管理。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .listRowBackground((!ThemeStore.shared.isDark && ConcordTheme.usesUpstreamDefaultPalette) ? ConcordTheme.cardBackground : nil)
            }
            // S-N8 (upstream added_rules.dart:194): the Exits
            // section — per-exit target picker over the exits
            // above. Hidden when there are no exits.
            ExitTargetsSection(
                exits: exitList,
                targets: exitTargets,
                outboundNames: exitOutbounds,
                fallback: exitFallback,
                modulesByExit: moduleExitsByName,
                groups: exitGroups,
                proxies: exitProxies,
                canEdit: profileStore.activeProfile != nil,
                footnote: exitFootnote,
                onSelect: selectExitTarget)
                .listRowBackground((!ThemeStore.shared.isDark && ConcordTheme.usesUpstreamDefaultPalette) ? ConcordTheme.cardBackground : nil)
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        // v0.2.165 (D): no EditButton (upstream rules.dart has no
        // bar button besides + / quick actions). Reorder / delete
        // do not depend on it any more: editMode is always on, so
        // the drag handles + delete affordance stay; tapping a row
        // still opens the edit form.
        .environment(\.editMode, .constant(.active))
        .contentMargins(.bottom, 16)
        .contentMargins(.top, 16)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground.ignoresSafeArea())
        .overlay {
            if rulesStore.rules.isEmpty && rulesStore.disabledRules.isEmpty && exitList.isEmpty {
                GeometryReader { geometry in
                    VStack(spacing: 28) {
                        AddedRulesEmptyIllustration()
                            .frame(width: 160, height: 150)
                        Text("暂无规则")
                            .font(.headline)
                            .foregroundStyle(Color(.label))
                    }
                    .position(x: geometry.size.width / 2, y: geometry.size.height * 0.40)
                }
                .allowsHitTesting(false)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            DockedSearchBar(text: $searchText)
                .padding(.horizontal, 16)
                .padding(.bottom, ConcordTheme.dockedSearchBottomMargin)
                .padding(.top, 8)
        }
        .overlay(alignment: .top) {
            if showRestartTip {
                LiveApplyRestartBanner(isBusy: isRestartingVpn) {
                    Task { await restartVpn() }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
        }
        .upstreamNavBar(title: "附加规则")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { rulesToolbarActions }
        }
        .onDisappear { selectedRules.removeAll() }
        .sheet(item: $editingRule) { draft in
            AddedRuleVideoFormSheet(draft: draft, ruleProviderNames: ruleProviderNames) { saved in
                saveFormRule(saved, replacing: draft.originalText)
            }
            .addedRulesSheetChrome()
        }
        .sheet(isPresented: $showPresets) {
            AddedRuleVideoPresetSheet { preset in
                for rule in preset.rawRules where !rulesStore.rules.contains(rule) {
                    rulesStore.rules.append(rule)
                }
                saveRules()
            }
            .addedRulesSheetChrome()
        }
        .alert("删除所选的 \(selectedRules.count) 条规则？", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) {
                rulesStore.rules.removeAll { selectedRules.contains($0) }
                saveRules()
                selectedRules.removeAll()
            }
            Button("取消", role: .cancel) {}
        }
        .alert("重启失败", isPresented: Binding(
            get: { restartError != nil },
            set: { if !$0 { restartError = nil } }
        )) {
            Button("好", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text(restartError ?? "")
        }
    }

    /// Video: actions belong to the navigation bar, not a counted section.
    private var rulesToolbarActions: some View {
        HStack(spacing: 8) {
            if isSelecting {
                AddedRulesCircleButton(symbol: "trash", label: "删除所选") { showDeleteConfirm = true }
                AddedRulesCircleButton(symbol: "checkmark.square", label: "全选") { selectAllVisible() }
            } else {
                AddedRulesCircleButton(symbol: "archivebox.fill", label: "快捷操作") { showPresets = true }
                AddedRulesCircleButton(symbol: "plus.circle", label: "添加规则") {
                    var draft = RuleFormDraft()
                    draft.type = "DOMAIN"
                    editingRule = draft
                }
            }
        }
    }

    /// Rule-provider names from the active profile's YAML, for the
    /// RULE-SET provider picker + validity check in the form (same
    /// top-level `rule-providers:` scan as the custom editor).
    private var ruleProviderNames: [String] {
        guard let yaml = profileStore.activeProfileYAML() else { return [] }
        let lines = yaml.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0 == "rule-providers:" || $0.hasPrefix("rule-providers: ") }) else { return [] }
        var out: [String] = []
        for line in lines[(start + 1)...] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            if !line.hasPrefix(" ") && !line.hasPrefix("\t") { break }
            if line.hasPrefix("  "), !line.hasPrefix("   "), trimmed.hasSuffix(":") {
                out.append(String(trimmed.dropLast()))
            }
        }
        return out
    }

    /// S-N8 Exits (upstream added_rules.dart:194,258): the
    /// exits the enabled global added rules + enabled MITM
    /// modules name, resolved against the ACTIVE profile's map.
    /// Raw added-rule strings carry no customExit flag, so an
    /// exit here is a rule target that is neither a built-in
    /// nor an outbound of the active config (a typo'd group
    /// name surfaces the same way — upstream shows it red —
    /// and the picker maps it to a real target). The active
    /// custom profile's map lives on CustomProfile; a url/file
    /// profile's on Profile (activeExitTargets). Module exits
    /// come from the enabled modules' parses, like the More
    /// page. The picker writes the map, refreshes
    /// exit-targets.json, and re-applies: a custom profile
    /// rebuilds (its rules resolve in buildConfigYAML); a
    /// url/file profile live-applies (its added rules resolve
    /// in the extension's overlay build — see the section
    /// footnote while that step is pending).
    private var activeCustom: CustomProfile? { profileStore.activeCustomProfile }

    private var exitTargets: [String: String] { profileStore.activeExitTargets }

    private var exitYamlContext: (groups: [(name: String, type: String)], proxies: [(name: String, type: String)], fallback: String?) {
        guard let yaml = profileStore.activeProfileYAML() else { return ([], [], nil) }
        let parsed = ProfileStore.exitContext(ofYAML: yaml)
        return (parsed.groups, parsed.proxies, parsed.fallback)
    }

    private var exitOutbounds: Set<String> {
        if let custom = activeCustom {
            return ExitTargetResolver.outboundNames(
                of: custom, localProxyNames: Set(proxyStore.proxies.map(\.name)))
        }
        return Set(exitYamlContext.groups.map(\.name))
            .union(exitYamlContext.proxies.map(\.name))
    }

    private var exitFallback: String? {
        if let custom = activeCustom {
            return ExitTargetResolver.matchTarget(of: custom.rules)
        }
        return exitYamlContext.fallback
    }

    private var exitGroups: [(name: String, type: String)] {
        if let custom = activeCustom {
            return custom.groups.map { ($0.name, $0.type.rawValue) }.sorted { $0.name < $1.name }
        }
        return exitYamlContext.groups.sorted { $0.name < $1.name }
    }

    private var exitProxies: [(name: String, type: String)] {
        if activeCustom != nil {
            return proxyStore.proxies.map { ($0.name, $0.type) }.sorted { $0.name < $1.name }
        }
        return exitYamlContext.proxies.sorted { $0.name < $1.name }
    }

    private var moduleExitsByName: [String: [String]] {
        var out: [String: [String]] = [:]
        for module in moduleStore.modules where module.enabled {
            guard let content = moduleStore.parsedContent(for: module) else { continue }
            for exit in content.exits {
                out[exit, default: []].append(module.name)
            }
        }
        return out
    }

    private var exitList: [String] {
        var exits = ExitTargetResolver.customExitsOfAddedRules(
            rulesStore.rules, outboundNames: exitOutbounds)
        for exit in moduleExitsByName.keys.sorted() where !exits.contains(exit) {
            exits.append(exit)
        }
        return exits
    }

    private var exitFootnote: String? {
        if activeCustom != nil { return nil }
        if profileStore.activeProfile == nil {
            return "没有生效中的配置：先切换到一个配置，出口目标才能保存。"
        }
        return "出口目标已保存到当前配置；附加规则的出口分流在扩展接入后生效。"
    }

    private func selectExitTarget(exit: String, target: String) {
        let value = target.isEmpty ? nil : target
        if let custom = activeCustom {
            CustomProfileStore.shared.setExitTarget(exit: exit, target: value, in: custom)
            if let fresh = CustomProfileStore.shared.profile(id: custom.id) {
                Task { await profileStore.activateCustomProfile(fresh) }
            }
            return
        }
        guard let profile = profileStore.activeProfile else { return }
        profileStore.setExitTarget(exit: exit, target: value, for: profile)
        profileStore.refreshExitTargetsFileForActive()
        Task { await liveApplyAfterSave() }
    }

    private func selectAllVisible() {
        let visible = Set(visibleRules)
        selectedRules = selectedRules.isSuperset(of: visible) ? selectedRules.subtracting(visible) : selectedRules.union(visible)
    }

    /// Structured row (FlClash RuleItem, features/form/rule.dart):
    /// two-line mono label — type in body 17, content in
    /// subheadline 15 at 60% — with the target as a subheadline-15
    /// mono trailing, coloured by target (DIRECT green, REJECT
    /// orange, PASS-family accent, else default). The old type chip
    /// + second-line target are gone: upstream has no chip and the
    /// target is the trailing, not a second line.
    private func ruleRow(_ rule: String) -> some View {
        Button {
            if isSelecting {
                if selectedRules.contains(rule) { selectedRules.remove(rule) } else { selectedRules.insert(rule) }
            } else {
                editingRule = RuleFormDraft(from: rule)
            }
        } label: {
            HStack(spacing: 8) {
                if isSelecting {
                    Image(systemName: selectedRules.contains(rule) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selectedRules.contains(rule) ? ConcordTheme.accent : .secondary)
                }
                ruleRowContent(rule)
                Spacer()
                if let parsed = RuleFormDraft.parse(rule) {
                    Text(parsed.target)
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(targetColor(parsed.target))
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(UpstreamInkButtonStyle())
        .contextMenu {
            Button("编辑", systemImage: "pencil") { editingRule = RuleFormDraft(from: rule) }
            Button("多选", systemImage: "checkmark.circle") { selectedRules.insert(rule) }
            Button("停用", systemImage: "pause.circle") {
                rulesStore.setRule(rule, disabled: true)
                selectedRules.remove(rule)
                Task { await liveApplyAfterSave() }
            }
            Button("删除", systemImage: "trash", role: .destructive) {
                rulesStore.rules.removeAll { $0 == rule }
                selectedRules.remove(rule)
                saveRules()
            }
        }
    }

    /// Upstream RuleItem._checkInvalid target colours.
    private func targetColor(_ target: String) -> Color {
        switch target.uppercased() {
        case "DIRECT", "COMPATIBLE": return .green
        case "REJECT", "REJECT-DROP": return .orange
        case "PASS", "PASS-RULE", "GLOBAL": return ConcordTheme.accent
        default: return Color(.label)
        }
    }

    @ViewBuilder
    private func ruleRowContent(_ rule: String) -> some View {
        if let parsed = RuleFormDraft.parse(rule) {
            VStack(alignment: .leading, spacing: 2) {
                Text(parsed.type)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(Color(.label))
                    .lineLimit(1)
                if parsed.type != "MATCH" && parsed.type != "FINAL" {
                    Text(parsed.content + (parsed.noResolve ? " · no-resolve" : "") + (parsed.src ? " · src" : ""))
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(Color(.label).opacity(0.6))
                        .lineLimit(1)
                }
            }
        } else {
            Text(rule)
                .font(.system(.body, design: .monospaced))
        }
    }

    private func saveFormRule(_ draft: RuleFormDraft, replacing original: String?) {
        let text = draft.text
        guard AddedRulesStore.validationError(for: text) == nil else { return }
        if let original, let index = rulesStore.rules.firstIndex(of: original) {
            rulesStore.rules[index] = text
        } else if !rulesStore.rules.contains(text) {
            rulesStore.rules.append(text)
        }
        saveRules()
    }

    /// Saves the rules file, then re-applies live when the tunnel
    /// is running (S-P6): the extension merges the fresh
    /// added-rules.json into config.apply's overlay. Success and
    /// the VPN-off case stay silent (the save just works / applies
    /// at the next start, like the DNS pages); a failed live
    /// apply shows the restart tip instead of silently doing
    /// nothing. All save sites in this view go through here.
    private func saveRules() {
        selectedRules.formIntersection(Set(rulesStore.rules))
        rulesStore.save()
        Task { await liveApplyAfterSave() }
    }

    /// Re-applies after a save; shows the restart tip only when
    /// the tunnel is running and the live apply did not take.
    private func liveApplyAfterSave() async {
        if await LiveApplyAfterSave.apply(client: client) == .needsRestart {
            showRestartTip = true
        }
    }

    /// Restarts the tunnel from the tip; a failure surfaces as an alert.
    private func restartVpn() async {
        isRestartingVpn = true
        defer { isRestartingVpn = false }
        if let error = await LiveApplyAfterSave.restartTunnel() {
            restartError = error
        } else {
            showRestartTip = false
        }
    }
}

// MARK: - Added-rules-only video presentation (shared editors below are unchanged)

/// Display order only: storage, grammar, presets and RuleFormDraft defaults stay intact.
enum AddedRulesVideoPresentation {
    static let videoTypeOrder = [
        "DOMAIN", "DOMAIN-SUFFIX", "DOMAIN-KEYWORD", "DOMAIN-REGEX", "DOMAIN-WILDCARD",
        "GEOSITE", "IP-CIDR", "IP-CIDR6", "IP-SUFFIX", "IP-ASN", "GEOIP", "SRC-GEOIP",
        "SRC-IP-ASN", "SRC-IP-CIDR", "SRC-IP-SUFFIX", "DST-PORT", "SRC-PORT", "IN-PORT",
        "IN-TYPE", "IN-USER", "IN-NAME", "REMATCH-NAME", "PROCESS-PATH", "PROCESS-PATH-REGEX",
        "PROCESS-PATH-WILDCARD", "PROCESS-NAME", "PROCESS-NAME-REGEX", "PROCESS-NAME-WILDCARD",
        "UID", "NETWORK", "DSCP", "AND", "OR", "NOT",
    ]
    static var ruleTypes: [String] {
        videoTypeOrder + AddedRulesStore.ruleTypes.filter { !videoTypeOrder.contains($0) }
    }
    static let targets = ["DIRECT", "REJECT", "REJECT-DROP", "PASS", "PASS-RULE", "COMPATIBLE", "GLOBAL"]

    static func title(for preset: RulePreset) -> String {
        switch preset {
        case .blockQuic: return "屏蔽 QUIC"
        case .blockStun: return "屏蔽 STUN"
        case .blockDot: return "屏蔽 DNS over TLS"
        case .blockLoopback: return "防止代理回环"
        case .lanDirect: return "局域网直连"
        case .systemServicesDirect: return "Apple 与 Microsoft 直连"
        case .bittorrentDirect: return "BT 下载直连"
        }
    }

    static func symbol(for preset: RulePreset) -> String {
        switch preset {
        case .blockQuic: return "nosign"
        case .blockStun: return "eye.slash"
        case .blockDot: return "server.rack"
        case .blockLoopback: return "arrow.triangle.2.circlepath"
        case .lanDirect: return "wifi"
        case .systemServicesDirect: return "desktopcomputer"
        case .bittorrentDirect: return "icloud.and.arrow.down"
        }
    }

    static func submissionError(for draft: RuleFormDraft, providers: [String]) -> String? {
        if draft.type != "MATCH" && draft.type != "FINAL" && draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "内容不能为空"
        }
        if draft.type == "RULE-SET" && !providers.isEmpty && !providers.contains(draft.content) {
            return "规则集「\(draft.content)」不存在于当前配置的规则提供方里。"
        }
        return AddedRulesStore.validationError(for: draft.text)
    }
}

private extension View {
    func addedRulesSheetChrome() -> some View {
        presentationDetents([.fraction(0.5625), .fraction(0.9)])
            .presentationBackground(ConcordTheme.pageBackground)
            .presentationCornerRadius(38)
            .presentationDragIndicator(.visible)
    }
}

private struct AddedRulesCircleButton: View {
    let symbol: String
    let label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color(.label))
                .frame(width: 44, height: 44)
                .background(ConcordTheme.cardBackground, in: Circle())
        }
        .buttonStyle(UpstreamSwellButtonStyle())
        .accessibilityLabel(label)
    }
}

private struct AddedRulesSheetHeader: View {
    let title: String
    var close: () -> Void
    var save: (() -> Void)? = nil
    var body: some View {
        ZStack {
            Text(title).font(.headline).foregroundStyle(Color(.label))
            HStack {
                AddedRulesCircleButton(symbol: "xmark", label: "关闭", action: close)
                Spacer()
                if let save {
                    AddedRulesCircleButton(symbol: "checkmark", label: "保存", action: save)
                }
            }
        }
        .frame(height: 48)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }
}

/// Vector artwork local to this page; no white card and no explanatory subtitle.
private struct AddedRulesEmptyIllustration: View {
    var body: some View {
        GeometryReader { geo in
            let scale = geo.size.width / 160
            ZStack {
                AddedRulesScallop().fill(ConcordTheme.accent.opacity(0.16))
                    .frame(width: 116 * scale, height: 116 * scale)
                RoundedRectangle(cornerRadius: 12 * scale)
                    .fill(ConcordTheme.accent)
                    .frame(width: 54 * scale, height: 48 * scale)
                    .overlay {
                        VStack(spacing: 5 * scale) {
                            ForEach(0..<3) { _ in
                                HStack(spacing: 5 * scale) {
                                    Circle().frame(width: 6 * scale, height: 6 * scale)
                                    Capsule().frame(width: 22 * scale, height: 5 * scale)
                                }
                            }
                        }
                        .foregroundStyle(.white.opacity(0.7))
                    }
                Image(systemName: "plus").font(.system(size: 18 * scale, weight: .heavy))
                    .offset(x: -66 * scale, y: -54 * scale)
                Circle().frame(width: 6 * scale, height: 6 * scale)
                    .offset(x: -72 * scale, y: 43 * scale)
                Circle().stroke(lineWidth: 4 * scale).frame(width: 10 * scale, height: 10 * scale)
                    .offset(x: 69 * scale, y: 54 * scale)
                Path { path in
                    path.move(to: CGPoint(x: 128 * scale, y: 8 * scale))
                    path.addCurve(to: CGPoint(x: 151 * scale, y: 13 * scale),
                                  control1: CGPoint(x: 141 * scale, y: -8 * scale),
                                  control2: CGPoint(x: 137 * scale, y: 32 * scale))
                }
                .stroke(ConcordTheme.accent.opacity(0.4), style: StrokeStyle(lineWidth: 4 * scale, lineCap: .round))
            }
            .foregroundStyle(ConcordTheme.accent)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
    }
}

private struct AddedRulesScallop: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            let count = 240
            for step in 0...count {
                let angle = CGFloat(step) / CGFloat(count) * .pi * 2
                let radius: CGFloat = 0.47 + 0.025 * cos(angle * 12)
                let point = CGPoint(x: rect.midX + cos(angle) * rect.width * radius,
                                    y: rect.midY + sin(angle) * rect.height * radius)
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        }
    }
}

/// Dedicated form: do not change RuleFormSheet used by ExtendConfigView.
private struct AddedRuleVideoFormSheet: View {
    @State private var draft: RuleFormDraft
    @State private var submitted = false
    @State private var showDiscardConfirm = false
    @State private var showAdvanced: Bool
    @State private var customTarget: Bool
    private let originalText: String
    let ruleProviderNames: [String]
    var onSave: (RuleFormDraft) -> Void
    @Environment(\.dismiss) private var dismiss

    init(draft: RuleFormDraft, ruleProviderNames: [String], onSave: @escaping (RuleFormDraft) -> Void) {
        _draft = State(initialValue: draft)
        _showAdvanced = State(initialValue: draft.noResolve || draft.src || draft.extendedMatching || draft.requiresResolve)
        _customTarget = State(initialValue: !AddedRulesVideoPresentation.targets.contains(draft.target))
        originalText = draft.text
        self.ruleProviderNames = ruleProviderNames
        self.onSave = onSave
    }

    private var isDirty: Bool { draft.text != originalText }
    private var error: String? {
        submitted ? AddedRulesVideoPresentation.submissionError(for: draft, providers: ruleProviderNames) : nil
    }
    private var contentIsInvalid: Bool {
        error != nil && draft.type != "MATCH" && draft.type != "FINAL" &&
        (draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
         (draft.type == "RULE-SET" && !ruleProviderNames.isEmpty && !ruleProviderNames.contains(draft.content)))
    }

    var body: some View {
        VStack(spacing: 0) {
            AddedRulesSheetHeader(title: draft.originalText == nil ? "添加规则" : "编辑规则", close: {
                if isDirty { showDiscardConfirm = true } else { dismiss() }
            }, save: submit)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let error {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.circle")
                            Text(error).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.footnote)
                        .foregroundStyle(Color(red: 0.6, green: 0.02, blue: 0.08))
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(errorFill, in: RoundedRectangle(cornerRadius: 24))
                        .accessibilityIdentifier("added-rule-error")
                        .padding(.bottom, 24)
                    }
                    Text("基础信息")
                        .font(.headline)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.leading, 16)
                        .accessibilityHint("长按显示高级选项")
                        .contextMenu {
                            Button(showAdvanced ? "隐藏高级选项" : "高级选项", systemImage: "slider.horizontal.3") {
                                showAdvanced.toggle()
                            }
                        }
                    basicFields
                    if showAdvanced && draft.type != "MATCH" && draft.type != "FINAL" {
                        advancedFields.padding(.top, 16)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(ConcordTheme.pageBackground.ignoresSafeArea())
        .discardChangesGuard(isDirty: isDirty, showConfirm: $showDiscardConfirm) { dismiss() }
    }

    private var errorFill: Color {
        ThemeStore.shared.isDark ? Color.red.opacity(0.25) : Color(red: 1, green: 0.84, blue: 0.83)
    }

    private var basicFields: some View {
        VStack(spacing: 0) {
            Menu {
                Picker("代理类型", selection: $draft.type) {
                    ForEach(AddedRulesVideoPresentation.ruleTypes, id: \.self) { type in
                        Text(type).tag(type)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                fieldLabel("代理类型", value: draft.type)
            }
            .menuOrder(.fixed)
            .accessibilityIdentifier("added-rule-type")
            if draft.type != "MATCH" && draft.type != "FINAL" {
                UpstreamDivider(leading: 16)
                contentField.background(contentIsInvalid ? errorFill : Color.clear)
                UpstreamDivider(leading: 16)
            } else {
                UpstreamDivider(leading: 16)
            }
            Menu {
                Picker("分流策略", selection: $draft.target) {
                    ForEach(AddedRulesVideoPresentation.targets, id: \.self) { target in
                        Text(target).tag(target)
                    }
                }
                .pickerStyle(.inline)
                Divider()
                Button("自定义出口") {
                    if !customTarget { draft.target = "" }
                    customTarget = true
                }
            } label: {
                fieldLabel("分流策略", value: customTarget && !AddedRulesVideoPresentation.targets.contains(draft.target) ? "自定义出口" : draft.target)
            }
            .menuOrder(.fixed)
            .accessibilityIdentifier("added-rule-target")
            if customTarget && !AddedRulesVideoPresentation.targets.contains(draft.target) {
                UpstreamDivider(leading: 16)
                HStack(spacing: 12) {
                    Text("自定义出口")
                    TextField("分组、节点或出口名", text: $draft.target)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
            }
        }
        .font(.body)
        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .buttonStyle(UpstreamTintButtonStyle())
    }

    private var contentField: some View {
        HStack(spacing: 12) {
            Text("内容").foregroundStyle(Color(.label))
            Spacer(minLength: 8)
            if draft.type == "RULE-SET" && !ruleProviderNames.isEmpty {
                Menu {
                    Picker("内容", selection: $draft.content) {
                        Text("选择规则集").tag("")
                        ForEach(ruleProviderNames, id: \.self) { name in Text(name).tag(name) }
                    }
                } label: {
                    Text(draft.content.isEmpty ? "选择规则集" : draft.content)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                }
            } else {
                TextField("输入规则内容", text: $draft.content)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    .accessibilityIdentifier("added-rule-content")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
    }

    private func fieldLabel(_ title: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(Color(.label))
            Spacer(minLength: 8)
            Text(value).lineLimit(1).foregroundStyle(ConcordTheme.onSurfaceVariant)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private var advancedFields: some View {
        VStack(spacing: 12) {
            Toggle("不解析域名（no-resolve）", isOn: $draft.noResolve)
            Toggle("匹配源 IP（src）", isOn: $draft.src)
            if ["DOMAIN", "DOMAIN-SUFFIX", "DOMAIN-KEYWORD", "DOMAIN-WILDCARD"].contains(draft.type) {
                Toggle("扩展匹配（extended-matching）", isOn: $draft.extendedMatching)
            }
            if draft.type == "SCRIPT" {
                Toggle("先解析域名（requires-resolve）", isOn: $draft.requiresResolve)
            }
            Text(draft.text).font(.system(.footnote, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(UpstreamToggleStyle())
        .padding(16)
        .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24))
    }

    private func submit() {
        submitted = true
        guard AddedRulesVideoPresentation.submissionError(for: draft, providers: ruleProviderNames) == nil else { return }
        onSave(draft)
        dismiss()
    }
}

/// Video quick actions add immediately; the context action can add several without closing.
private struct AddedRuleVideoPresetSheet: View {
    var onAdd: (RulePreset) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            AddedRulesSheetHeader(title: "快捷操作", close: { dismiss() })
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(RulePreset.allCases, id: \.self) { preset in
                        Button {
                            onAdd(preset)
                            dismiss()
                        } label: {
                            HStack(spacing: 16) {
                                Image(systemName: AddedRulesVideoPresentation.symbol(for: preset))
                                    .font(.system(size: 20))
                                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(AddedRulesVideoPresentation.title(for: preset))
                                        .font(.body)
                                        .foregroundStyle(Color(.label))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    ForEach(preset.rawRules, id: \.self) { rule in
                                        Text(rule)
                                            .font(.system(.footnote, design: .monospaced))
                                            .foregroundStyle(ThemeStore.shared.isDark ? Color(red: 0.8, green: 0.58, blue: 0.94) : Color(red: 0.52, green: 0.17, blue: 0.64))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(UpstreamInkButtonStyle())
                        .contextMenu {
                            Button("添加并继续", systemImage: "plus") { onAdd(preset) }
                        }
                        if preset != RulePreset.allCases.last {
                            UpstreamDivider(leading: 56)
                        }
                    }
                }
                .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24))
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
        }
        .background(ConcordTheme.pageBackground.ignoresSafeArea())
    }
}

// MARK: - Structured rule form (FlClash RuleForm)

/// A rule being added/edited in the structured form. `originalText`
/// is the raw string being edited (nil for a new rule).
struct RuleFormDraft: Identifiable {
    var id = UUID()
    var type: String = "DOMAIN-SUFFIX"
    var content: String = ""
    var target: String = "DIRECT"
    var noResolve = false
    var src = false
    /// Core-only flags (v0.2.188, G6/G21): `extended-matching`
    /// (domain types) and `requires-resolve` (SCRIPT). Parsed
    /// and re-baked like no-resolve / src — without them the
    /// form would accept a rule carrying these flags (the
    /// validator allows them) and then silently drop them on
    /// save.
    var extendedMatching = false
    var requiresResolve = false
    var originalText: String?

    init() {}

    init(from raw: String) {
        originalText = raw
        if let parsed = Self.parse(raw) {
            type = parsed.type
            content = parsed.content
            target = parsed.target
            noResolve = parsed.noResolve
            src = parsed.src
            extendedMatching = parsed.extendedMatching
            requiresResolve = parsed.requiresResolve
        } else {
            content = raw
        }
    }

    var text: String {
        if type == "MATCH" || type == "FINAL" { return "\(type),\(target)" }
        var line = "\(type),\(content),\(target)"
        if noResolve { line += ",no-resolve" }
        if src { line += ",src" }
        if extendedMatching { line += ",extended-matching" }
        if requiresResolve { line += ",requires-resolve" }
        return line
    }

    /// Quote-aware parse of "TYPE,CONTENT,TARGET[,no-resolve][,src]".
    static func parse(_ raw: String) -> RuleFormDraft? {
        var parts: [String] = []
        var quoted = false
        var start = raw.startIndex
        var i = raw.startIndex
        while i < raw.endIndex {
            let c = raw[i]
            if c == "\"" { quoted.toggle() }
            else if c == "," && !quoted {
                parts.append(String(raw[start..<i]).trimmingCharacters(in: .whitespaces))
                start = raw.index(after: i)
            }
            i = raw.index(after: i)
        }
        parts.append(String(raw[start...]).trimmingCharacters(in: .whitespaces))
        guard parts.count >= 2, AddedRulesStore.knownTypes.contains(parts[0].uppercased()) else { return nil }
        var draft = RuleFormDraft()
        draft.type = parts[0].uppercased()
        if draft.type == "MATCH" || draft.type == "FINAL" {
            // The core takes items[1] as the target and ignores
            // the rest — so does this parse (extras drop on save,
            // exactly as the core drops them at apply time).
            draft.target = parts[1]
            return draft
        }
        // AND / OR / NOT / SUB-RULE / DOMAIN-REGEX /
        // PROCESS-NAME-REGEX / PROCESS-PATH-REGEX payloads
        // contain commas of their own
        // ("AND,((NETWORK,UDP),(DST-PORT,443)),REJECT-DROP"), so
        // the content is everything between the type and the final
        // target, not just parts[1] (core split_rule).
        if AddedRulesStore.commaPayloadTypes.contains(draft.type) {
            var tail = parts
            // A trailing flag on a logic/regex rule is not valid
            // in the core (the last item is the target) — strip
            // it for display only; saving re-bakes without it.
            while let last = tail.last, AddedRulesStore.knownFlags.contains(last) { tail.removeLast() }
            guard tail.count >= 3 else { return nil }
            draft.content = tail[1..<(tail.count - 1)].joined(separator: ",")
            draft.target = tail[tail.count - 1]
            return draft
        }
        guard parts.count >= 3 else { return nil }
        draft.content = parts[1]
        draft.target = parts[2]
        draft.noResolve = parts.contains("no-resolve")
        draft.src = parts.contains("src")
        draft.extendedMatching = parts.contains("extended-matching")
        draft.requiresResolve = parts.contains("requires-resolve")
        return draft
    }
}

/// Shared with ExtendConfigView's per-profile rules and the custom
/// editor's rules (same module, internal on purpose).
struct RuleFormSheet: View {
    @State private var draft: RuleFormDraft
    /// The rule text as opened (dirty = serialised text changed).
    private let originalText: String
    @State private var showDiscardConfirm = false
    let ruleProviderNames: [String]
    var onSave: (RuleFormDraft) -> Void
    @Environment(\.dismiss) private var dismiss

    init(draft: RuleFormDraft, ruleProviderNames: [String], onSave: @escaping (RuleFormDraft) -> Void) {
        _draft = State(initialValue: draft)
        self.originalText = draft.text
        self.ruleProviderNames = ruleProviderNames
        self.onSave = onSave
    }

    private var isDirty: Bool { draft.text != originalText }

    private var validationError: String? {
        AddedRulesStore.validationError(for: draft.text)
    }

    /// RULE-SET provider validity (FlClash rules.dart
    /// customProfileRuleProviderIsValidProvider): the named provider
    /// must exist.
    private var isRuleSetProviderInvalid: Bool {
        draft.type == "RULE-SET" && !ruleProviderNames.isEmpty && !ruleProviderNames.contains(draft.content)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("规则").font(.headline).foregroundStyle(ConcordTheme.onSurfaceVariant)) {
                    Picker("类型", selection: $draft.type) {
                        ForEach(AddedRulesStore.ruleTypes, id: \.self) { type in
                            Text(type).tag(type)
                        }
                    }
                    if draft.type != "MATCH" && draft.type != "FINAL" {
                        if draft.type == "RULE-SET" && !ruleProviderNames.isEmpty {
                            Picker("规则集", selection: $draft.content) {
                                Text("选择规则集").tag("")
                                ForEach(ruleProviderNames, id: \.self) { name in
                                    Text(name).tag(name)
                                }
                            }
                        } else {
                            TextField(draft.type == "RULE-SET" ? "规则集名称" : "规则内容", text: $draft.content)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        if isRuleSetProviderInvalid {
                            Text("规则集「\(draft.content)」不存在于当前配置的规则提供方里。")
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                    TextField("策略（分组或节点名）", text: $draft.target)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if draft.type != "MATCH" && draft.type != "FINAL" {
                        Toggle("不解析域名（no-resolve）", isOn: $draft.noResolve)
                        .toggleStyle(UpstreamToggleStyle())
                        Toggle("匹配源 IP（src）", isOn: $draft.src)
                        .toggleStyle(UpstreamToggleStyle())
                        // Core-only flags (v0.2.188, G6/G21):
                        // extended-matching only has an effect on
                        // the four domain types, requires-resolve
                        // only on SCRIPT — shown only there, so a
                        // toggle never promises an effect the core
                        // would ignore.
                        if ["DOMAIN", "DOMAIN-SUFFIX", "DOMAIN-KEYWORD", "DOMAIN-WILDCARD"].contains(draft.type) {
                            Toggle("扩展匹配（extended-matching）", isOn: $draft.extendedMatching)
                            .toggleStyle(UpstreamToggleStyle())
                        }
                        if draft.type == "SCRIPT" {
                            Toggle("先解析域名（requires-resolve）", isOn: $draft.requiresResolve)
                            .toggleStyle(UpstreamToggleStyle())
                        }
                    }
                }
                Section {
                    Text("预览：\(draft.text)")
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if let error = validationError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(draft.originalText == nil ? "添加规则" : "编辑规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        if isDirty { showDiscardConfirm = true } else { dismiss() }
                    }
                    // v0.2.219 (P4 F): toolbar text button — Tint.
                    .buttonStyle(UpstreamTintButtonStyle())
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        onSave(draft)
                        dismiss()
                    }
                    // v0.2.219 (P4 F): toolbar text button — Tint.
                    .buttonStyle(UpstreamTintButtonStyle())
                    .disabled(validationError != nil || isRuleSetProviderInvalid)
                }
            }
        }
        .discardChangesGuard(isDirty: isDirty, showConfirm: $showDiscardConfirm) { dismiss() }
    }
}

// MARK: - Rule presets (FlClash features/form/rule_preset.dart)

/// Quick-action preset sheet: pick one or more presets, confirm to
/// add their rules (skipping duplicates). Shared by AddedRulesView,
/// the custom editor's rules section and Extend's per-profile rules.
struct RulePresetSheetView: View {
    var onAdd: (RulePreset) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<RulePreset> = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(RulePreset.allCases, id: \.self) { preset in
                    Button {
                        if selected.contains(preset) { selected.remove(preset) } else { selected.insert(preset) }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.rawValue)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                ForEach(preset.rawRules, id: \.self) { rule in
                                    Text(rule)
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            if selected.contains(preset) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(ConcordTheme.accent)
                            }
                        }
                    }
                    .buttonStyle(UpstreamInkButtonStyle())
                }
            }
            .navigationTitle("快捷操作")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        // v0.2.219 (P4 F): toolbar text button — Tint.
                        .buttonStyle(UpstreamTintButtonStyle())
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("添加") {
                        for preset in selected { onAdd(preset) }
                        dismiss()
                    }
                    // v0.2.219 (P4 F): toolbar text button — Tint.
                    .buttonStyle(UpstreamTintButtonStyle())
                    .disabled(selected.isEmpty)
                }
            }
        }
    }
}
