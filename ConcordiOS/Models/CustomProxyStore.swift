import Foundation
import Combine

// MARK: - Custom proxies + filter overrides (FlClash: Tools ->
// 进阶配置 -> 代理 / 过滤器)
// FlClash keeps custom proxies and per-group filters in its own
// database and merges them into the config it builds. Concord's
// config.apply overlay does NOT carry proxies (the profile owns
// them — see PacketTunnelProvider's header comment), so on iOS the
// equivalent is: store the proxies here (App Group
// custom-proxies.json), and bake them into the active profile's
// YAML under `proxies:` — between `# concord-ios 自定义代理 开始`
// and `# concord-ios 自定义代理 结束` markers, so they can be
// removed and re-inserted cleanly. ProfileStore re-applies them
// after every subscription update of the active profile, so a
// subscription refresh never loses them. The same marker trick
// applies per-group `filter:` overrides (filter-overrides.json).

struct CustomProxy: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var type: String
    var server: String
    var port: Int
    var password: String
    /// Username (v0.2.188, G25): socks5 / http read `username`
    /// (core parse.rs); openvpn keeps its own `ovpnUsername`
    /// (a different field — do not confuse the two).
    var username: String = ""
    /// Hysteria2 port list / range (v0.2.188, G24): a string
    /// like "20000-30000" or "8080,8081" (core `ports: String`).
    /// When set, `port` may be 0 — the core errors only when
    /// BOTH port and ports are empty.
    var ports: String = ""
    var uuid: String
    var cipher: String
    var tls: Bool
    var sni: String
    var network: String
    var udp: Bool
    // OpenVPN (v0.2.151, core crates/config/src/proxy/openvpn.rs):
    // `cipher` above is reused for the OpenVPN cipher (empty =
    // core default AES-128-GCM) and `password` for auth-user-pass.
    // All fields below carry declaration defaults, so the
    // synthesized Codable decoder tolerates files saved before
    // they existed. `peer-info` / `ip-stack` are NOT exposed in
    // the form (reachable via raw definitions, kept verbatim).
    var ovpnProto: String = "udp"
    var ovpnCa: String = ""
    var ovpnCert: String = ""
    var ovpnKey: String = ""
    var ovpnTlsAuth: String = ""
    var ovpnTlsCrypt: String = ""
    var ovpnTlsCryptV2: String = ""
    var ovpnKeyDirection: String = ""
    var ovpnUsername: String = ""
    var ovpnDataCiphers: String = ""
    var ovpnDataCiphersFallback: String = ""
    var ovpnAuth: String = ""
    var ovpnCompLzo: Bool = false
    var ovpnPing: Int = 0
    var ovpnPingRestart: Int = 0
    var ovpnTranWindow: Int = 0
    var ovpnHandshakeTimeout: Int = 0
    var ovpnMtu: Int = 0
    var ovpnRemoteDnsResolve: Bool = false
    var ovpnDns: String = ""

    // MARK: - v0.2.189 (G27/G28): node-form expansion to the
    // core's parseable types (pin 0a3bd24,
    // crates/config/src/proxy/parse.rs + parse/tls.rs + parse/ss.rs).
    // Every field carries a declaration default so the synthesized
    // Codable decoder tolerates files saved before it existed.
    // `ports` (above) is reused by mieru as `port-range:` — the
    // same "port list/range string", a different YAML key per type.

    /// Node-level dialer (G26, CommonOpts.dialer_proxy): a
    /// proxy/group name (or DIRECT) this node dials through.
    var dialerProxy: String = ""
    /// CommonOpts: TCP fast open / MPTCP.
    var tfo: Bool = false
    var mptcp: Bool = false
    /// CommonOpts: outgoing interface name.
    var interfaceName: String = ""
    /// CommonOpts: routing mark (nil = unset).
    var routingMark: Int? = nil
    /// CommonOpts: ip-version ("ipv4"/"ipv6"/"ipv4-prefer"/
    /// "ipv6-prefer", empty = core default).
    var ipVersion: String = ""
    /// vmess only: alterId (core reads the key `alterid`,
    /// case-insensitively — lenient.rs lowercases keys — so the
    /// mihomo spelling `alterId` parses; default 0).
    var alterId: Int? = nil
    /// vless only: flow / encryption (default "none").
    var flow: String = ""
    var encryption: String = ""
    /// tuic only: token (authenticates with a token OR with
    /// uuid + password — core parse_tuic quarantines a node
    /// that has neither).
    var token: String = ""
    /// hysteria2 only: obfs type ("salamander") + password, up/down
    /// as human bandwidth strings ("10 Mbps"), hop interval as a
    /// STRING ("30s") — do NOT share with hysteria v1's Int
    /// hop interval (different types in the core).
    var hyObfs: String = ""
    var hyObfsPassword: String = ""
    var hyUp: String = ""
    var hyDown: String = ""
    var hyHopInterval: String = ""
    /// hysteria v1 only: up/down are REQUIRED strings
    /// (parse_hysteria req_string), auth/auth-str/obfs/
    /// obfs-protocol/protocol strings, hop interval in SECONDS.
    var hysteriaUp: String = ""
    var hysteriaDown: String = ""
    var hysteriaAuth: String = ""
    var hysteriaAuthStr: String = ""
    var hysteriaObfs: String = ""
    var hysteriaObfsProtocol: String = ""
    var hysteriaProtocol: String = ""
    var hysteriaHopInterval: Int? = nil
    /// ss only: plugin name + plugin-opts {mode, host, path, tls}.
    /// obfs mode must be "tls"/"http" (core parse/ss.rs errors
    /// otherwise); host defaults to bing.com in the core.
    var plugin: String = ""
    var pluginMode: String = ""
    var pluginHost: String = ""
    var pluginPath: String = ""
    var pluginTls: Bool = false
    /// ss only: udp-over-tcp + client fingerprint.
    var udpOverTcp: Bool = false
    var ssClientFingerprint: String = ""
    /// socks5/http only: TLS toggle. NOTE (core parse.rs):
    /// http reads `sni` via plain_tls, but socks5 FORCES
    /// server_name empty — so socks5 has NO sni field; the
    /// shared `sni` property below is reused for http only.
    var tlsEnabled: Bool = false
    /// TLS types + socks5/http: skip-cert-verify.
    var skipCertVerify: Bool = false
    /// http only: headers as "Key: value" lines.
    var httpHeaders: String = ""
    /// TLS types: alpn list, utls fingerprint, client
    /// fingerprint, certificate / private key (PEM), name-cert-
    /// verify (a STRING in the core: "true"/"false" or a name),
    /// reality-opts {public-key, short-id,
    /// support-x25519mlkem768}. `alpn` is also reused by
    /// shadowquic; `clientFingerprint` is the TlsOpts field
    /// (ss uses `ssClientFingerprint` above — a different key).
    var alpn: [String] = []
    var fingerprint: String = ""
    var clientFingerprint: String = ""
    var certificate: String = ""
    var privateKey: String = ""
    var nameCertVerify: String = ""
    var realityPublicKey: String = ""
    var realityShortId: String = ""
    var realityMlkem: Bool = false
    /// Transport sub-options (vmess/vless/trojan, per network):
    /// ws-opts {path, headers:{Host}, max-early-data,
    /// early-data-header-name}, grpc-opts {grpc-service-name},
    /// h2-opts {host[], path}, http-opts {method, path[]},
    /// xhttp-opts {path, host}. NOTE: top-level `ws-path` /
    /// `ws-headers` are IGNORED by the core (parse.rs: "it was
    /// removed; write ws-opts.path") — always emit the nested
    /// blocks. List fields are comma-separated in the form.
    var wsPath: String = ""
    var wsHost: String = ""
    var wsMaxEarlyData: Int? = nil
    var wsEarlyDataHeaderName: String = ""
    var httpMethod: String = ""
    var httpPath: [String] = []
    var h2Host: [String] = []
    var h2Path: String = ""
    var grpcServiceName: String = ""
    var xhttpPath: String = ""
    var xhttpHost: String = ""
    /// ssr only: protocol/obfs are REQUIRED (req_string).
    var ssrProtocol: String = ""
    var ssrObfs: String = ""
    var ssrProtocolParam: String = ""
    var ssrObfsParam: String = ""
    /// snell only: psk REQUIRED; version (nil = core default);
    /// obfs-opts {mode, host} (mode "shadow-tls"/"jls" take
    /// nested opts the form does not edit — raw track only).
    var snellPsk: String = ""
    var snellVersion: Int? = nil
    var snellReuse: Bool = false
    var snellObfsMode: String = ""
    var snellObfsHost: String = ""
    /// mieru only: transport/username/password REQUIRED;
    /// `ports` above is reused as `port-range:`.
    var mieruTransport: String = ""
    var mieruMultiplexing: String = ""
    var mieruHandshakeMode: String = ""
    var mieruTrafficPattern: String = ""
    /// ssh only: username REQUIRED; host-key(-algorithms) lists.
    var sshPrivateKey: String = ""
    var sshPrivateKeyPassphrase: String = ""
    var sshHostKey: [String] = []
    var sshHostKeyAlgorithms: [String] = []
    /// wireguard only: private-key REQUIRED; server/port/
    /// public-key/pre-shared-key/allowed-ips form the single-peer
    /// case (peers/amnezia/ip-stack are raw track only).
    var wgPrivateKey: String = ""
    var wgPublicKey: String = ""
    var wgPreSharedKey: String = ""
    var wgIp: String = ""
    var wgIpv6: String = ""
    var wgAllowedIps: [String] = []
    var wgMtu: Int? = nil
    var wgDns: [String] = []
    var wgPersistentKeepalive: Int? = nil
    var wgRefreshServerIpInterval: Int? = nil
    var wgRemoteDnsResolve: Bool = false
    /// shadowquic/tuic: congestion-controller (shared key).
    /// shadowquic reuses `sni` + `alpn` above; its own fields:
    var congestionController: String = ""
    var sqQuicVersions: [String] = []
    var sqUp: String = ""
    var sqDown: String = ""
    var sqUdpOverStream: Bool = false
    /// tuic only: ip (bind IP for the QUIC socket).
    var tuicIp: String = ""
    /// anytls only: client-metadata string + disable-reuse.
    /// (password + sni are reused from above.)
    var anytlsClientMetadata: String = ""
    var anytlsDisableReuse: Bool = false

    init(id: String = UUID().uuidString, name: String = "", type: String = "ss",
         server: String = "", port: Int = 0, password: String = "",
         username: String = "", ports: String = "",
         uuid: String = "", cipher: String = "", tls: Bool = false,
         sni: String = "", network: String = "", udp: Bool = false,
         ovpnProto: String = "udp", ovpnCa: String = "", ovpnCert: String = "",
         ovpnKey: String = "", ovpnTlsAuth: String = "", ovpnTlsCrypt: String = "",
         ovpnTlsCryptV2: String = "", ovpnKeyDirection: String = "",
         ovpnUsername: String = "", ovpnDataCiphers: String = "",
         ovpnDataCiphersFallback: String = "", ovpnAuth: String = "",
         ovpnCompLzo: Bool = false, ovpnPing: Int = 0, ovpnPingRestart: Int = 0,
         ovpnTranWindow: Int = 0, ovpnHandshakeTimeout: Int = 0, ovpnMtu: Int = 0,
         ovpnRemoteDnsResolve: Bool = false, ovpnDns: String = "",
         dialerProxy: String = "", tfo: Bool = false, mptcp: Bool = false,
         interfaceName: String = "", routingMark: Int? = nil, ipVersion: String = "",
         alterId: Int? = nil, flow: String = "", encryption: String = "",
         token: String = "", hyObfs: String = "", hyObfsPassword: String = "",
         hyUp: String = "", hyDown: String = "", hyHopInterval: String = "",
         hysteriaUp: String = "", hysteriaDown: String = "", hysteriaAuth: String = "",
         hysteriaAuthStr: String = "", hysteriaObfs: String = "",
         hysteriaObfsProtocol: String = "", hysteriaProtocol: String = "",
         hysteriaHopInterval: Int? = nil, plugin: String = "", pluginMode: String = "",
         pluginHost: String = "", pluginPath: String = "", pluginTls: Bool = false,
         udpOverTcp: Bool = false, ssClientFingerprint: String = "",
         tlsEnabled: Bool = false, skipCertVerify: Bool = false,
         httpHeaders: String = "", alpn: [String] = [], fingerprint: String = "",
         clientFingerprint: String = "", certificate: String = "",
         privateKey: String = "", nameCertVerify: String = "",
         realityPublicKey: String = "", realityShortId: String = "",
         realityMlkem: Bool = false, wsPath: String = "", wsHost: String = "",
         wsMaxEarlyData: Int? = nil, wsEarlyDataHeaderName: String = "",
         httpMethod: String = "", httpPath: [String] = [], h2Host: [String] = [],
         h2Path: String = "", grpcServiceName: String = "", xhttpPath: String = "",
         xhttpHost: String = "", ssrProtocol: String = "", ssrObfs: String = "",
         ssrProtocolParam: String = "", ssrObfsParam: String = "",
         snellPsk: String = "", snellVersion: Int? = nil, snellReuse: Bool = false,
         snellObfsMode: String = "", snellObfsHost: String = "",
         mieruTransport: String = "", mieruMultiplexing: String = "",
         mieruHandshakeMode: String = "", mieruTrafficPattern: String = "",
         sshPrivateKey: String = "", sshPrivateKeyPassphrase: String = "",
         sshHostKey: [String] = [], sshHostKeyAlgorithms: [String] = [],
         wgPrivateKey: String = "", wgPublicKey: String = "",
         wgPreSharedKey: String = "", wgIp: String = "", wgIpv6: String = "",
         wgAllowedIps: [String] = [], wgMtu: Int? = nil, wgDns: [String] = [],
         wgPersistentKeepalive: Int? = nil, wgRefreshServerIpInterval: Int? = nil,
         wgRemoteDnsResolve: Bool = false, congestionController: String = "",
         sqQuicVersions: [String] = [], sqUp: String = "", sqDown: String = "",
         sqUdpOverStream: Bool = false, tuicIp: String = "",
         anytlsClientMetadata: String = "", anytlsDisableReuse: Bool = false) {
        self.id = id
        self.name = name
        self.type = type
        self.server = server
        self.port = port
        self.password = password
        self.username = username
        self.ports = ports
        self.uuid = uuid
        self.cipher = cipher
        self.tls = tls
        self.sni = sni
        self.network = network
        self.udp = udp
        self.ovpnProto = ovpnProto
        self.ovpnCa = ovpnCa
        self.ovpnCert = ovpnCert
        self.ovpnKey = ovpnKey
        self.ovpnTlsAuth = ovpnTlsAuth
        self.ovpnTlsCrypt = ovpnTlsCrypt
        self.ovpnTlsCryptV2 = ovpnTlsCryptV2
        self.ovpnKeyDirection = ovpnKeyDirection
        self.ovpnUsername = ovpnUsername
        self.ovpnDataCiphers = ovpnDataCiphers
        self.ovpnDataCiphersFallback = ovpnDataCiphersFallback
        self.ovpnAuth = ovpnAuth
        self.ovpnCompLzo = ovpnCompLzo
        self.ovpnPing = ovpnPing
        self.ovpnPingRestart = ovpnPingRestart
        self.ovpnTranWindow = ovpnTranWindow
        self.ovpnHandshakeTimeout = ovpnHandshakeTimeout
        self.ovpnMtu = ovpnMtu
        self.ovpnRemoteDnsResolve = ovpnRemoteDnsResolve
        self.ovpnDns = ovpnDns
        self.dialerProxy = dialerProxy
        self.tfo = tfo
        self.mptcp = mptcp
        self.interfaceName = interfaceName
        self.routingMark = routingMark
        self.ipVersion = ipVersion
        self.alterId = alterId
        self.flow = flow
        self.encryption = encryption
        self.token = token
        self.hyObfs = hyObfs
        self.hyObfsPassword = hyObfsPassword
        self.hyUp = hyUp
        self.hyDown = hyDown
        self.hyHopInterval = hyHopInterval
        self.hysteriaUp = hysteriaUp
        self.hysteriaDown = hysteriaDown
        self.hysteriaAuth = hysteriaAuth
        self.hysteriaAuthStr = hysteriaAuthStr
        self.hysteriaObfs = hysteriaObfs
        self.hysteriaObfsProtocol = hysteriaObfsProtocol
        self.hysteriaProtocol = hysteriaProtocol
        self.hysteriaHopInterval = hysteriaHopInterval
        self.plugin = plugin
        self.pluginMode = pluginMode
        self.pluginHost = pluginHost
        self.pluginPath = pluginPath
        self.pluginTls = pluginTls
        self.udpOverTcp = udpOverTcp
        self.ssClientFingerprint = ssClientFingerprint
        self.tlsEnabled = tlsEnabled
        self.skipCertVerify = skipCertVerify
        self.httpHeaders = httpHeaders
        self.alpn = alpn
        self.fingerprint = fingerprint
        self.clientFingerprint = clientFingerprint
        self.certificate = certificate
        self.privateKey = privateKey
        self.nameCertVerify = nameCertVerify
        self.realityPublicKey = realityPublicKey
        self.realityShortId = realityShortId
        self.realityMlkem = realityMlkem
        self.wsPath = wsPath
        self.wsHost = wsHost
        self.wsMaxEarlyData = wsMaxEarlyData
        self.wsEarlyDataHeaderName = wsEarlyDataHeaderName
        self.httpMethod = httpMethod
        self.httpPath = httpPath
        self.h2Host = h2Host
        self.h2Path = h2Path
        self.grpcServiceName = grpcServiceName
        self.xhttpPath = xhttpPath
        self.xhttpHost = xhttpHost
        self.ssrProtocol = ssrProtocol
        self.ssrObfs = ssrObfs
        self.ssrProtocolParam = ssrProtocolParam
        self.ssrObfsParam = ssrObfsParam
        self.snellPsk = snellPsk
        self.snellVersion = snellVersion
        self.snellReuse = snellReuse
        self.snellObfsMode = snellObfsMode
        self.snellObfsHost = snellObfsHost
        self.mieruTransport = mieruTransport
        self.mieruMultiplexing = mieruMultiplexing
        self.mieruHandshakeMode = mieruHandshakeMode
        self.mieruTrafficPattern = mieruTrafficPattern
        self.sshPrivateKey = sshPrivateKey
        self.sshPrivateKeyPassphrase = sshPrivateKeyPassphrase
        self.sshHostKey = sshHostKey
        self.sshHostKeyAlgorithms = sshHostKeyAlgorithms
        self.wgPrivateKey = wgPrivateKey
        self.wgPublicKey = wgPublicKey
        self.wgPreSharedKey = wgPreSharedKey
        self.wgIp = wgIp
        self.wgIpv6 = wgIpv6
        self.wgAllowedIps = wgAllowedIps
        self.wgMtu = wgMtu
        self.wgDns = wgDns
        self.wgPersistentKeepalive = wgPersistentKeepalive
        self.wgRefreshServerIpInterval = wgRefreshServerIpInterval
        self.wgRemoteDnsResolve = wgRemoteDnsResolve
        self.congestionController = congestionController
        self.sqQuicVersions = sqQuicVersions
        self.sqUp = sqUp
        self.sqDown = sqDown
        self.sqUdpOverStream = sqUdpOverStream
        self.tuicIp = tuicIp
        self.anytlsClientMetadata = anytlsClientMetadata
        self.anytlsDisableReuse = anytlsDisableReuse
    }

    static let types = ["ss", "vmess", "vless", "trojan", "socks5", "http", "hysteria2", "tuic", "openvpn",
                        "wireguard", "hysteria", "ssr", "snell", "mieru", "ssh", "shadowquic", "anytls", "direct", "reject"]

    /// Returns a copy retargeted at `newType`: common fields
    /// (name/server/port, dialer-proxy + CommonOpts, udp) are
    /// kept; type-specific fields that the new type does not
    /// read are cleared so a stale value can never leak into a
    /// different protocol's YAML (G29). Per-type defaults are
    /// filled in (vmess cipher=auto, alterId=0; mieru
    /// transport=TCP). OpenVPN's 21 ovpn* fields are cleared
    /// when leaving openvpn.
    func withType(_ newType: String) -> CustomProxy {
        var out = CustomProxy(
            id: id, name: name, type: newType, server: server, port: port,
            udp: udp, dialerProxy: dialerProxy, tfo: tfo, mptcp: mptcp,
            interfaceName: interfaceName, routingMark: routingMark,
            ipVersion: ipVersion)
        // Fields kept only when the new type reads them.
        switch newType {
        case "ss":
            out.password = password; out.cipher = cipher
            out.plugin = plugin; out.pluginMode = pluginMode
            out.pluginHost = pluginHost; out.pluginPath = pluginPath
            out.pluginTls = pluginTls; out.udpOverTcp = udpOverTcp
            out.ssClientFingerprint = ssClientFingerprint
        case "vmess":
            out.uuid = uuid
            out.cipher = cipher.isEmpty ? "auto" : cipher
            out.alterId = alterId ?? 0
            out.tls = tls; out.sni = sni; out.network = network
            out.alpn = alpn; out.skipCertVerify = skipCertVerify
            out.fingerprint = fingerprint; out.clientFingerprint = clientFingerprint
            out.certificate = certificate; out.privateKey = privateKey
            out.nameCertVerify = nameCertVerify
            out.realityPublicKey = realityPublicKey; out.realityShortId = realityShortId
            out.realityMlkem = realityMlkem
            out.wsPath = wsPath; out.wsHost = wsHost; out.wsMaxEarlyData = wsMaxEarlyData
            out.wsEarlyDataHeaderName = wsEarlyDataHeaderName
            out.httpMethod = httpMethod; out.httpPath = httpPath
            out.h2Host = h2Host; out.h2Path = h2Path
            out.grpcServiceName = grpcServiceName
            out.xhttpPath = xhttpPath; out.xhttpHost = xhttpHost
        case "vless":
            out.uuid = uuid
            out.flow = flow; out.encryption = encryption
            out.tls = tls; out.sni = sni; out.network = network
            out.alpn = alpn; out.skipCertVerify = skipCertVerify
            out.fingerprint = fingerprint; out.clientFingerprint = clientFingerprint
            out.certificate = certificate; out.privateKey = privateKey
            out.nameCertVerify = nameCertVerify
            out.realityPublicKey = realityPublicKey; out.realityShortId = realityShortId
            out.realityMlkem = realityMlkem
            out.wsPath = wsPath; out.wsHost = wsHost; out.wsMaxEarlyData = wsMaxEarlyData
            out.wsEarlyDataHeaderName = wsEarlyDataHeaderName
            out.httpMethod = httpMethod; out.httpPath = httpPath
            out.h2Host = h2Host; out.h2Path = h2Path
            out.grpcServiceName = grpcServiceName
            out.xhttpPath = xhttpPath; out.xhttpHost = xhttpHost
        case "trojan":
            out.password = password; out.sni = sni; out.network = network
            out.alpn = alpn; out.skipCertVerify = skipCertVerify
            out.fingerprint = fingerprint; out.clientFingerprint = clientFingerprint
            out.certificate = certificate; out.privateKey = privateKey
            out.nameCertVerify = nameCertVerify
            out.realityPublicKey = realityPublicKey; out.realityShortId = realityShortId
            out.realityMlkem = realityMlkem
            out.wsPath = wsPath; out.wsHost = wsHost; out.wsMaxEarlyData = wsMaxEarlyData
            out.wsEarlyDataHeaderName = wsEarlyDataHeaderName
            out.grpcServiceName = grpcServiceName
            out.xhttpPath = xhttpPath; out.xhttpHost = xhttpHost
        case "socks5":
            out.username = username; out.password = password
            out.tlsEnabled = tlsEnabled; out.skipCertVerify = skipCertVerify
            out.fingerprint = fingerprint; out.certificate = certificate
            out.privateKey = privateKey; out.nameCertVerify = nameCertVerify
        case "http":
            out.username = username; out.password = password
            out.tlsEnabled = tlsEnabled; out.sni = sni; out.skipCertVerify = skipCertVerify
            out.fingerprint = fingerprint; out.certificate = certificate
            out.privateKey = privateKey; out.nameCertVerify = nameCertVerify
            out.httpHeaders = httpHeaders
        case "hysteria2":
            out.password = password; out.sni = sni; out.ports = ports
            out.hyObfs = hyObfs; out.hyObfsPassword = hyObfsPassword
            out.hyUp = hyUp; out.hyDown = hyDown; out.hyHopInterval = hyHopInterval
            out.alpn = alpn; out.skipCertVerify = skipCertVerify
            out.fingerprint = fingerprint; out.clientFingerprint = clientFingerprint
            out.certificate = certificate; out.privateKey = privateKey
            out.nameCertVerify = nameCertVerify
        case "tuic":
            out.token = token; out.uuid = uuid; out.password = password
            out.sni = sni; out.tuicIp = tuicIp
            out.congestionController = congestionController
            out.alpn = alpn; out.skipCertVerify = skipCertVerify
            out.fingerprint = fingerprint; out.clientFingerprint = clientFingerprint
            out.certificate = certificate; out.privateKey = privateKey
            out.nameCertVerify = nameCertVerify
        case "openvpn":
            out.password = password; out.cipher = cipher
            out.ovpnProto = ovpnProto; out.ovpnCa = ovpnCa; out.ovpnCert = ovpnCert
            out.ovpnKey = ovpnKey; out.ovpnTlsAuth = ovpnTlsAuth
            out.ovpnTlsCrypt = ovpnTlsCrypt; out.ovpnTlsCryptV2 = ovpnTlsCryptV2
            out.ovpnKeyDirection = ovpnKeyDirection; out.ovpnUsername = ovpnUsername
            out.ovpnDataCiphers = ovpnDataCiphers
            out.ovpnDataCiphersFallback = ovpnDataCiphersFallback
            out.ovpnAuth = ovpnAuth; out.ovpnCompLzo = ovpnCompLzo
            out.ovpnPing = ovpnPing; out.ovpnPingRestart = ovpnPingRestart
            out.ovpnTranWindow = ovpnTranWindow; out.ovpnHandshakeTimeout = ovpnHandshakeTimeout
            out.ovpnMtu = ovpnMtu; out.ovpnRemoteDnsResolve = ovpnRemoteDnsResolve
            out.ovpnDns = ovpnDns
        case "wireguard":
            out.server = server; out.port = port
            out.wgPrivateKey = wgPrivateKey; out.wgPublicKey = wgPublicKey
            out.wgPreSharedKey = wgPreSharedKey; out.wgIp = wgIp; out.wgIpv6 = wgIpv6
            out.wgAllowedIps = wgAllowedIps; out.wgMtu = wgMtu; out.wgDns = wgDns
            out.wgPersistentKeepalive = wgPersistentKeepalive
            out.wgRefreshServerIpInterval = wgRefreshServerIpInterval
            out.wgRemoteDnsResolve = wgRemoteDnsResolve
        case "hysteria":
            out.ports = ports
            out.hysteriaUp = hysteriaUp; out.hysteriaDown = hysteriaDown
            out.hysteriaAuth = hysteriaAuth; out.hysteriaAuthStr = hysteriaAuthStr
            out.hysteriaObfs = hysteriaObfs; out.hysteriaObfsProtocol = hysteriaObfsProtocol
            out.hysteriaProtocol = hysteriaProtocol
            out.hysteriaHopInterval = hysteriaHopInterval
            out.sni = sni; out.alpn = alpn; out.skipCertVerify = skipCertVerify
            out.fingerprint = fingerprint; out.clientFingerprint = clientFingerprint
            out.certificate = certificate; out.privateKey = privateKey
            out.nameCertVerify = nameCertVerify
        case "ssr":
            out.password = password; out.cipher = cipher
            out.ssrProtocol = ssrProtocol; out.ssrObfs = ssrObfs
            out.ssrProtocolParam = ssrProtocolParam; out.ssrObfsParam = ssrObfsParam
        case "snell":
            out.snellPsk = snellPsk; out.snellVersion = snellVersion
            out.snellReuse = snellReuse; out.snellObfsMode = snellObfsMode
            out.snellObfsHost = snellObfsHost
            out.clientFingerprint = clientFingerprint
        case "mieru":
            out.username = username; out.password = password; out.ports = ports
            out.mieruTransport = mieruTransport.isEmpty ? "TCP" : mieruTransport
            out.mieruMultiplexing = mieruMultiplexing
            out.mieruHandshakeMode = mieruHandshakeMode
            out.mieruTrafficPattern = mieruTrafficPattern
        case "ssh":
            out.username = username; out.password = password
            out.sshPrivateKey = sshPrivateKey
            out.sshPrivateKeyPassphrase = sshPrivateKeyPassphrase
            out.sshHostKey = sshHostKey; out.sshHostKeyAlgorithms = sshHostKeyAlgorithms
        case "shadowquic":
            out.username = username; out.password = password
            out.sni = sni; out.alpn = alpn
            out.congestionController = congestionController
            out.sqQuicVersions = sqQuicVersions; out.sqUp = sqUp; out.sqDown = sqDown
            out.sqUdpOverStream = sqUdpOverStream
        case "anytls":
            out.password = password; out.sni = sni
            out.anytlsClientMetadata = anytlsClientMetadata
            out.anytlsDisableReuse = anytlsDisableReuse
            out.alpn = alpn; out.skipCertVerify = skipCertVerify
            out.fingerprint = fingerprint; out.clientFingerprint = clientFingerprint
            out.certificate = certificate; out.privateKey = privateKey
            out.nameCertVerify = nameCertVerify
        case "direct", "reject":
            break
        default:
            break
        }
        return out
    }

    /// Per-type required fields, mirroring the core's
    /// req_string / quarantine gates (parse.rs). The form's
    /// save gate uses this (G29); upstream's requiredKeys only
    /// drives "必填" hints, so the messages name the missing
    /// field instead of blocking silently. Returns the first
    /// missing field's display name, or nil when complete.
    /// `port` is required for every type except direct/reject
    /// and wireguard (peers may carry their own port — but the
    /// form's single-peer shape always needs one, so wireguard
    /// still requires it here) and hysteria/hysteria2/mieru
    /// (port OR ports/port-range suffices).
    func missingRequiredField() -> String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "名称" }
        switch type {
        case "direct", "reject":
            return nil
        case "ss":
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
            if password.isEmpty { return "密码" }
            if cipher.isEmpty { return "加密方式" }
        case "vmess":
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
            if uuid.isEmpty { return "UUID" }
            if cipher.isEmpty { return "加密方式" }
        case "vless":
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
            if uuid.isEmpty { return "UUID" }
        case "trojan", "anytls":
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
            if password.isEmpty { return "密码" }
        case "socks5", "http", "shadowquic":
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
        case "hysteria2":
            if server.isEmpty { return "服务器" }
            if port <= 0 && ports.isEmpty { return "端口或端口范围" }
            if password.isEmpty { return "密码" }
        case "tuic":
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
            if token.isEmpty && (uuid.isEmpty || password.isEmpty) { return "Token 或 UUID+密码" }
        case "openvpn":
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
            if ovpnCa.isEmpty { return "CA 证书" }
            if (ovpnCert.isEmpty || ovpnKey.isEmpty) && ovpnUsername.isEmpty { return "证书+密钥或用户名" }
        case "wireguard":
            if wgPrivateKey.isEmpty { return "私钥" }
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
        case "hysteria":
            if server.isEmpty { return "服务器" }
            if port <= 0 && ports.isEmpty { return "端口或端口范围" }
            if hysteriaUp.isEmpty { return "上行带宽" }
            if hysteriaDown.isEmpty { return "下行带宽" }
        case "ssr":
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
            if password.isEmpty { return "密码" }
            if cipher.isEmpty { return "加密方式" }
            if ssrObfs.isEmpty { return "混淆" }
            if ssrProtocol.isEmpty { return "协议" }
        case "snell":
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
            if snellPsk.isEmpty { return "PSK" }
        case "mieru":
            if server.isEmpty { return "服务器" }
            if port <= 0 && ports.isEmpty { return "端口或端口范围" }
            if mieruTransport.isEmpty { return "传输协议" }
            if username.isEmpty { return "用户名" }
            if password.isEmpty { return "密码" }
        case "ssh":
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
            if username.isEmpty { return "用户名" }
        default:
            if server.isEmpty { return "服务器" }
            if port <= 0 { return "端口" }
        }
        return nil
    }

    /// OpenVPN ciphers the core accepts (openvpn.rs
    /// OPENVPN_CIPHERS). Empty = core default AES-128-GCM.
    static let openvpnCiphers = ["AES-128-GCM", "AES-192-GCM", "AES-256-GCM",
                                  "AES-128-CBC", "AES-192-CBC", "AES-256-CBC",
                                  "CHACHA20-POLY1305"]
    /// OpenVPN auth digests the core accepts (OPENVPN_AUTHS).
    /// Empty = core default SHA256.
    static let openvpnAuths = ["MD5", "SHA1", "SHA256", "SHA384", "SHA512"]

    /// The YAML mapping for this proxy, as it appears under
    /// `proxies:` in the profile (2-space indent, list item).
    func yamlLines() -> [String] {
        var lines: [String] = ["  - name: \(Self.quote(name))", "    type: \(type)"]
        // direct/reject carry no server/port in the core.
        if type != "direct" && type != "reject" {
            if !server.isEmpty { lines.append("    server: \(Self.quote(server))") }
            if port > 0 { lines.append("    port: \(port)") }
        }
        switch type {
        case "ss":
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            if !cipher.isEmpty { lines.append("    cipher: \(Self.quote(cipher))") }
            if !plugin.isEmpty {
                lines.append("    plugin: \(Self.quote(plugin))")
                if !pluginMode.isEmpty || !pluginHost.isEmpty || !pluginPath.isEmpty || pluginTls {
                    lines.append("    plugin-opts:")
                    if !pluginMode.isEmpty { lines.append("      mode: \(Self.quote(pluginMode))") }
                    if !pluginHost.isEmpty { lines.append("      host: \(Self.quote(pluginHost))") }
                    if !pluginPath.isEmpty { lines.append("      path: \(Self.quote(pluginPath))") }
                    if pluginTls { lines.append("      tls: true") }
                }
            }
            if udpOverTcp { lines.append("    udp-over-tcp: true") }
            if !ssClientFingerprint.isEmpty { lines.append("    client-fingerprint: \(Self.quote(ssClientFingerprint))") }
        case "vmess":
            if !uuid.isEmpty { lines.append("    uuid: \(Self.quote(uuid))") }
            if let alterId { lines.append("    alterId: \(alterId)") }
            if !cipher.isEmpty { lines.append("    cipher: \(Self.quote(cipher))") }
            if tls { lines.append("    tls: true") }
            if !sni.isEmpty { lines.append("    servername: \(Self.quote(sni))") }
            if !network.isEmpty { lines.append("    network: \(network)") }
            lines.append(contentsOf: transportLines())
            lines.append(contentsOf: tlsOptionLines())
        case "vless":
            if !uuid.isEmpty { lines.append("    uuid: \(Self.quote(uuid))") }
            if !flow.isEmpty { lines.append("    flow: \(Self.quote(flow))") }
            if !encryption.isEmpty { lines.append("    encryption: \(Self.quote(encryption))") }
            if tls { lines.append("    tls: true") }
            if !sni.isEmpty { lines.append("    servername: \(Self.quote(sni))") }
            if !network.isEmpty { lines.append("    network: \(network)") }
            lines.append(contentsOf: transportLines())
            lines.append(contentsOf: tlsOptionLines())
        case "trojan":
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            if !sni.isEmpty { lines.append("    sni: \(Self.quote(sni))") }
            if !network.isEmpty { lines.append("    network: \(network)") }
            lines.append(contentsOf: transportLines())
            lines.append(contentsOf: tlsOptionLines())
        case "socks5":
            if !username.isEmpty { lines.append("    username: \(Self.quote(username))") }
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            if tlsEnabled { lines.append("    tls: true") }
            // NOTE: socks5 does NOT read `sni` (parse.rs forces
            // server_name empty) — no sni line here, unlike http.
            lines.append(contentsOf: tlsOptionLines(plain: true))
        case "http":
            if !username.isEmpty { lines.append("    username: \(Self.quote(username))") }
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            if tlsEnabled { lines.append("    tls: true") }
            if !sni.isEmpty { lines.append("    sni: \(Self.quote(sni))") }
            lines.append(contentsOf: tlsOptionLines(plain: true))
            lines.append(contentsOf: headersLines())
        case "hysteria2":
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            if !sni.isEmpty { lines.append("    sni: \(Self.quote(sni))") }
            // `ports:` is a string ("20000-30000" / "8080,8081");
            // when set, `port:` may be omitted (the `port > 0`
            // gate above already skips it) — the core accepts
            // ports alone.
            if !ports.isEmpty { lines.append("    ports: \(Self.quote(ports))") }
            if !hyObfs.isEmpty { lines.append("    obfs: \(Self.quote(hyObfs))") }
            if !hyObfsPassword.isEmpty { lines.append("    obfs-password: \(Self.quote(hyObfsPassword))") }
            if !hyUp.isEmpty { lines.append("    up: \(Self.quote(hyUp))") }
            if !hyDown.isEmpty { lines.append("    down: \(Self.quote(hyDown))") }
            if !hyHopInterval.isEmpty { lines.append("    hop-interval: \(Self.quote(hyHopInterval))") }
            lines.append(contentsOf: tlsOptionLines())
        case "tuic":
            // Token OR (uuid + password) — the core quarantines
            // a node that has neither.
            if !token.isEmpty { lines.append("    token: \(Self.quote(token))") }
            if !uuid.isEmpty { lines.append("    uuid: \(Self.quote(uuid))") }
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            if !sni.isEmpty { lines.append("    sni: \(Self.quote(sni))") }
            if !tuicIp.isEmpty { lines.append("    ip: \(Self.quote(tuicIp))") }
            if !congestionController.isEmpty { lines.append("    congestion-controller: \(Self.quote(congestionController))") }
            lines.append(contentsOf: tlsOptionLines())
        case "wireguard":
            if !wgPrivateKey.isEmpty { lines.append("    private-key: \(Self.quote(wgPrivateKey))") }
            if !wgPublicKey.isEmpty { lines.append("    public-key: \(Self.quote(wgPublicKey))") }
            if !wgPreSharedKey.isEmpty { lines.append("    pre-shared-key: \(Self.quote(wgPreSharedKey))") }
            if !wgIp.isEmpty { lines.append("    ip: \(Self.quote(wgIp))") }
            if !wgIpv6.isEmpty { lines.append("    ipv6: \(Self.quote(wgIpv6))") }
            lines.append(contentsOf: Self.listLines("allowed-ips", wgAllowedIps))
            if let wgMtu { lines.append("    mtu: \(wgMtu)") }
            lines.append(contentsOf: Self.listLines("dns", wgDns))
            if let wgPersistentKeepalive { lines.append("    persistent-keepalive: \(wgPersistentKeepalive)") }
            if let wgRefreshServerIpInterval { lines.append("    refresh-server-ip-interval: \(wgRefreshServerIpInterval)") }
            if wgRemoteDnsResolve { lines.append("    remote-dns-resolve: true") }
        case "hysteria":
            if !ports.isEmpty { lines.append("    ports: \(Self.quote(ports))") }
            if !hysteriaProtocol.isEmpty { lines.append("    protocol: \(Self.quote(hysteriaProtocol))") }
            if !hysteriaObfsProtocol.isEmpty { lines.append("    obfs-protocol: \(Self.quote(hysteriaObfsProtocol))") }
            if !hysteriaUp.isEmpty { lines.append("    up: \(Self.quote(hysteriaUp))") }
            if !hysteriaDown.isEmpty { lines.append("    down: \(Self.quote(hysteriaDown))") }
            if !hysteriaAuth.isEmpty { lines.append("    auth: \(Self.quote(hysteriaAuth))") }
            if !hysteriaAuthStr.isEmpty { lines.append("    auth-str: \(Self.quote(hysteriaAuthStr))") }
            if !hysteriaObfs.isEmpty { lines.append("    obfs: \(Self.quote(hysteriaObfs))") }
            if !sni.isEmpty { lines.append("    sni: \(Self.quote(sni))") }
            lines.append(contentsOf: tlsOptionLines())
        case "ssr":
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            if !cipher.isEmpty { lines.append("    cipher: \(Self.quote(cipher))") }
            if !ssrObfs.isEmpty { lines.append("    obfs: \(Self.quote(ssrObfs))") }
            if !ssrObfsParam.isEmpty { lines.append("    obfs-param: \(Self.quote(ssrObfsParam))") }
            if !ssrProtocol.isEmpty { lines.append("    protocol: \(Self.quote(ssrProtocol))") }
            if !ssrProtocolParam.isEmpty { lines.append("    protocol-param: \(Self.quote(ssrProtocolParam))") }
        case "snell":
            if !snellPsk.isEmpty { lines.append("    psk: \(Self.quote(snellPsk))") }
            if let snellVersion { lines.append("    version: \(snellVersion)") }
            if snellReuse { lines.append("    reuse: true") }
            if !clientFingerprint.isEmpty { lines.append("    client-fingerprint: \(Self.quote(clientFingerprint))") }
            if !snellObfsMode.isEmpty || !snellObfsHost.isEmpty {
                lines.append("    obfs-opts:")
                if !snellObfsMode.isEmpty { lines.append("      mode: \(Self.quote(snellObfsMode))") }
                if !snellObfsHost.isEmpty { lines.append("      host: \(Self.quote(snellObfsHost))") }
            }
        case "mieru":
            if !mieruTransport.isEmpty { lines.append("    transport: \(Self.quote(mieruTransport))") }
            if !username.isEmpty { lines.append("    username: \(Self.quote(username))") }
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            if !ports.isEmpty { lines.append("    port-range: \(Self.quote(ports))") }
            if !mieruMultiplexing.isEmpty { lines.append("    multiplexing: \(Self.quote(mieruMultiplexing))") }
            if !mieruHandshakeMode.isEmpty { lines.append("    handshake-mode: \(Self.quote(mieruHandshakeMode))") }
            if !mieruTrafficPattern.isEmpty { lines.append("    traffic-pattern: \(Self.quote(mieruTrafficPattern))") }
        case "ssh":
            if !username.isEmpty { lines.append("    username: \(Self.quote(username))") }
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            lines.append(contentsOf: Self.blockLines("private-key", value: sshPrivateKey))
            if !sshPrivateKeyPassphrase.isEmpty { lines.append("    private-key-passphrase: \(Self.quote(sshPrivateKeyPassphrase))") }
            lines.append(contentsOf: Self.listLines("host-key", sshHostKey))
            lines.append(contentsOf: Self.listLines("host-key-algorithms", sshHostKeyAlgorithms))
        case "shadowquic":
            if !username.isEmpty { lines.append("    username: \(Self.quote(username))") }
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            if !sni.isEmpty { lines.append("    sni: \(Self.quote(sni))") }
            lines.append(contentsOf: Self.listLines("alpn", alpn))
            lines.append(contentsOf: Self.listLines("quic-versions", sqQuicVersions))
            if sqUdpOverStream { lines.append("    udp-over-stream: true") }
            if !congestionController.isEmpty { lines.append("    congestion-controller: \(Self.quote(congestionController))") }
            if !sqUp.isEmpty { lines.append("    up: \(Self.quote(sqUp))") }
            if !sqDown.isEmpty { lines.append("    down: \(Self.quote(sqDown))") }
        case "anytls":
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            if !sni.isEmpty { lines.append("    sni: \(Self.quote(sni))") }
            if !anytlsClientMetadata.isEmpty { lines.append("    client-metadata: \(Self.quote(anytlsClientMetadata))") }
            if anytlsDisableReuse { lines.append("    disable-reuse: true") }
            lines.append(contentsOf: tlsOptionLines())
        case "openvpn":
            // Core crates/config/src/proxy/openvpn.rs: proto udp
            // (default) / tcp; `ca` is inline PEM and REQUIRED;
            // cert+key together, or a username (auth-user-pass),
            // is REQUIRED — both are checked by validate.proxies
            // before save, so a bad node never reaches the
            // profile silently. Only non-default values are
            // emitted (0 durations / mtu = core default).
            if ovpnProto.lowercased() == "tcp" { lines.append("    proto: tcp") }
            lines.append(contentsOf: Self.blockLines("ca", value: ovpnCa))
            lines.append(contentsOf: Self.blockLines("cert", value: ovpnCert))
            lines.append(contentsOf: Self.blockLines("key", value: ovpnKey))
            lines.append(contentsOf: Self.blockLines("tls-auth", value: ovpnTlsAuth))
            lines.append(contentsOf: Self.blockLines("tls-crypt", value: ovpnTlsCrypt))
            lines.append(contentsOf: Self.blockLines("tls-crypt-v2", value: ovpnTlsCryptV2))
            if ovpnKeyDirection == "0" || ovpnKeyDirection == "1" {
                lines.append("    key-direction: \(ovpnKeyDirection)")
            }
            if !ovpnUsername.isEmpty { lines.append("    username: \(Self.quote(ovpnUsername))") }
            if !password.isEmpty { lines.append("    password: \(Self.quote(password))") }
            if !cipher.isEmpty { lines.append("    cipher: \(cipher)") }
            let dataCiphers = Self.splitList(ovpnDataCiphers)
            if !dataCiphers.isEmpty {
                lines.append("    data-ciphers:")
                for item in dataCiphers { lines.append("      - \(Self.quote(item))") }
            }
            if !ovpnDataCiphersFallback.isEmpty { lines.append("    data-ciphers-fallback: \(Self.quote(ovpnDataCiphersFallback))") }
            if !ovpnAuth.isEmpty { lines.append("    auth: \(ovpnAuth)") }
            if ovpnCompLzo { lines.append("    comp-lzo: yes") }
            if ovpnPing > 0 { lines.append("    ping: \(ovpnPing)") }
            if ovpnPingRestart > 0 { lines.append("    ping-restart: \(ovpnPingRestart)") }
            if ovpnTranWindow > 0 { lines.append("    tran-window: \(ovpnTranWindow)") }
            if ovpnHandshakeTimeout > 0 { lines.append("    handshake-timeout: \(ovpnHandshakeTimeout)") }
            if ovpnMtu > 0 { lines.append("    mtu: \(ovpnMtu)") }
            if ovpnRemoteDnsResolve { lines.append("    remote-dns-resolve: true") }
            let dns = Self.splitCommaList(ovpnDns)
            if !dns.isEmpty {
                lines.append("    dns:")
                for item in dns { lines.append("      - \(Self.quote(item))") }
            }
        case "direct", "reject":
            break
        default:
            break
        }
        // CommonOpts (parse.rs common_opts) — every real proxy
        // type reads these; direct/reject do not.
        if type != "direct" && type != "reject" {
            lines.append(contentsOf: commonLines())
        }
        // An OpenVPN node always carries UDP (core warns when
        // `udp: false` is written), so it is always emitted.
        if udp || type == "openvpn" { lines.append("    udp: true") }
        return lines
    }

    /// CommonOpts lines (parse.rs common_opts): tfo / mptcp /
    /// interface-name / routing-mark / ip-version / dialer-proxy.
    func commonLines() -> [String] {
        var out: [String] = []
        if tfo { out.append("    tfo: true") }
        if mptcp { out.append("    mptcp: true") }
        if !interfaceName.isEmpty { out.append("    interface-name: \(Self.quote(interfaceName))") }
        if let routingMark { out.append("    routing-mark: \(routingMark)") }
        if !ipVersion.isEmpty { out.append("    ip-version: \(ipVersion)") }
        if !dialerProxy.isEmpty { out.append("    dialer-proxy: \(Self.quote(dialerProxy))") }
        return out
    }

    /// TlsOpts lines (parse/tls.rs tls_fields). `plain` is the
    /// socks5/http shape (plain_tls): no alpn, no
    /// client-fingerprint, no reality — the core IGNORES those
    /// keys there, so they are not emitted.
    func tlsOptionLines(plain: Bool = false) -> [String] {
        var out: [String] = []
        if !plain {
            out.append(contentsOf: Self.listLines("alpn", alpn))
        }
        if skipCertVerify { out.append("    skip-cert-verify: true") }
        if !fingerprint.isEmpty { out.append("    fingerprint: \(Self.quote(fingerprint))") }
        out.append(contentsOf: Self.blockLines("certificate", value: certificate))
        out.append(contentsOf: Self.blockLines("private-key", value: privateKey))
        if !nameCertVerify.isEmpty { out.append("    name-cert-verify: \(Self.quote(nameCertVerify))") }
        if !plain {
            if !clientFingerprint.isEmpty { out.append("    client-fingerprint: \(Self.quote(clientFingerprint))") }
            if !realityPublicKey.isEmpty {
                out.append("    reality-opts:")
                out.append("      public-key: \(Self.quote(realityPublicKey))")
                if !realityShortId.isEmpty { out.append("      short-id: \(Self.quote(realityShortId))") }
                if realityMlkem { out.append("      support-x25519mlkem768: true") }
            }
        }
        return out
    }

    /// Transport sub-option blocks (parse.rs transport): the
    /// block emitted depends on `network`. NOTE: top-level
    /// `ws-path` / `ws-headers` are IGNORED by the core ("it was
    /// removed; write ws-opts.path") — always the nested blocks.
    func transportLines() -> [String] {
        var out: [String] = []
        switch network.lowercased() {
        case "ws", "httpupgrade":
            if !wsPath.isEmpty || !wsHost.isEmpty || wsMaxEarlyData != nil || !wsEarlyDataHeaderName.isEmpty {
                out.append("    ws-opts:")
                if !wsPath.isEmpty { out.append("      path: \(Self.quote(wsPath))") }
                if !wsHost.isEmpty {
                    out.append("      headers:")
                    out.append("        Host: \(Self.quote(wsHost))")
                }
                if let wsMaxEarlyData { out.append("      max-early-data: \(wsMaxEarlyData)") }
                if !wsEarlyDataHeaderName.isEmpty { out.append("      early-data-header-name: \(Self.quote(wsEarlyDataHeaderName))") }
            }
        case "grpc":
            if !grpcServiceName.isEmpty {
                out.append("    grpc-opts:")
                out.append("      grpc-service-name: \(Self.quote(grpcServiceName))")
            }
        case "h2":
            if !h2Host.isEmpty || !h2Path.isEmpty {
                out.append("    h2-opts:")
                if !h2Host.isEmpty {
                    out.append("      host:")
                    for host in h2Host { out.append("        - \(Self.quote(host))") }
                }
                if !h2Path.isEmpty { out.append("      path: \(Self.quote(h2Path))") }
            }
        case "http":
            if !httpMethod.isEmpty || !httpPath.isEmpty {
                out.append("    http-opts:")
                if !httpMethod.isEmpty { out.append("      method: \(Self.quote(httpMethod))") }
                if !httpPath.isEmpty {
                    out.append("      path:")
                    for path in httpPath { out.append("        - \(Self.quote(path))") }
                }
            }
        case "xhttp":
            if !xhttpPath.isEmpty || !xhttpHost.isEmpty {
                out.append("    xhttp-opts:")
                if !xhttpPath.isEmpty { out.append("      path: \(Self.quote(xhttpPath))") }
                if !xhttpHost.isEmpty { out.append("      host: \(Self.quote(xhttpHost))") }
            }
        default:
            break
        }
        return out
    }

    /// http `headers:` map, from "Key: value" lines.
    func headersLines() -> [String] {
        let pairs = Self.parseHeaderLines(httpHeaders)
        guard !pairs.isEmpty else { return [] }
        var out = ["    headers:"]
        for (key, value) in pairs { out.append("      \(key): \(Self.quote(value))") }
        return out
    }

    /// Split "Key: value" lines into (key, value) pairs; lines
    /// without a colon are dropped.
    static func parseHeaderLines(_ text: String) -> [(String, String)] {
        text.components(separatedBy: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let colon = trimmed.firstIndex(of: ":") else { return nil }
            let key = trimmed[..<colon].trimmingCharacters(in: .whitespaces)
            let value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            return key.isEmpty ? nil : (key, value)
        }
    }

    /// A `key:` + `  - item` block for a non-empty string list.
    static func listLines(_ key: String, _ values: [String]) -> [String] {
        guard !values.isEmpty else { return [] }
        var out = ["    \(key):"]
        for item in values { out.append("      - \(Self.quote(item))") }
        return out
    }

    /// A multi-line value as a YAML literal block scalar
    /// (`key: |-` + indented lines). `quote()` would double-quote
    /// it, and YAML folds the newlines inside double quotes to
    /// spaces — which corrupts PEM blocks (ca/cert/key,
    /// tls-auth, tls-crypt, tls-crypt-v2). The `|-` form keeps
    /// every line verbatim; the core reads the exact text back.
    static func blockLines(_ key: String, value: String) -> [String] {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var out = ["    \(key): |-"]
        for line in trimmed.components(separatedBy: "\n") {
            out.append("      \(line.trimmingCharacters(in: .whitespaces))")
        }
        return out
    }

    /// Split a comma- or colon-separated list field
    /// (data-ciphers) into trimmed non-empty items. The core
    /// splits data-ciphers on ':' too, so both separators are
    /// accepted on input.
    static func splitList(_ value: String) -> [String] {
        value.components(separatedBy: CharacterSet(charactersIn: ",:"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Split a comma-separated list field (dns) into trimmed
    /// non-empty items. DNS entries KEEP their colons: IPv6
    /// literals, `host:port`, `tcp://host:port` are all valid
    /// core DNS forms (remote_dns) — splitting on ':' would
    /// shred them into junk. data-ciphers uses splitList, where
    /// the core itself splits on ':' too.
    static func splitCommaList(_ value: String) -> [String] {
        value.components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Quote a YAML scalar when it needs it (special characters,
    /// leading/trailing spaces, or a value that would parse as a
    /// non-string).
    static func quote(_ value: String) -> String {
        let needsQuotes = value.isEmpty
            || value != value.trimmingCharacters(in: .whitespaces)
            || value.contains(": ") || value.contains(" #")
            || value.hasPrefix("-") || value.hasPrefix("#")
            || value.hasPrefix("\"") || value.hasPrefix("'")
            || value.contains("\n")
            || ["true", "false", "null", "~", "yes", "no", "on", "off"].contains(value.lowercased())
            || Int(value) != nil || Double(value) != nil
        guard needsQuotes else { return value }
        return "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

final class CustomProxyStore: ObservableObject {
    @Published var proxies: [CustomProxy] = []
    /// Per-group filter overrides: group name -> filter expression.
    /// Per-group filter overrides: group name -> filter expression.
    @Published var filterOverrides: [String: String] = [:]

    /// Full node definitions added from the 代理 page ("添加到本地
    /// 节点", FlClash addToLocalProxies): the definition as the core
    /// wrote it (proxy.definition), kept whole — ws-opts, grpc-opts,
    /// reality-opts, flow, alpn — so the baked node behaves exactly
    /// like the original. The form proxies above are a subset (name /
    /// server / port / uuid / password / cipher / tls / sni /
    /// network / udp) and cannot express those keys, so definitions
    /// live here instead of being squeezed into CustomProxy.
    @Published var rawProxies: [JSONValue] = []

    static let beginMarker = "# concord-ios 自定义代理 开始"
    static let endMarker = "# concord-ios 自定义代理 结束"

    private var proxiesURL: URL? {
        ConfigStore.sharedFileURL(name: ConfigStore.customProxiesFileName)
    }

    private var filtersURL: URL? {
        ConfigStore.sharedFileURL(name: ConfigStore.filterOverridesFileName)
    }

    private var rawProxiesURL: URL? {
        ConfigStore.sharedFileURL(name: ConfigStore.rawProxiesFileName)
    }

    init() { load() }

    func load() {
        if let url = proxiesURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([CustomProxy].self, from: data) {
            proxies = decoded
        }
        if let url = filtersURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            filterOverrides = decoded
        }
        if let url = rawProxiesURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([JSONValue].self, from: data) {
            rawProxies = decoded
        }
    }

    func save() {
        if let url = proxiesURL, let data = try? JSONEncoder().encode(proxies) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
        if let url = filtersURL, let data = try? JSONEncoder().encode(filterOverrides) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
        if let url = rawProxiesURL, let data = try? JSONEncoder().encode(rawProxies) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Append imported node definitions to the raw store (v0.2.147,
    /// upstream CustomProfileImport proxies): definitions the
    /// importer already deduped and renamed, so this only guards
    /// against a double save (same name already held) before
    /// writing. The definitions bake verbatim into the active
    /// profile's `proxies:` section via bakeCurrent.
    func addRawProxies(_ definitions: [JSONValue]) {
        guard !definitions.isEmpty else { return }
        var changed = false
        for definition in definitions {
            guard case .object(let dict) = definition,
                  case .string(let name) = dict["name"], !name.isEmpty else { continue }
            guard !rawProxies.contains(where: {
                guard case .object(let held) = $0,
                      case .string(let heldName) = held["name"] else { return false }
                return heldName == name
            }) else { continue }
            rawProxies.append(definition)
            changed = true
        }
        if changed { save() }
    }

    /// Bake whatever is stored on disk right now (form proxies +
    /// raw definitions) into `text`. Every bake path must use this —
    /// a bake that only knew the form proxies would silently drop
    /// the raw definitions from the profile.
    static func bakeCurrent(into text: String) -> String {
        let store = CustomProxyStore()
        return bakeProxies(store.proxies, raw: store.rawProxies, into: text)
    }

    /// Insert (or re-insert) the custom proxies into a profile's
    /// YAML text: any previously inserted block is removed first,
    /// then the current list is written right after the `proxies:`
    /// line. When the profile has no `proxies:` key, or the list is
    /// empty, the text is returned with any stale block removed.
    static func bakeProxies(_ proxies: [CustomProxy], raw rawProxies: [JSONValue] = [], into text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        // Remove a previously baked block, if any.
        if let begin = lines.firstIndex(of: beginMarker),
           let end = lines.firstIndex(of: endMarker), end >= begin {
            lines.removeSubrange(begin...end)
        }
        guard !proxies.isEmpty || !rawProxies.isEmpty else { return lines.joined(separator: "\n") }
        guard let proxiesIndex = lines.firstIndex(where: { $0 == "proxies:" || $0.hasPrefix("proxies: ") }) else {
            return lines.joined(separator: "\n")
        }
        // v0.2.194: same inline-value trap as bakeSection — a
        // block inserted after `proxies: []` is invalid YAML
        // ("did not find expected key"). An empty inline value
        // carries no entries, so normalise the line to the bare
        // key first; a non-empty flow value is left alone (the
        // validation gate keeps refusing rather than silently
        // dropping the host's entries).
        if lines[proxiesIndex] != "proxies:" {
            let inlineValue = String(lines[proxiesIndex].dropFirst("proxies:".count))
                .trimmingCharacters(in: .whitespaces)
            if ["[]", "null", "~", ""].contains(inlineValue) {
                lines[proxiesIndex] = "proxies:"
            }
        }
        // v0.2.207: never bake a local node twice. A node that the
        // user already imported directly (so it sits literally in
        // the host profile's `proxies:` section) must not be baked
        // in again — a baked YAML with a duplicated `- name:` traps
        // the launch-time Dictionary(uniqueKeysWithValues:) in
        // ProxyStore (v0.2.206 crash loop, DIY import: 53 names
        // baked twice). Collect the host's literal proxy names and
        // drop any local node (form or raw) that already has one.
        var hostNames: Set<String> = []
        do {
            var i = proxiesIndex + 1
            while i < lines.count {
                let line = lines[i]
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty && !trimmed.hasPrefix("#") && !line.hasPrefix(" ") && !line.hasPrefix("\t") {
                    break // next top-level key: end of proxies: section
                }
                if trimmed.hasPrefix("- name:") {
                    let name = Self.exactName(from: trimmed)
                    if !name.isEmpty { hostNames.insert(name) }
                }
                i += 1
            }
        }
        let proxies = proxies.filter { !hostNames.contains($0.name) }
        let rawProxies = rawProxies.filter { definition in
            guard case .object(let dict) = definition,
                  case .string(let name) = dict["name"] else { return true }
            return !hostNames.contains(name)
        }
        guard !proxies.isEmpty || !rawProxies.isEmpty else { return lines.joined(separator: "\n") }
        // v0.2.196: match the host's item indent (same trap as
        // bakeSection — a host whose `proxies:` items sit at 4
        // spaces breaks on 2-space inserts; see
        // CustomSubscriptionStore.sectionContentIndent). The user
        // has no custom proxies now, so this is hardening, not the
        // active line-87 bug.
        var contentLines: [String] = []
        for proxy in proxies { contentLines.append(contentsOf: proxy.yamlLines()) }
        for definition in rawProxies { contentLines.append(contentsOf: YAMLValue.proxyItemLines(for: definition, indent: 2)) }
        contentLines = reindent(contentLines, by: max(0, sectionContentIndent(in: lines, after: proxiesIndex) - 2))
        var block: [String] = [beginMarker]
        block.append(contentsOf: contentLines)
        block.append(endMarker)
        lines.insert(contentsOf: block, at: proxiesIndex + 1)
        return lines.joined(separator: "\n")
    }

    /// Leading-space count of the first content line of the section
    /// starting after `keyIndex` (v0.2.196; same rule as
    /// CustomSubscriptionStore.sectionContentIndent): the host's
    /// item indent. Empty and comment lines are skipped; a
    /// non-indented line means the section is empty and the
    /// default 2 is returned.
    private static func sectionContentIndent(in lines: [String], after keyIndex: Int) -> Int {
        for idx in (keyIndex + 1)..<lines.endIndex {
            let line = lines[idx]
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix(" ") || line.hasPrefix("\t") {
                var count = 0
                for ch in line {
                    if ch == " " || ch == "\t" { count += 1 } else { break }
                }
                return count
            }
            return 2
        }
        return 2
    }

    /// Re-indent generated block lines by `shift` extra spaces
    /// (v0.2.196; same rule as
    /// CustomSubscriptionStore.reindent): every proxy generator
    /// uses 2 as the base indent. Empty and comment lines are
    /// left alone; the begin/end marker comments are never passed
    /// through here.
    private static func reindent(_ lines: [String], by shift: Int) -> [String] {
        guard shift > 0 else { return lines }
        let pad = String(repeating: " ", count: shift)
        return lines.map { line in
            line.isEmpty || line.hasPrefix("#") ? line : pad + line
        }
    }

    /// The group/proxy name on a `- name: ...` line, quotes
    /// stripped (same rule as CustomSubscriptionStore.exactName):
    /// "US" parses to US, `"US"` and `'US'` too.
    private static func exactName(from line: String, key: String = "- name:") -> String {
        guard let range = line.range(of: key) else { return "" }
        var value = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        if (value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2) ||
            (value.hasPrefix("'") && value.hasSuffix("'") && value.count >= 2) {
            value = String(value.dropFirst().dropLast())
        }
        return value
    }

    /// Apply stored filter overrides to a profile's YAML text: for
    /// each overridden group, the `filter:` line inside that group's
    /// block is replaced (or inserted after the group's `name:` line
    /// when it has none). The replacement is scoped to the group
    /// block (from its `- name:` line to the next list item or the
    /// end of the `proxy-groups:` section).
    static func bakeFilterOverrides(_ overrides: [String: String], into text: String) -> String {
        guard !overrides.isEmpty else { return text }
        var lines = text.components(separatedBy: "\n")
        for (group, filter) in overrides {
            // Exact-name match: a filter for "US" must not land on
            // the first "- name: US-2" (the old contains() match did
            // exactly that — audit B20). The name is parsed out of
            // the `- name:` line (quotes stripped) and compared
            // exactly; a flow-style `- {name: US}` line has no
            // `- name:` prefix and is skipped, like before.
            guard let nameIndex = lines.firstIndex(where: {
                let trimmed = $0.trimmingCharacters(in: .whitespaces)
                return trimmed.hasPrefix("- name:") && Self.exactName(from: trimmed) == group
            }) else { continue }
            var end = lines.count
            for i in (nameIndex + 1)..<lines.count {
                let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("- name:") || (!trimmed.hasPrefix(" ") && !trimmed.isEmpty && !lines[i].hasPrefix(" ")) {
                    end = i
                    break
                }
            }
            if let filterIndex = (nameIndex..<end).first(where: {
                lines[$0].trimmingCharacters(in: .whitespaces).hasPrefix("filter:")
            }) {
                lines[filterIndex] = "    filter: \(CustomProxy.quote(filter))"
            } else {
                lines.insert("    filter: \(CustomProxy.quote(filter))", at: nameIndex + 1)
            }
        }
        return lines.joined(separator: "\n")
    }
}
