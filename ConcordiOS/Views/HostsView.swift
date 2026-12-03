import SwiftUI

// MARK: - Hosts editor (FlClash: Tools -> 常规 -> Hosts)
// A hostname -> IP map merged into config.apply's overlay as
// "hosts" by the PacketTunnel extension (see its header comment).
// The core resolves these names to the given IPs before any DNS
// lookup. Stored in the App Group as hosts.json.
//
// B16: the overlay `hosts` REPLACES the active subscription's
// whole hosts section, so saving only this page's list used to
// silently drop the subscription's own hosts. This page now also
// loads the subscription's hosts (read-only, marked as such) and
// saves the MERGED set (user entries win on a conflict), so a
// save can never drop subscription hosts.
//
// v0.2.234 (1:1, upstream list_edit_view.dart / map_edit_view.dart):
// insertion order + long-press drag (no alphabetical sort), rows
// stacked (domain title + IP subtitle), add/edit is a bottom form
// sheet (×/✓ white circles, 键/值 rows, 必填 hints, top error
// banner + pink row, ✓ always tappable), empty state (blue server
// illustration + 暂无数据）, multi-select delete (checkboxes +
// confirm), ✓/↺ only when dirty, return-with-unsaved-changes
// guard via the back button (EditProfileView pattern). The top
// description text and the page-bottom message line are deleted
// (upstream shows nothing on save). KEPT: the 订阅自带 read-only
// group + the IP-format validation (flagged keeps).
//
// Not added: the per-key MITM-takeover note (general.dart:104-110)
// — no such data is plumbed to this page; the subtitle slot is
// ready (mitmTakeover, always empty for now) and renders only
// when the map has an entry.

struct HostsView: View {
    @EnvironmentObject private var profileStore: ProfileStore
    @EnvironmentObject private var client: ConcordClient
    @Environment(\.dismiss) private var dismiss
    @State private var hosts: [(host: String, ip: String)] = []
    /// S-P6 (v0.2.249): the restart tip, shown only when a live
    /// re-apply failed while the VPN is running — the same banner
    /// the MITM module switch shows.
    @State private var showRestartTip = false
    @State private var isRestartingVpn = false
    @State private var restartError: String?
    /// The active subscription's own hosts (read-only here).
    @State private var subscriptionHosts: [(host: String, ip: String)] = []
    /// The last saved user entries (B-123): the ↺ toolbar button
    /// restores to these; the ✓ button shows only while the
    /// staged list differs from them.
    @State private var savedHosts: [(host: String, ip: String)] = []
    /// MITM-takeover note per host (upstream mitmTakeoverProvider):
    /// no data source exists in this tree, so the map stays empty
    /// and the subtitle never renders — the slot is ready.
    @State private var mitmTakeover: [String: String] = [:]
    /// Multi-select state (upstream selecting): checkboxes +
    /// toolbar delete / select-all.
    @State private var isSelecting = false
    @State private var selectedIndices: Set<Int> = []
    /// The row being dragged for reorder (long-press drag).
    @State private var draggingIndex: Int?
    /// Entry-form sheet state (add, or edit of formIndex).
    @State private var showEntryForm = false
    @State private var formIndex: Int?
    @State private var formHostDraft = ""
    @State private var formIpDraft = ""
    @State private var showQuickEdit = false
    @State private var showDeleteConfirm = false
    @State private var showResetConfirm = false
    @State private var showSaveChangesAlert = false

    /// The staged list differs from the last saved one (tuple
    /// arrays have no Equatable conformance, so compare by hand).
    private var isDirty: Bool {
        hosts.count != savedHosts.count
            || zip(hosts, savedHosts).contains { $0.0.host != $0.1.host || $0.0.ip != $0.1.ip }
    }

