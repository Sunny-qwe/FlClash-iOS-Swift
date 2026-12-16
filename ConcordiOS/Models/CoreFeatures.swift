import Foundation
import Combine
import Network

struct InboundAccessSettings: Codable, Equatable {
    var bindAddress = "*"
    var lanAllowedIps = ["0.0.0.0/0", "::/0"]
    var lanDisallowedIps: [String] = []

    static func load() -> Self {
        guard let file = ConfigStore.sharedFileURL(name: "inbound-access.json"),
              let data = try? Data(contentsOf: file),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }

    static func validCIDR(_ text: String) -> Bool {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let prefix = Int(parts[1]), prefix >= 0 else { return false }
        return (IPv4Address(String(parts[0])) != nil && prefix <= 32) ||
               (IPv6Address(String(parts[0])) != nil && prefix <= 128)
    }

    func save() throws {
        guard bindAddress == "*" || IPv4Address(bindAddress) != nil || IPv6Address(bindAddress) != nil else {
            throw ConcordClientError.transport("监听地址应为 *、IPv4 或 IPv6 地址")
        }
        guard (lanAllowedIps + lanDisallowedIps).allSatisfy(Self.validCIDR) else {
            throw ConcordClientError.transport("访问控制列表包含无效的 IPv4/IPv6 CIDR")
        }
        guard let file = ConfigStore.sharedFileURL(name: "inbound-access.json") else {
            throw ConcordClientError.transport("无法访问共享容器")
        }
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }

    static func adopt(_ state: ConcordGeneralState) {
        guard let bindAddress = state.bindAddress, let allowed = state.lanAllowedIps,
              let denied = state.lanDisallowedIps else { return }
        let value = Self(bindAddress: bindAddress, lanAllowedIps: allowed, lanDisallowedIps: denied)
        if value != load() { try? value.save() }
    }
}

struct ConcordMeshPeer: Codable, Identifiable {
    let id: String
    let name: String
    let dnsName: String
    let addrs: [String]
    let os: String
    let online: Bool
    let exitOption: Bool
    let lastSeen: Int64
    let keyExpiry: Int64
    let routes: [String]
    let rx: UInt64
    let tx: UInt64
}

struct ConcordMeshLogin: Codable {
    let state: String
    var url: String? = nil
    var error: String? = nil
}

struct ConcordMeshStatus: Codable {
    let network: String
    let state: String
    let login: ConcordMeshLogin
    var error: String? = nil
    let name: String
    var own: ConcordMeshPeer? = nil
    let exitNode: String
    let peers: [ConcordMeshPeer]
}

struct ConcordMeshPing: Codable {
    let latencyUs: UInt64
    let path: String
    let via: String
}

extension ConcordClient {
    func featureCall<Result: Decodable>(method: String, params: JSONValue = .object([:]),
                                        resultType: Result.Type) async throws -> Result {
        if mode == .live && !TunnelManager.shared.isRunning {
            if method.hasPrefix("mesh.") {
                throw ConcordClientError.transport("请先连接 VPN，再管理 Tailnet 设备与登录")
            }
            try await AppCore.shared.ensureStarted()
            return try await AppCore.shared.featureRequest(method: method, params: params, resultType: resultType)
        }
        if mode == .live {
            return try await TunnelController.featureRequest(method: method, paramsData: JSONEncoder().encode(params), resultType: resultType)
        }
        return try await callRaw(method: method, paramsData: JSONEncoder().encode(params), resultType: resultType)
    }

    func meshStatus() async throws -> ConcordMeshStatus {
        try await featureCall(method: "mesh.status", params: .object(["network": .string("tailscale")]), resultType: ConcordMeshStatus.self)
    }

    func meshSnapshot() async throws -> ConcordMeshStatus {
        if mode == .live && !TunnelManager.shared.isRunning { return try await meshStatus() }
        return try await call(method: "mesh.watch", resultType: ConcordMeshStatus.self)
    }

    func meshLogin() async throws {
        let _: EmptyResult = try await featureCall(method: "mesh.login", params: .object(["network": .string("tailscale")]), resultType: EmptyResult.self)
    }

    func meshLogout() async throws {
        let _: EmptyResult = try await featureCall(method: "mesh.logout", params: .object(["network": .string("tailscale")]), resultType: EmptyResult.self)
    }

    func meshSetExitNode(_ node: String) async throws {
        let _: EmptyResult = try await featureCall(method: "mesh.setExitNode", params: .object([
            "network": .string("tailscale"), "exitNode": .string(node)]), resultType: EmptyResult.self)
    }

    func meshPing(_ address: String) async throws -> ConcordMeshPing {
        try await featureCall(method: "mesh.ping", params: .object([
            "network": .string("tailscale"), "addr": .string(address), "timeoutMs": .int(5000)]), resultType: ConcordMeshPing.self)
    }

    func ruleSetInspect(name: String, url: String? = nil) async throws -> ConcordRuleSetInfo {
        var params: [String: JSONValue] = ["name": .string(name)]
        if let url, !url.isEmpty { params["url"] = .string(url) }
        return try await featureCall(method: "ruleSet.inspect", params: .object(params), resultType: ConcordRuleSetInfo.self)
    }

