import SwiftUI
import Charts
import CoreTransferable
import UniformTypeIdentifiers

struct InboundAccessView: View {
    @EnvironmentObject private var client: ConcordClient
    @State private var settings = InboundAccessSettings.load()
    @State private var allowed = InboundAccessSettings.load().lanAllowedIps.joined(separator: "\n")
    @State private var denied = InboundAccessSettings.load().lanDisallowedIps.joined(separator: "\n")
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                TextField("监听地址", text: $settings.bindAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } footer: {
                Text("仅在常规设置允许局域网连接时生效。* 表示监听所有地址；局域网访问仍受下方 CIDR 列表约束。")
            }
            Section("允许访问的 CIDR（每行一个）") {
                TextEditor(text: $allowed).frame(minHeight: 100)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            Section("拒绝访问的 CIDR（优先于允许列表）") {
                TextEditor(text: $denied).frame(minHeight: 100)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            Section {
                Button("保存并应用") {
                    busy = true
                    Task { @MainActor in
                        defer { busy = false }
                        do {
                            settings.lanAllowedIps = lines(allowed)
                            settings.lanDisallowedIps = lines(denied)
                            try settings.save()
                            if client.mode == .live && TunnelManager.shared.isRunning {
                                let value = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(settings))
                                let _: EmptyResult = try await client.featureCall(method: "config.patch", params: value, resultType: EmptyResult.self)
                                message = "已应用到运行中的核心"
                            } else { message = "已保存，下次连接 VPN 时生效" }
                        } catch { message = error.localizedDescription }
                    }
                }
                if let message { Text(message).textSelection(.enabled) }
            }
        }
        .navigationTitle("局域网访问控制")
        .disabled(busy || client.mode == .sample)
    }

    private func lines(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

struct TailnetView: View {
    @EnvironmentObject private var client: ConcordClient
    @Environment(\.openURL) private var openURL
    @State private var settings = TailnetSettings.load()
    @State private var status: ConcordMeshStatus?
    @State private var busy = false
    @State private var error: String?
    @State private var pingResults: [String: String] = [:]
    @State private var confirmLogout = false

    var body: some View {
        Form {
            if client.mode == .sample {
                Section { Text("示例数据模式：切换到实时核心后管理 Tailnet。") }
            }
            if let error { Section { Text(error).foregroundStyle(.red).textSelection(.enabled) } }
            Section {
                LabeledContent("状态", value: status?.state ?? "尚未读取")
                if let status {
                    LabeledContent("网络", value: status.name.isEmpty ? "—" : status.name)
                    if let own = status.own {
                        LabeledContent("本机", value: own.name)
                        Text(own.addrs.joined(separator: "\n")).textSelection(.enabled)
                    }
                    if let message = status.error, !message.isEmpty { Text(message).foregroundStyle(.red) }
                    if let message = status.login.error { Text(message).foregroundStyle(.red) }
                    if let link = status.login.url, let url = safeLoginURL(link) {
                        Button("打开登录页面") { openURL(url) }
                    }
                }
                Button("请求登录链接") { run { try await client.meshLogin() } }
                    .disabled(!TunnelManager.shared.isRunning)
                Button("退出登录", role: .destructive) { confirmLogout = true }
                    .disabled(!TunnelManager.shared.isRunning)
            } header: { Text("网络状态") } footer: {
                Text("Tailnet 随 VPN 核心运行。请连接 VPN 后登录或管理设备；关闭 VPN 时保存的配置将在下次连接生效。")
            }
            Section("Tailnet 配置") {
                Toggle("启用 Tailscale", isOn: $settings.enable)
                TextField("设备名称", text: $settings.hostname)
                SecureField("Auth Key（可选，也可使用登录链接）", text: $settings.authKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("控制服务器（留空使用 Tailscale）", text: $settings.controlURL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("拨号代理（留空直连）", text: $settings.dialerProxy)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Toggle("接受子网路由", isOn: $settings.acceptRoutes)
                Toggle("临时设备", isOn: $settings.ephemeral)
                Toggle("出口节点允许访问局域网", isOn: $settings.allowLAN)
                Button(TunnelManager.shared.isRunning ? "保存并重启 VPN" : "保存并应用") {
                    run {
                        try settings.save()
                        try await client.applyTailnetSettings()
                    }
                }
            }
            Section("出口节点") {
                Button("不使用出口节点") { setExit("") }
                Button("自动选择出口节点") { setExit("auto:any") }
                if let status {
                    ForEach(status.peers.filter { $0.exitOption }) { peer in
                        Button {
                            setExit(peer.addrs.first ?? peer.name)
                        } label: {
                            HStack {
                                Text(peer.name)
                                Spacer()
                                if status.exitNode == peer.id { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
            }
            .disabled(!TunnelManager.shared.isRunning)
            if let peers = status?.peers, !peers.isEmpty {
                Section("网络设备") {
                    ForEach(peers) { peer in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(peer.name).font(.headline)
                                Spacer()
                                Text(peer.online ? "在线" : "离线").foregroundStyle(.secondary)
                            }
                            Text(peer.addrs.joined(separator: ", ")).textSelection(.enabled)
                            if !peer.dnsName.isEmpty { Text(peer.dnsName).font(.caption).textSelection(.enabled) }
                            if !peer.os.isEmpty { LabeledContent("系统", value: peer.os).font(.caption) }
                            if !peer.online && peer.lastSeen > 0 {
                                LabeledContent("最后在线") {
                                    Text(Date(timeIntervalSince1970: Double(peer.lastSeen) / 1000), style: .relative)
                                }.font(.caption)
                            }
                            if peer.keyExpiry > 0 {
                                LabeledContent("密钥到期") {
                                    Text(Date(timeIntervalSince1970: Double(peer.keyExpiry) / 1000), style: .date)
                                }.font(.caption)
                            }
                            if !peer.routes.isEmpty { Text(peer.routes.joined(separator: ", ")).font(.caption) }
                            Text("↓ \(bytes(peer.rx))  ↑ \(bytes(peer.tx))").font(.caption)
                            if let result = pingResults[peer.id] { Text(result).font(.caption) }
                            Button("连通性测试") {
                                run {
                                    guard let address = peer.addrs.first else {
                                        throw ConcordClientError.transport("设备没有可测试的地址")
                                    }
                                    let result = try await client.meshPing(address)
                                    pingResults[peer.id] = String(format: "%.1f ms · %@ · %@", Double(result.latencyUs) / 1000, result.path, result.via)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Tailnet")
        .disabled(busy || client.mode == .sample)
        .overlay { if busy { ProgressView() } }
        .confirmationDialog("退出 Tailnet 登录？", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { run { try await client.meshLogout() } }
        }
        .refreshable { await refresh() }
        .task {
            while !Task.isCancelled {
                await refresh()
                do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { break }
            }
        }
    }

    private func safeLoginURL(_ value: String) -> URL? {
        guard let url = URL(string: value), ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              url.host?.isEmpty == false, url.user == nil, url.password == nil else { return nil }
        return url
    }

    @MainActor private func refresh() async {
        guard client.mode == .live, !busy else { return }
        guard TunnelManager.shared.isRunning else { status = nil; error = nil; return }
        do {
            status = try await client.meshStatus()
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await action()
                if TunnelManager.shared.isRunning { status = try await client.meshStatus() }
                error = nil
            }
            catch { self.error = error.localizedDescription }
        }
    }

    private func setExit(_ node: String) {
        run {
            try await client.meshSetExitNode(node)
            var saved = TailnetSettings.load()
            saved.exitNode = node
            try saved.save()
            settings.exitNode = node
        }
    }

    private func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .binary)
    }
}

struct UsageHistoryView: View {
    @ObservedObject private var store = UsageStore.shared
    @State private var days = 1
    @State private var dimension = "域名"
    @State private var query = ""
    @State private var direction = "全部"
    @State private var selectedGroup: String?
    private let dimensions = ["域名", "主机", "节点", "应用"]

    @State private var summary = UsageHistorySummary()
    @State private var computing = false
    @State private var recording = UsageRecordingSettings.loadCurrent()
    @State private var recordingError: String?
    @State private var calendarDay = Calendar.current.startOfDay(for: Date())

    private var request: UsageHistoryRequest {
        UsageHistoryRequest(revision: store.revision, calendarDay: calendarDay,
            query: UsageHistoryQuery(days: days, dimension: dimension, text: query, direction: direction))
    }

    private func category(_ entry: ConcordUsageEntry) -> String { request.query.category(entry) }

    var body: some View {
        List {
            Section {
                Toggle("记录流量（下次连接生效）", isOn: $recording.enabled)
                if let recordingError { Text(recordingError).foregroundStyle(.red) }
                Picker("时间范围", selection: $days) {
                    Text("今天").tag(1); Text("7 天").tag(7); Text("30 天").tag(30); Text("90 天").tag(90)
                }
                Picker("流量方向", selection: $direction) {
                    Text("全部").tag("全部"); Text("代理").tag("代理"); Text("直连").tag("直连")
                }
                LabeledContent("上传", value: bytes(summary.up))
                LabeledContent("下载", value: bytes(summary.down))
                LabeledContent("代理流量", value: bytes(summary.proxy))
                LabeledContent("直连流量", value: bytes(summary.direct))
                ShareLink("导出 CSV", item: UsageCSVExport(entries: summary.entries), preview: SharePreview("流量统计 CSV"))
                    .disabled(summary.entries.isEmpty || computing)
            } footer: {
                Text("由隧道核心记录，开启记录后每 15 秒保存一次，保留 90 天。记录开关在下次连接 VPN 时生效。iOS 无法识别连接所属 App，应用分类可能显示为未知。首次启用前的数据无法补录；系统强制终止扩展时尚未保存的批次可能丢失。")
            }
            if !summary.series.isEmpty {
                Section("流量趋势") {
                    Chart(summary.series, id: \.0) { point in
                        BarMark(x: .value("时间", point.0), y: .value("字节", point.1))
                    }.frame(height: 180)
                }
            }
            if let error = store.error { Section { Text(error).foregroundStyle(.red) } }
            Section("流量排行") {
                Picker("分类", selection: $dimension) {
                    ForEach(dimensions, id: \.self) { Text($0) }
                }
                ForEach(summary.groups, id: \.0) { group in
                    Button { selectedGroup = group.0 } label: {
                        LabeledContent(group.0, value: bytes(group.1))
                    }
                }
                if summary.entries.isEmpty { Text("尚无记录，请连接 VPN 后产生一些流量。 ").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("持久流量统计")
        .searchable(text: $query, prompt: "域名、主机、节点或应用")
        .sheet(item: Binding(get: { selectedGroup.map(UsageGroupSelection.init) }, set: { selectedGroup = $0?.name })) { group in
            NavigationStack {
                List {
                    ForEach(Array(summary.entries.filter { category($0) == group.name }.enumerated()), id: \.offset) { _, entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.host.isEmpty ? "未知主机" : entry.host)
                            Text("\(entry.node) · \(entry.direct ? "直连" : "代理")").font(.caption)
                            Text("↓ \(bytes(entry.down)) ↑ \(bytes(entry.up))").font(.caption)
                            Text(Date(timeIntervalSince1970: Double(entry.slot) / 1000), style: .date).font(.caption)
                        }
                    }
                }.navigationTitle(group.name)
                    .toolbar { Button("完成") { selectedGroup = nil } }
            }
        }
        .onChange(of: recording.enabled) { _, _ in
            do { try recording.saveCurrent(); recordingError = nil }
            catch { recordingError = error.localizedDescription }
        }
        .task(id: request) {
            computing = true
            let current = request.query
            let rows = store.entries
            let worker = Task.detached(priority: .utility) { current.summarize(rows) }
            let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            summary = result
            computing = false
        }
        .refreshable { await store.refresh(force: true) }
        .task {
            while !Task.isCancelled {
                await store.refresh(force: true)
                calendarDay = Calendar.current.startOfDay(for: Date())
                do { try await Task.sleep(nanoseconds: 15_000_000_000) } catch { break }
            }
        }
    }

    private func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .binary)
    }
}

private struct UsageHistoryRequest: Hashable {
    let revision: UInt64
    let calendarDay: Date
    let query: UsageHistoryQuery
}

private struct UsageCSVExport: Transferable {
    let entries: [ConcordUsageEntry]
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { value in
            await Task.detached(priority: .utility) { Data(UsageJournal.csv(value.entries).utf8) }.value
        }.suggestedFileName("concord-usage.csv")
    }
}

struct DashboardUsageCard: View {
    @ObservedObject private var store = UsageStore.shared
    @State private var summary = UsageHistorySummary()
    @State private var showHistory = false

    var body: some View {
        Button { showHistory = true } label: {
            VStack(alignment: .leading, spacing: 12) {
                CardTitleRow(icon: "chart.bar", title: "核心流量统计 · 今天")
                HStack {
                    Text("↑ " + bytes(summary.up))
                    Spacer()
                    Text("↓ " + bytes(summary.down))
                }
                Text(store.error ?? "含 App 关闭期间由隧道保存的流量")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(UpstreamInkButtonStyle())
        .concordCard()
        .sheet(isPresented: $showHistory) { NavigationStack { UsageHistoryView() } }
        .task {
            while !Task.isCancelled {
                await store.refresh()
                let rows = store.entries
                let worker = Task.detached(priority: .utility) { UsageHistoryQuery().summarize(rows) }
                let value = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
                guard !Task.isCancelled else { return }
                summary = value
                do { try await Task.sleep(nanoseconds: 15_000_000_000) } catch { return }
            }
        }
    }

    private func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .binary)
    }
}

struct DashboardTailnetCard: View {
    @EnvironmentObject private var client: ConcordClient
    @State private var status: ConcordMeshStatus?
    @State private var message = "尚未读取"
    @State private var showDetails = false

    var body: some View {
        Button { showDetails = true } label: {
            VStack(alignment: .leading, spacing: 12) {
                CardTitleRow(icon: "network", title: "Tailnet")
                if let status, !status.name.isEmpty { Text(status.name) }
                else { Text(message) }
                if let status {
                    Text("\(status.state) · \(status.peers.filter { $0.online }.count) 台设备在线")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(UpstreamInkButtonStyle())
        .concordCard()
        .sheet(isPresented: $showDetails) { NavigationStack { TailnetView() } }
        .task {
            while !Task.isCancelled {
                if client.mode == .live && TunnelManager.shared.isRunning && TailnetSettings.load().enable {
                    do { status = try await client.meshStatus(); message = status?.state ?? "尚未读取" }
                    catch { status = nil; message = error.localizedDescription }
                } else {
                    status = nil
                    message = TailnetSettings.load().enable ? "连接 VPN 后读取网络状态" : "未启用"
                }
                do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
            }
        }
    }
}

private struct UsageGroupSelection: Identifiable {
    let name: String
    var id: String { name }
}

struct CoreDiagnosticsView: View {
    @EnvironmentObject private var client: ConcordClient
    @State private var memory = ""
    @State private var ruleName = ""
    @State private var ruleURL = ""
    @State private var result = ""
    @State private var busy = false

    var body: some View {
        Form {
            Section("核心内存明细") {
                Button("读取内存明细") {
                    perform {
                        let value = try await client.memoryDetails()
                        memory = try pretty(value)
                    }
                }
                if !memory.isEmpty { Text(memory).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
            }
            Section("规则集检查") {
                TextField("提供方名称", text: $ruleName).textInputAutocapitalization(.never)
                TextField("规则集 URL（可选）", text: $ruleURL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("检查格式") {
                    perform {
                        let info = try await client.ruleSetInspect(name: ruleName, url: ruleURL)
                        result = "行为：\(info.behavior)\n格式：\(info.format)"
                    }
                }.disabled(ruleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !result.isEmpty { Text(result).textSelection(.enabled) }
            }
        }
        .navigationTitle("核心诊断")
        .disabled(busy)
        .overlay { if busy { ProgressView() } }
    }

    private func perform(_ action: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do { try await action() } catch { result = error.localizedDescription }
        }
    }

    private func pretty(_ value: JSONValue) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