    private var hasInvalid: Bool {
        hosts.contains { $0.host.trimmingCharacters(in: .whitespaces).isEmpty || !Self.isValidIP($0.ip) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !subscriptionHosts.isEmpty {
                    UpstreamCardSection(header: "订阅自带（只读）") {
                        ForEach(Array(subscriptionHosts.enumerated()), id: \.offset) { index, entry in
                            if index > 0 { UpstreamDivider(leading: 16) }
                            HStack {
                                Text(entry.host)
                                    .font(.body)
                                    .foregroundStyle(Color(.label))
                                Spacer()
                                Text(entry.ip)
                                    .font(.system(.body, design: .monospaced))
                                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .frame(minHeight: 56)
                        }
                    }
                }
                // v0.2.234: empty state — blue server illustration
                // + "暂无数据", no description (upstream NullStatus).
                if hosts.isEmpty {
                    VStack(spacing: 12) {
                        HostsEmptyIllustration()
                        Text("暂无数据")
                            .font(.headline)
                            .foregroundStyle(Color(.label))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    UpstreamCardSection(header: "Hosts") {
                        ForEach(Array(hosts.enumerated()), id: \.offset) { index, entry in
                            if index > 0 { UpstreamDivider(leading: isSelecting ? 56 : 16) }
                            hostRow(index: index, entry: entry)
                        }
                        if hosts.contains(where: { !Self.isValidIP($0.ip) }) {
                            if !hosts.isEmpty { UpstreamDivider(leading: 16) }
                            Text("标红的 IP 格式不对：应为 IPv4（如 1.2.3.4）或 IPv6 地址。")
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .overlay(alignment: .top) {
            if showRestartTip {
                LiveApplyRestartBanner(isBusy: isRestartingVpn) {
                    Task { await restartVpn() }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
        }
        // v0.2.234: no .upstreamNavBar — the back button needs a
        // custom action (the return-with-unsaved-changes guard),
        // so the bar is built here like EditProfileView does
        // (UpstreamBackButton + headline title). The bar
        // background still comes from concordNavBarBackground().
        .navigationBarBackButtonHidden(true)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .concordNavBarBackground()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 16) {
                    UpstreamBackButton {
                        backTapped()
                    }
                    Text("Hosts")
                        .font(.headline)
                        .foregroundStyle(Color(.label))
                }
            }
            if isSelecting {
                // Upstream selecting app bar: delete + select-all.
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamWhiteCircleBarButton(systemName: "trash", label: "删除") {
                        if !selectedIndices.isEmpty { showDeleteConfirm = true }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamWhiteCircleBarButton(
                        systemName: selectedIndices.count == hosts.count && !hosts.isEmpty ? "checkmark.square" : "square",
                        label: "全选"
                    ) {
                        if selectedIndices.count == hosts.count {
                            selectedIndices = []
                        } else {
                            selectedIndices = Set(hosts.indices)
                        }
                    }
                }
            } else {
                // Upstream Scaffold order: iconActions (↺), actions
                // (⊕), confirmationAction (✓). ↺/✓ only when dirty.
                if isDirty {
                    ToolbarItem(placement: .topBarTrailing) {
                        UpstreamWhiteCircleBarButton(systemName: "arrow.counterclockwise", label: "重置") {
                            showResetConfirm = true
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamBarButtonMenu(systemName: "plus", label: "添加", whiteCircle: true) {
                        Button {
                            UpstreamHaptics.tap()
                            openAddForm()
                        } label: {
                            Label("添加", systemImage: "plus")
                        }
                        Button {
                            UpstreamHaptics.tap()
                            showQuickEdit = true
                        } label: {
                            Label("快速编辑", systemImage: "square.and.pencil")
                        }
                    }
                }
                if isDirty {
                    ToolbarItem(placement: .topBarTrailing) {
                        UpstreamWhiteCircleBarButton(systemName: "checkmark", label: "保存") {
                            save()
                        }
                    }
                }
            }
        }
        .onAppear { load() }
        .sheet(isPresented: $showEntryForm) {
            HostsEntryFormSheet(
                hostText: $formHostDraft,
                ipText: $formIpDraft,
                isEdit: formIndex != nil,
                validate: entryFormIssue,
                onCommit: commitEntryForm
            )
            .formSheetChrome()
        }
        .sheet(isPresented: $showQuickEdit) {
            HostsQuickEditSheet(hosts: $hosts)
                .formSheetChrome()
        }
        .alert("提示", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) {
                UpstreamHaptics.tap()
                deleteSelected()
            }
            Button("取消", role: .cancel) {}
        } message: {
            // Upstream deleteMultipTip(title).
            Text("确定删除选中的Hosts吗？")
        }
        .alert("提示", isPresented: $showResetConfirm) {
            Button("重置", role: .destructive) {
                UpstreamHaptics.tap()
                hosts = savedHosts
            }
            Button("取消", role: .cancel) {}
        } message: {
            // Upstream resetPageChangesTip.
            Text("当前页面存在更改，确定重置吗？")
        }
        .alert("提示", isPresented: $showSaveChangesAlert) {
            // Upstream showSaveChanges: 取消 = leave without
            // saving, 确认 = save + leave, dismissing = stay.
            // iOS alerts cannot be dismissed by tapping outside,
            // so the three outcomes are three buttons: 保存
            // (= 确认）, 放弃更改 (= 取消）, 取消 (= stay).
            Button("保存") { save(); dismiss() }
            Button("放弃更改", role: .destructive) { dismiss() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("是否保存更改？")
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

    /// One user row: stacked domain title + IP subtitle (upstream
    /// MapEditView rows). Tap edits (or toggles selection while
    /// selecting); long-press drag reorders; long-press menu
    /// enters multi-select.
    private func hostRow(index: Int, entry: (host: String, ip: String)) -> some View {
        Button {
            if isSelecting {
                if selectedIndices.contains(index) {
                    selectedIndices.remove(index)
                } else {
                    selectedIndices.insert(index)
                }
            } else {
                openEditForm(index: index)
            }
        } label: {
            HStack(spacing: 16) {
                if isSelecting {
                    UpstreamAnimatedCheckmark(isSelected: selectedIndices.contains(index), kind: .square, size: 24)
                        .frame(width: 24, height: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.host)
                        .font(.body)
                        .foregroundStyle(Color(.label))
                        .lineLimit(1)
                    Text(entry.ip)
                        .font(.footnote)
                        .foregroundStyle(Self.isValidIP(entry.ip) ? ConcordTheme.onSurfaceVariant : Color.red)
                    if let module = mitmTakeover[entry.host] {
                        Text("已被模块 \(module) 覆盖")
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        }
        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
        .onDrag {
            draggingIndex = index
            return NSItemProvider(object: "\(index)" as NSString)
        }
        .onDrop(of: ["public.plain-text"], delegate: HostReorderDropDelegate(index: index, hosts: $hosts, draggingIndex: $draggingIndex))
        .contextMenu {
            Button {
                UpstreamHaptics.tap()
                isSelecting = true
                selectedIndices = [index]
            } label: {
                Label("选择", systemImage: "checkmark.circle")
            }
        }
    }

    /// Back-button tap (upstream PopGuard): while selecting, the
    /// first back clears the selection; while dirty, it asks
    /// whether to save; otherwise it pops.
    /// NOTE: the FullScreenDragBack edge swipe (applied by the
    /// caller) still pops without asking — the guard covers the
    /// button tap only, same as EditProfileView.
    private func backTapped() {
        if isSelecting {
            isSelecting = false
            selectedIndices = []
        } else if isDirty {
            showSaveChangesAlert = true
        } else {
            dismiss()
        }
    }

    private func deleteSelected() {
        for index in selectedIndices.sorted(by: >) {
            hosts.remove(at: index)
        }
        selectedIndices = []
        isSelecting = false
    }

    private func openAddForm() {
        formIndex = nil
        formHostDraft = ""
        formIpDraft = ""
        showEntryForm = true
    }

    private func openEditForm(index: Int) {
        formIndex = index
        formHostDraft = hosts[index].host
        formIpDraft = hosts[index].ip
        showEntryForm = true
    }

    /// The entry form's validation (upstream _MapEntryForm):
    /// 键/值 empty, duplicate key, invalid IP. Length is enforced
    /// by truncation in the form fields (TextInputLimits.domain /
    /// hostValue), not by an error. The duplicate check skips the
    /// row being edited.
    private func entryFormIssue(host: String, ip: String) -> (HostsEntryFormSheet.Field, String)? {
        let h = host.trimmingCharacters(in: .whitespaces)
        let i = ip.trimmingCharacters(in: .whitespaces)
        if h.isEmpty { return (.host, "键不能为空") }
        let clash = hosts.enumerated().contains { idx, entry in
            entry.host == h && idx != formIndex
        }
        if clash { return (.host, "键当前已存在") }
        if i.isEmpty { return (.ip, "值不能为空") }
        if !Self.isValidIP(i) { return (.ip, "IP 格式不对：应为 IPv4（如 1.2.3.4）或 IPv6 地址") }
        return nil
    }

    /// The entry form's commit — stages the entry (the toolbar ✓
    /// saves). A same-host add updates in place; an edit replaces
    /// the row, keeping its position (insertion order).
    private func commitEntryForm() {
        let host = formHostDraft.trimmingCharacters(in: .whitespaces)
        let ip = formIpDraft.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, !ip.isEmpty else { return }
        if let index = formIndex {
            hosts[index] = (host: host, ip: ip)
        } else if let existing = hosts.firstIndex(where: { $0.host == host }) {
            hosts[existing].ip = ip
        } else {
            hosts.append((host: host, ip: ip))
        }
    }

    static func isValidIP(_ value: String) -> Bool {
        let ip = value.trimmingCharacters(in: .whitespaces)
        if ip.contains(":") { return ip.count >= 2 && !ip.hasPrefix(":") && !ip.hasSuffix(":") }
        let octets = ip.split(separator: ".")
        guard octets.count == 4 else { return false }
        return octets.allSatisfy { octet in
            !octet.isEmpty && octet.count <= 3 && octet.allSatisfy(\.isNumber)
                && (Int(octet).map { (0...255).contains($0) } ?? false)
        }
    }

    private var fileURL: URL? {
        ConfigStore.sharedFileURL(name: ConfigStore.hostsFileName)
    }

    private func load() {
        subscriptionHosts = Self.subscriptionHosts(from: profileStore.activeProfileYAML())
        guard let url = fileURL,
              let data = try? Data(contentsOf: url) else {
            hosts = []
            savedHosts = []
            return
        }
        // Insertion order (upstream), not alphabetical: the
        // order-preserving scanner first, the sorted-dict parse
        // only as a fallback for files the scanner rejects.
        let parsed: [(host: String, ip: String)]
        if let ordered = Self.orderedHosts(from: data) {
            parsed = ordered
        } else if let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            parsed = json.sorted { $0.key < $1.key }.map { (host: $0.key, ip: $0.value) }
        } else {
            parsed = []
        }
        // hosts.json may already hold a merged set (written by
        // save() below): entries identical to a subscription host
        // are shown in the read-only section, not duplicated here.
        // A same-host entry with a DIFFERENT IP stays: it is a
        // user override and wins on save.
        let subByHost: [String: String] = subscriptionHosts.reduce(into: [:]) { $0[$1.host] = $1.ip }
        hosts = parsed.filter { subByHost[$0.host] != $0.ip }
        savedHosts = hosts
    }

    private func save() {
        guard let url = fileURL else { return }
        // B16: save the MERGED set — subscription hosts first (in
        // their order), then the user's entries in staged order
        // (user wins on a conflict, keeping the position) — so
        // the overlay never drops the subscription's hosts.
        var merged: [(host: String, ip: String)] = subscriptionHosts
        for entry in hosts {
            let host = entry.host.trimmingCharacters(in: .whitespaces)
            let ip = entry.ip.trimmingCharacters(in: .whitespaces)
            guard !host.isEmpty else { continue }
            if let existing = merged.firstIndex(where: { $0.host == host }) {
                merged[existing].ip = ip
            } else {
                merged.append((host: host, ip: ip))
            }
        }
        guard let data = Self.orderedJSONData(merged) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        savedHosts = hosts
        // S-P6 (v0.2.249): re-apply live when the tunnel is
        // running — the extension merges the fresh hosts.json into
        // config.apply's overlay. Success and the VPN-off case
        // stay silent (the save just works / applies at the next
        // start, like the DNS pages); a failed live apply shows
        // the restart tip instead of silently doing nothing.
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

    /// Order-preserving parse of a flat {"host": "ip"} JSON object
    /// (insertion order — JSONSerialization loses it). A small
    /// scanner decoding each quoted token (escapes + \uXXXX);
    /// returns nil for anything it cannot parse, and the caller
    /// falls back to the sorted-dict parse.
    private static func orderedHosts(from data: Data) -> [(host: String, ip: String)]? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        var index = text.startIndex
        func skipWhitespace() {
            while index < text.endIndex, text[index].isWhitespace { text.formIndex(after: &index) }
        }
        func parseString() -> String? {
            guard index < text.endIndex, text[index] == "\"" else { return nil }
            text.formIndex(after: &index)
            var out = ""
            while index < text.endIndex {
                let ch = text[index]
                if ch == "\"" {
                    text.formIndex(after: &index)
                    return out
                }
                if ch == "\\" {
                    text.formIndex(after: &index)
                    guard index < text.endIndex else { return nil }
                    let esc = text[index]
                    switch esc {
                    case "\"": out.append("\"")
                    case "\\": out.append("\\")
                    case "/": out.append("/")
                    case "b": out.append("\u{08}")
                    case "f": out.append("\u{0C}")
                    case "n": out.append("\n")
                    case "r": out.append("\r")
                    case "t": out.append("\t")
                    case "u":
                        var code = 0
                        for _ in 0..<4 {
                            text.formIndex(after: &index)
                            guard index < text.endIndex, let digit = text[index].hexDigitValue else { return nil }
                            code = code * 16 + digit
                        }
                        guard let scalar = Unicode.Scalar(code) else { return nil }
                        out.unicodeScalars.append(scalar)
                    default: return nil
                    }
                    text.formIndex(after: &index)
                } else {
                    out.append(ch)
                    text.formIndex(after: &index)
                }
            }
            return nil
        }
        skipWhitespace()
        guard index < text.endIndex, text[index] == "{" else { return nil }
        text.formIndex(after: &index)
        var out: [(host: String, ip: String)] = []
        skipWhitespace()
        if index < text.endIndex, text[index] == "}" { return out }
        while index < text.endIndex {
            skipWhitespace()
            guard let key = parseString() else { return nil }
            skipWhitespace()
            guard index < text.endIndex, text[index] == ":" else { return nil }
            text.formIndex(after: &index)
            skipWhitespace()
            guard let value = parseString() else { return nil }
            out.append((host: key, ip: value))
            skipWhitespace()
            if index < text.endIndex, text[index] == "," {
                text.formIndex(after: &index)
                skipWhitespace()
                if index < text.endIndex, text[index] == "}" {
                    text.formIndex(after: &index)
                    return out
                }
                continue
            }
            if index < text.endIndex, text[index] == "}" {
                text.formIndex(after: &index)
                return out
            }
            return nil
        }
        return nil
    }

    /// Order-preserving write of a flat {"host": "ip"} JSON object
    /// (the mirror of orderedHosts — JSONSerialization would sort
    /// the keys and lose the staged order).
    private static func orderedJSONData(_ entries: [(host: String, ip: String)]) -> Data? {
        var parts: [String] = []
        for entry in entries {
            parts.append("\"\(jsonEscaped(entry.host))\":\"\(jsonEscaped(entry.ip))\"")
        }
        return ("{\(parts.joined(separator: ","))}").data(using: .utf8)
    }

    private static func jsonEscaped(_ value: String) -> String {
        var out = ""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }

    /// The active subscription's own `hosts:` mapping, parsed out
    /// of its YAML text (block style, plus a simple one-line flow
    /// map `hosts: {a: 1.2.3.4}`). Values may be quoted; comment
    /// lines and blank lines are skipped; parsing stops at the
    /// next top-level key.
    static func subscriptionHosts(from yaml: String?) -> [(host: String, ip: String)] {
        guard let yaml else { return [] }
        let lines = yaml.components(separatedBy: "\n")
        guard let keyIndex = lines.firstIndex(where: { $0 == "hosts:" || $0.hasPrefix("hosts: ") }) else { return [] }
        let rest = lines[keyIndex].dropFirst("hosts:".count).trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty {
            if rest == "{}" || rest == "null" || rest == "~" { return [] }
            if rest.hasPrefix("{") { return parseFlowHosts(String(rest)) }
            return []
        }
        var out: [(host: String, ip: String)] = []
        var i = keyIndex + 1
        while i < lines.count {
            let line = lines[i]
            if line.isEmpty { i += 1; continue }
            // A non-indented line starts the next top-level key.
            if !line.hasPrefix(" ") && !line.hasPrefix("\t") { break }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") { i += 1; continue }
            guard let colon = trimmed.firstIndex(of: ":") else { i += 1; continue }
            let host = unquote(String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces))
            var value = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if let hash = value.firstIndex(of: "#") {
                value = String(value[..<hash]).trimmingCharacters(in: .whitespaces)
            }
            let ip = unquote(value)
            if !host.isEmpty, !ip.isEmpty { out.append((host: host, ip: ip)) }
            i += 1
        }
        return out
    }

    /// Parse a one-line flow map `hosts: {a: 1.2.3.4, "b.c": "5.6.7.8"}`.
    private static func parseFlowHosts(_ text: String) -> [(host: String, ip: String)] {
        var body = text.trimmingCharacters(in: .whitespaces)
        guard body.hasPrefix("{"), body.hasSuffix("}") else { return [] }
        body = String(body.dropFirst().dropLast())
        var parts: [String] = []
        var current = ""
        var quote: Character? = nil
        for ch in body {
            if let q = quote {
                current.append(ch)
                if ch == q { quote = nil }
            } else if ch == "\"" || ch == "'" {
                quote = ch
                current.append(ch)
            } else if ch == "," {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(current) }
        var out: [(host: String, ip: String)] = []
        for part in parts {
            guard let colon = part.firstIndex(of: ":") else { continue }
            let host = unquote(String(part[..<colon]))
            let ip = unquote(String(part[part.index(after: colon)...]))
            if !host.isEmpty, !ip.isEmpty { out.append((host: host, ip: ip)) }
        }
        return out
    }

    private static func unquote(_ value: String) -> String {
        let text = value.trimmingCharacters(in: .whitespaces)
        if text.count >= 2,
           (text.hasPrefix("\"") && text.hasSuffix("\"")) || (text.hasPrefix("'") && text.hasSuffix("'")) {
            return String(text.dropFirst().dropLast())
        }
        return text
    }
}

// MARK: - Add/edit entry form (upstream _MapEntryForm, FormPage sheet)

/// Bottom form sheet for adding / editing one host (upstream
/// _MapEntryForm): ×/✓ white circles, 键/值 rows with 必填 hints,
/// top error banner + pink invalid row, ✓ always tappable (an
/// invalid tap shows the error and stays open). Length limits are
/// enforced by truncation (TextInputLimits.domain 512 /
/// hostValue 2048), like UpstreamInputDialog's maxLength.
private struct HostsEntryFormSheet: View {
    enum Field { case host, ip }

    @Binding var hostText: String
    @Binding var ipText: String
    var isEdit: Bool
    var validate: (String, String) -> (Field, String)?
    var onCommit: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var attempted = false

    /// The error to show: live after the first submit attempt.
    private var issue: (Field, String)? {
        attempted ? validate(hostText, ipText) : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let issue {
                        UpstreamErrorBanner(message: issue.1)
                    }
                    UpstreamCardSection(header: nil) {
                        formField(label: "键", text: $hostText, maxLength: 512, invalid: issue?.0 == .host, roundTop: true)
                        UpstreamDivider(leading: 16)
                        formField(label: "值", text: $ipText, maxLength: 2048, invalid: issue?.0 == .ip, roundBottom: true)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 16)
            }
            .background(ConcordTheme.pageBackground)
            .navigationTitle(isEdit ? "编辑" : "添加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    UpstreamWhiteCircleBarButton(systemName: "xmark", label: "取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamWhiteCircleBarButton(systemName: "checkmark", label: "保存") {
                        attempted = true
                        if validate(hostText, ipText) == nil {
                            onCommit()
                            dismiss()
                        }
                    }
                }
            }
        }
    }

    private func formField(label: String, text: Binding<String>, maxLength: Int, invalid: Bool, roundTop: Bool = false, roundBottom: Bool = false) -> some View {
        HStack(spacing: 16) {
            Text(label)
                .font(.body)
                .foregroundStyle(Color(.label))
            Spacer()
            TextField("必填", text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .multilineTextAlignment(.trailing)
                .font(.body)
                .onChange(of: text.wrappedValue) { _, new in
                    if new.count > maxLength { text.wrappedValue = String(new.prefix(maxLength)) }
                }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(
            invalid ? Color.red.opacity(0.08) : Color.clear,
            in: UnevenRoundedRectangle(
                topLeadingRadius: roundTop ? 24 : 0,
                bottomLeadingRadius: roundBottom ? 24 : 0,
                bottomTrailingRadius: roundBottom ? 24 : 0,
                topTrailingRadius: roundTop ? 24 : 0,
                style: .continuous
            )
        )
    }
}

// MARK: - Quick editor (upstream EditorPage, quick edit)

/// Bulk `key: value` editor for the staged user entries only
/// (upstream quick edit). Opens with the three-shape indicator
/// (~600ms, the Scripts entry precedent), then a monospaced
/// TextEditor. Parse errors are "第 N 行：…" (lineIssueTip) in a
/// top banner; ✓ stays open on error. Duplicates are last-wins.
private struct HostsQuickEditSheet: View {
    @Binding var hosts: [(host: String, ip: String)]
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var phase: QuickEditPhase = .loading
    @State private var parseError: String?

    private enum QuickEditPhase { case loading, content }

    var body: some View {
        NavigationStack {
            ZStack {
                if phase == .loading {
                    ZStack {
                        ConcordTheme.pageBackground
                        ThreeShapeLoadingIndicator()
                    }
                } else {
                    VStack(alignment: .leading, spacing: 24) {
                        if let parseError {
                            UpstreamErrorBanner(message: parseError)
                        }
                        TextEditor(text: $text)
                            .font(.system(.body, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .scrollContentBackground(.hidden)
                            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 16)
                }
            }
            .background(ConcordTheme.pageBackground)
            .navigationTitle("快速编辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    UpstreamWhiteCircleBarButton(systemName: "xmark", label: "取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    UpstreamWhiteCircleBarButton(systemName: "checkmark", label: "保存") {
                        commit()
                    }
                }
            }
            .task {
                text = hosts.map { "\($0.host): \($0.ip)" }.joined(separator: "\n")
                try? await Task.sleep(for: .milliseconds(600))
                if !Task.isCancelled { phase = .content }
            }
        }
    }

    private func commit() {
        guard phase == .content else { return }
        var out: [(host: String, ip: String)] = []
        let lines = text.components(separatedBy: "\n")
        for (offset, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let number = offset + 1
            guard let colon = line.firstIndex(of: ":") else {
                parseError = "第 \(number) 行：格式应为 键: 值"
                return
            }
            let host = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let ip = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if host.isEmpty {
                parseError = "第 \(number) 行：键不能为空"
                return
            }
            if host.count > 512 {
                parseError = "第 \(number) 行：键最多512个字符"
                return
            }
            if ip.isEmpty {
                parseError = "第 \(number) 行：值不能为空"
                return
            }
            if ip.count > 2048 {
                parseError = "第 \(number) 行：值最多2048个字符"
                return
            }
            if !HostsView.isValidIP(ip) {
                parseError = "第 \(number) 行：IP 格式不对"
                return
            }
            if let existing = out.firstIndex(where: { $0.host == host }) {
                out[existing].ip = ip
            } else {
                out.append((host: host, ip: ip))
            }
        }
        hosts = out
        dismiss()
    }
}

// MARK: - Empty state illustration (upstream NullStatus, blue server)

/// Blue server illustration for the empty state (frame_40):
/// 160pt rounded square, accent 15% fill, blue server glyph,
/// four accent decorations (+, ring, ~, dot). Static — the video
/// shows no entry animation on this page.
private struct HostsEmptyIllustration: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(ConcordTheme.accent.opacity(0.15))
                .frame(width: 160, height: 160)
            Image(systemName: "server.rack")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(ConcordTheme.accent)
            decoration(Text("+").font(.system(size: 20, weight: .bold)), offset: CGPoint(x: -96, y: -88))
            decoration(Circle().stroke(ConcordTheme.accent, lineWidth: 3).frame(width: 22, height: 22), offset: CGPoint(x: 96, y: -40))
            decoration(Text("~").font(.system(size: 22, weight: .bold)), offset: CGPoint(x: 88, y: -96))
            decoration(Circle().fill(ConcordTheme.accent).frame(width: 10, height: 10), offset: CGPoint(x: -92, y: 88))
        }
        .frame(width: 220, height: 220)
    }

    private func decoration<V: View>(_ content: V, offset: CGPoint) -> some View {
        content
            .foregroundStyle(ConcordTheme.accent)
            .offset(x: offset.x, y: offset.y)
    }
}

// MARK: - Long-press drag reorder

/// Drop delegate for the user rows (upstream ReorderDragStartListener
/// long-press drag). The move rule is Swift's
/// move(fromOffsets:toOffset:) with toOffset = the hovered row's
/// index — correct for both directions (validated in a prototype:
/// drag B(1) down over C(2) → [A,C,B,D]; drag D(3) up over B(1) →
/// [A,D,B,C]); after the move the dragged item sits at the hovered
/// index, so draggingIndex follows it.
private struct HostReorderDropDelegate: DropDelegate {
    let index: Int
    @Binding var hosts: [(host: String, ip: String)]
    @Binding var draggingIndex: Int?

    func dropEntered(info: DropInfo) {
        guard let from = draggingIndex, from != index else { return }
        withAnimation {
            hosts.move(fromOffsets: IndexSet(integer: from), toOffset: index)
        }
        draggingIndex = index
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingIndex = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