    func applyTailnetSettings() async throws {
        guard mode == .live else { return }
        if TunnelManager.shared.isRunning {
            await TunnelManager.shared.stop()
            guard !TunnelManager.shared.isRunning else {
                throw ConcordClientError.transport("VPN 尚未停止，请稍后重试应用配置")
            }
            try await TunnelManager.shared.start()
        } else {
            return
        }
    }

    func memoryDetails() async throws -> JSONValue {
        try await featureCall(method: "core.stats", params: .object(["view": .string("detail")]), resultType: JSONValue.self)
    }
}

@MainActor
final class UsageStore: ObservableObject {
    static let shared = UsageStore()
    @Published private(set) var entries: [ConcordUsageEntry] = []
    @Published private(set) var error: String?
    @Published private(set) var revision: UInt64 = 0
    private var reading = false
    private var refreshedAt: Date?

    func refresh(force: Bool = false) async {
        guard !reading, force || (refreshedAt.map { Date().timeIntervalSince($0) >= 15 } ?? true) else { return }
        guard let home = ConfigStore.sharedFileURL(name: "usage")?.deletingLastPathComponent() else { return }
        reading = true
        defer { reading = false }
        do {
            let rows = try await Task.detached(priority: .utility) {
                try UsageJournal.read(in: UsageJournal.directory(in: home))
            }.value
            if entries != rows { entries = rows; revision &+= 1 }
            refreshedAt = Date()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension UsageRecordingSettings {
    static func loadCurrent() -> Self {
        guard let file = ConfigStore.sharedFileURL(name: fileName) else { return Self() }
        return load(in: file.deletingLastPathComponent())
    }

    func saveCurrent() throws {
        guard let file = ConfigStore.sharedFileURL(name: Self.fileName) else {
            throw ConcordClientError.transport("无法访问共享容器")
        }
        try save(in: file.deletingLastPathComponent())
    }
}

struct TailnetSettings: Codable {
    var enable = false
    var hostname = "concord-ios"
    var controlURL = ""
    var acceptRoutes = false
    var ephemeral = false
    var allowLAN = false
    var dialerProxy = ""
    var exitNode = ""
    var authKey = ""

    enum CodingKeys: String, CodingKey {
        case enable, hostname, ephemeral
        case controlURL = "control-url"
        case acceptRoutes = "accept-routes"
        case allowLAN = "exit-node-allow-lan-access"
        case dialerProxy = "dialer-proxy"
        case exitNode = "exit-node"
        case authKey = "auth-key"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enable = try values.decodeIfPresent(Bool.self, forKey: .enable) ?? false
        hostname = try values.decodeIfPresent(String.self, forKey: .hostname) ?? "concord-ios"
        controlURL = try values.decodeIfPresent(String.self, forKey: .controlURL) ?? ""
        acceptRoutes = try values.decodeIfPresent(Bool.self, forKey: .acceptRoutes) ?? false
        ephemeral = try values.decodeIfPresent(Bool.self, forKey: .ephemeral) ?? false
        allowLAN = try values.decodeIfPresent(Bool.self, forKey: .allowLAN) ?? false
        dialerProxy = try values.decodeIfPresent(String.self, forKey: .dialerProxy) ?? ""
        exitNode = try values.decodeIfPresent(String.self, forKey: .exitNode) ?? ""
        authKey = try values.decodeIfPresent(String.self, forKey: .authKey) ?? ""
    }

    var backupJSON: [String: Any] {
        ["enable": enable, "hostname": hostname, "controlUrl": controlURL,
         "ephemeral": ephemeral, "acceptRoutes": acceptRoutes, "exitNode": exitNode,
         "exitNodeAllowLanAccess": allowLAN]
    }

    static func restore(_ json: [String: Any]) throws {
        var value = Self()
        // Upstream backups deliberately omit auth keys. Keep the local key,
        // rather than clearing it or accepting a key from an archive.
        value.authKey = Self.load().authKey
        value.enable = json["enable"] as? Bool ?? false
        value.hostname = json["hostname"] as? String ?? "concord-ios"
        value.controlURL = json["controlUrl"] as? String ?? ""
        value.ephemeral = json["ephemeral"] as? Bool ?? false
        value.acceptRoutes = json["acceptRoutes"] as? Bool ?? false
        value.exitNode = json["exitNode"] as? String ?? ""
        value.allowLAN = json["exitNodeAllowLanAccess"] as? Bool ?? false
        try value.save()
    }

    static func load() -> TailnetSettings {
        guard let file = ConfigStore.sharedFileURL(name: "mesh.json"),
              let data = try? Data(contentsOf: file),
              let settings = try? JSONDecoder().decode([String: Self].self, from: data) else { return Self() }
        return settings["tailscale"] ?? Self()
    }

    func save() throws {
        if !controlURL.isEmpty {
            guard let url = URL(string: controlURL),
                  ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                  url.host?.isEmpty == false, url.user == nil, url.password == nil else {
                throw ConcordClientError.transport("控制服务器必须是有效的 HTTP/HTTPS 地址")
            }
        }
        guard dialerProxy != "TAILSCALE" else {
            throw ConcordClientError.transport("Tailnet 不能以自身作为拨号代理")
        }
        guard let file = ConfigStore.sharedFileURL(name: "mesh.json") else {
            throw ConcordClientError.transport("无法访问共享容器")
        }
        try JSONEncoder().encode(["tailscale": self]).write(to: file, options: .atomic)
    }
}
