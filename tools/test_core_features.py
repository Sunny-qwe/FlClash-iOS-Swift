#!/usr/bin/env python3
"""Compile production Foundation code and run behavioral tests using Swift on macOS."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def block(text, signature):
    start = text.index(signature)
    brace = text.index('{', start)
    depth, end = 1, brace + 1
    while depth:
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    return text[start:end]


with tempfile.TemporaryDirectory(prefix='concord-feature-tests-') as temporary:
    directory = Path(temporary)
    binary = directory/'usage-tests'
    subprocess.run(['swiftc', '-swift-version', '5', '-parse-as-library',
                    str(ROOT/'ConcordiOS/Models/UsageJournal.swift'),
                    str(ROOT/'tests/UsageJournalTests.swift'), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
    tunnel = (ROOT/'PacketTunnel/PacketTunnelProvider.swift').read_text(encoding='utf-8')
    source = 'import Foundation\nenum Tunnel {\n'
    source += block(tunnel, 'static func composePatch(') + '\n'
    source += block(tunnel, 'static func composeApplyParams(') + '\n'
    source += block(tunnel, 'static func preparedApplyRequest(') + '\n}\n'
    source += '''
let input: [String: Any] = ["jsonrpc": "2.0", "id": 4, "method": "config.apply",
    "params": ["profile": ["path": "/config.yaml"], "options": ["testUrl": "https://example.com"]]]
let result = Tunnel.preparedApplyRequest(input, overlay: ["dns": ["enable": true], "rules": ["DOMAIN,a,DIRECT"]], capture: true, selections: ["PROXY": "node"])
let params = result["params"] as! [String: Any]
precondition(result["overlay"] == nil && result["options"] == nil)
precondition(result["id"] as? Int == 4)
let inner = (params["source"] as! [String: Any])["compose"] as! [String: Any]
let compose = inner["compose"] as! [String: Any]
precondition(((compose["source"] as! [String: Any])["path"] as? String) == "/config.yaml")
precondition(((compose["source"] as! [String: Any])["inbounds"] as? Bool) == false)
let patch = compose["patch"] as! [[String: Any]]
precondition(patch.contains { ($0["op"] as? String) == "replace" && ($0["path"] as? String) == "/dns" })
precondition(patch.contains { ($0["op"] as? String) == "prepend" && ($0["path"] as? String) == "/rules" })
precondition(patch.contains { ($0["op"] as? String) == "delete" && ($0["path"] as? String) == "/secret" })
precondition((inner["options"] as? [String: Any])?["mitmCapture"] as? Bool == true)
precondition((inner["options"] as? [String: Any])?["testUrl"] as? String == "https://example.com")
precondition((inner["selection"] as? [String: String])?["PROXY"] == "node")
let explicit: [String: Any] = ["params": ["profile": ["path": "/c.yaml"], "overlay": ["ipv6": true], "selection": ["G": "custom"]]]
let preserved = Tunnel.preparedApplyRequest(explicit, overlay: ["ipv6": false], capture: nil, selections: ["G": "old"])["params"] as! [String: Any]
let preservedInner = (preserved["source"] as! [String: Any])["compose"] as! [String: Any]
let preservedPatch = (preservedInner["compose"] as! [String: Any])["patch"] as! [[String: Any]]
precondition(preservedPatch.contains { ($0["path"] as? String) == "/ipv6" && ($0["value"] as? Bool) == true })
precondition((preservedInner["selection"] as? [String: String])?["G"] == "custom")
let current = Tunnel.preparedApplyRequest(["params": [:]], overlay: ["ipv6": true], capture: nil,
    selections: [:], profilePath: "/shared/config.yaml")["params"] as! [String: Any]
let currentCompose = ((current["source"] as! [String: Any])["compose"] as! [String: Any])["compose"] as! [String: Any]
precondition(((currentCompose["source"] as! [String: Any])["path"] as? String) == "/shared/config.yaml")
print("PASS: live config.apply translates overlay to compose patch inside params")
'''
    file = directory/'ApplyEnvelope.swift'
    file.write_text(source, encoding='utf-8')
    subprocess.run(['swift', str(file)], check=True)

    models = (ROOT/'ConcordiOS/Models/CoreFeatures.swift').read_text(encoding='utf-8')
    client = (ROOT/'ConcordiOS/Models/ConcordClient.swift').read_text(encoding='utf-8')
    source = '''import Foundation
import Network
enum ConcordClientError: Error { case transport(String) }
enum ConfigStore {
    static var home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    static func sharedFileURL(name: String) -> URL? { home.appendingPathComponent(name) }
}
'''
    for name in ['InboundAccessSettings', 'ConcordMeshPeer', 'ConcordMeshLogin', 'ConcordMeshStatus', 'ConcordMeshPing', 'TailnetSettings']:
        source += block(models, 'struct '+name+':') + '\n'
    source += block(client, 'struct ConcordGeneralState:') + '\n'
    source += '''
@main struct FeatureModelTests {
    static func main() throws {
        try FileManager.default.createDirectory(at: ConfigStore.home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: ConfigStore.home) }
        for valid in ["0.0.0.0/0", "192.168.1.1/32", "::/0", "2001:db8::/64"] {
            precondition(InboundAccessSettings.validCIDR(valid))
        }
        for invalid in ["192.168.1.0/33", "::/129", "::/-1", "127.0.0.1", "example.com/24", "1.2.3.4/24/1"] {
            precondition(!InboundAccessSettings.validCIDR(invalid))
        }
        var inbound = InboundAccessSettings()
        inbound.bindAddress = "127.0.0.1"
        inbound.lanAllowedIps = ["192.168.0.0/16"]
        try inbound.save()
        precondition(InboundAccessSettings.load() == inbound)
        var settings = TailnetSettings()
        settings.enable = true
        settings.authKey = "tskey-auth-test"
        settings.controlURL = "https://headscale.example"
        settings.acceptRoutes = true
        try settings.save()
        let saved = TailnetSettings.load()
        precondition(saved.enable && saved.acceptRoutes && saved.authKey == settings.authKey)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as! [String: Any]
        precondition(json["control-url"] as? String == settings.controlURL)
        precondition(json["accept-routes"] as? Bool == true && json["acceptRoutes"] == nil)
        precondition(saved.backupJSON["authKey"] == nil && saved.backupJSON["auth-key"] == nil)
        try TailnetSettings.restore(saved.backupJSON)
        precondition(TailnetSettings.load().authKey == settings.authKey)
        var foreign = saved.backupJSON
        foreign["authKey"] = "archive-key"
        try TailnetSettings.restore(foreign)
        precondition(TailnetSettings.load().authKey == settings.authKey)
        settings.dialerProxy = "TAILSCALE"
        do { try settings.save(); preconditionFailure("self dialer must fail") } catch ConcordClientError.transport { }
        settings.dialerProxy = ""
        settings.controlURL = "https://user:password@headscale.example"
        do { try settings.save(); preconditionFailure("URL credentials must fail") } catch ConcordClientError.transport { }
        let partial = try JSONDecoder().decode(TailnetSettings.self, from: Data("{\\"enable\\":true}".utf8))
        precondition(partial.enable && !partial.acceptRoutes && partial.authKey.isEmpty)
        let peer: [String: Any] = ["id":"p", "name":"router", "dnsName":"router.test.", "addrs":["100.64.0.1"],
            "os":"linux", "online":true, "exitOption":true, "lastSeen":Int64(1800100000000),
            "keyExpiry":0, "routes":["10.1.0.0/16"], "rx":1, "tx":2]
        let state: [String: Any] = ["network":"tailscale", "state":"running", "login":["state":"ready", "url":"https://login.example"],
            "name":"example", "exitNode":"p", "peers":[peer]]
        let status = try JSONDecoder().decode(ConcordMeshStatus.self, from: JSONSerialization.data(withJSONObject: state))
        precondition(status.exitNode == "p" && status.peers.first?.exitOption == true && status.own == nil)
        let ping = try JSONDecoder().decode(ConcordMeshPing.self, from: JSONSerialization.data(withJSONObject: ["latencyUs":1200, "path":"direct", "via":"100.64.0.1"]))
        precondition(ping.latencyUs == 1200)
        print("PASS: CIDR validation, Tailnet persistence and validation, backup key exclusion, camelCase mesh decoding")
    }
}
'''
    file = directory/'FeatureModels.swift'
    file.write_text(source, encoding='utf-8')
    binary = directory/'feature-model-tests'
    subprocess.run(['swiftc', '-swift-version', '5', '-parse-as-library', str(file), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
