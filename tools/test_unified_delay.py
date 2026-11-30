#!/usr/bin/env python3
"""Execute the production Swift wire-encoding methods with a recording transport.
Requires Python 3 and Apple's Swift/Foundation (run on macOS CI).
"""
import pathlib
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]

def read(path):
    return (ROOT / path).read_text()

def block(text, signature):
    start = text.index(signature)
    brace = text.index('{', start)
    depth = 1
    end = brace + 1
    while depth:
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    return text[start:end]

client = read('ConcordiOS/Models/ConcordClient.swift')
app = read('ConcordiOS/Models/AppCore.swift')
tunnel = read('PacketTunnel/PacketTunnelProvider.swift')
proxy = read('ConcordiOS/Models/ProxyStore.swift')
# These methods must continue to use error-propagating writes before readback.
# v0.2.128: the extension RPC is dead, so the VPN-on path no longer writes
# via client.setUnifiedDelay (and the controller cannot SET unified-delay —
# PATCH /configs does not map it). The tunnel-start config.patch applies the
# setting; this function only reads it back from the controller (GET /configs)
# on the VPN-on path. The VPN-off path still writes via AppCore first.
diagnostic = block(proxy, 'private func unifiedDelayDiagnosticLine(')
assert 'try await AppCore.shared.setUnifiedDelay(enabled)' in diagnostic
assert 'try await client.setUnifiedDelay(enabled)' not in diagnostic
assert 'TunnelController.unifiedDelay()' in diagnostic
assert 'guard let actual = general.unifiedDelay' in diagnostic
assert 'actual == enabled' in diagnostic
assert 'encoder.keyEncodingStrategy = .convertToSnakeCase' in client

conversion_start = tunnel.index('                var patch = general')
conversion_end = tunnel.index('                _ = try await sendCoreRequest(method: "config.patch", params: patch', conversion_start)
conversion = tunnel[conversion_start:conversion_end]
swift = '''import Foundation
struct EmptyResult: Codable {}
struct AnyEncodable: Encodable {
    let value: Encodable
    init(_ value: Encodable) { self.value = value }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}
'''
swift += block(client, 'struct ConcordConfigPatchParams: Encodable')
swift += '''
final class Client {
    static let requestEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }()
    var captured: [String: Any] = [:]
    func callRaw<Result: Decodable>(method: String, paramsData: Data, resultType: Result.Type) async throws -> Result {
        precondition(method == "config.patch")
        captured = try JSONSerialization.jsonObject(with: paramsData) as! [String: Any]
        return EmptyResult() as! Result
    }
'''
swift += block(client, 'func configPatch(_ params: ConcordConfigPatchParams)') + '\n'
swift += block(client, 'func setUnifiedDelay(_ enabled: Bool)') + '\n}\n'
swift += '''final class App {
    var captured: [String: Any] = [:]
    func sendRequest<Result: Decodable>(method: String, params: [String: Any], resultType: Result.Type) async throws -> Result {
        precondition(method == "config.patch")
        captured = params
        return EmptyResult() as! Result
    }
'''
swift += block(app, 'func setUnifiedDelay(_ enabled: Bool)') + '\n}\n'
swift += '''func convert(_ general: [String: Any], _ overrides: [String: Any]?) -> [String: Any] {
    func effectiveTopLevelOverrides(section: String) -> [String: Any]? { overrides }
'''
swift += conversion + '\n return patch\n}\n'
swift += '''
@main struct Tests {
    static func main() async throws {
        let client = Client()
        let app = App()
        for enabled in [true, false] {
            try await client.setUnifiedDelay(enabled)
            precondition(client.captured.count == 1)
            precondition(client.captured["unifiedDelay"] as? Bool == enabled)
            try await app.setUnifiedDelay(enabled)
            precondition(app.captured["unifiedDelay"] as? Bool == enabled)
            let params = ConcordConfigPatchParams(unifiedDelay: enabled)
            try await client.configPatch(params)
            precondition(client.captured.count == 1)
            precondition(client.captured["unified_delay"] == nil)
            precondition(client.captured["unifiedDelay"] as? Bool == enabled)
            let old = convert(["unified_delay": enabled, "mode": "rule"], nil)
            precondition(old["unifiedDelay"] as? Bool == enabled)
            precondition(old["unified_delay"] == nil)
            precondition(old["mode"] as? String == "rule")
            let overridden = convert(["unified_delay": !enabled], ["unified-delay": enabled])
            precondition(overridden["unifiedDelay"] as? Bool == enabled)
        }
        try await client.configPatch(ConcordConfigPatchParams(mode: "direct"))
        precondition(client.captured.count == 1)
        precondition(client.captured["mode"] as? String == "direct")
        precondition(convert(["unifiedDelay": false], nil)["unifiedDelay"] as? Bool == false)
        precondition(convert(["mode": "rule"], nil)["unifiedDelay"] == nil)
        let mixed = convert(["unified_delay": true, "unifiedDelay": false], nil)
        precondition(mixed["unifiedDelay"] as? Bool == false)
        precondition(mixed["unified_delay"] == nil)
        let overrideMixed = convert(["unified_delay": true, "unifiedDelay": true], ["unified-delay": false])
        precondition(overrideMixed["unifiedDelay"] as? Bool == false)
        try await client.configPatch(ConcordConfigPatchParams(logLevel: "info", tcpConcurrent: false, unifiedDelay: false))
        precondition(client.captured["logLevel"] as? String == "info")
        precondition(client.captured["tcpConcurrent"] as? Bool == false)
        precondition(client.captured["unifiedDelay"] as? Bool == false)
        precondition(client.captured["log_level"] == nil)
        precondition(client.captured["tcp_concurrent"] == nil)
        // v0.2.190: every multi-word patch field must reach the
        // core as camelCase (dto! rename_all = "camelCase") — the
        // old snake_case encoder silently dropped them.
        try await client.configPatch(ConcordConfigPatchParams(mode: "rule", logLevel: "error", mixedPort: 7890, allowLan: true, tcpConcurrent: true, findProcessMode: "strict", externalController: "127.0.0.1:9090", geoxUrl: ["mmdb": "https://example.com/mmdb"]))
        precondition(client.captured["logLevel"] as? String == "error")
        precondition(client.captured["mixedPort"] as? Int == 7890)
        precondition(client.captured["allowLan"] as? Bool == true)
        precondition(client.captured["tcpConcurrent"] as? Bool == true)
        precondition(client.captured["findProcessMode"] as? String == "strict")
        precondition(client.captured["externalController"] as? String == "127.0.0.1:9090")
        precondition((client.captured["geoxUrl"] as? [String: Any])?["mmdb"] as? String == "https://example.com/mmdb")
        for snake in ["log_level", "mixed_port", "allow_lan", "tcp_concurrent", "find_process_mode", "external_controller", "geox_url"] {
            precondition(client.captured[snake] == nil)
        }
        let legacy = convert(["log_level": "info", "mixed_port": 7890, "allow_lan": true, "tcp_concurrent": false, "external_controller": "127.0.0.1:9090"], nil)
        precondition(legacy["logLevel"] as? String == "info")
        precondition(legacy["mixedPort"] as? Int == 7890)
        precondition(legacy["allowLan"] as? Bool == true)
        precondition(legacy["tcpConcurrent"] as? Bool == false)
        precondition(legacy["externalController"] as? String == "127.0.0.1:9090")
        for snake in ["log_level", "mixed_port", "allow_lan", "tcp_concurrent", "external_controller"] {
            precondition(legacy[snake] == nil)
        }
        print("PASS: App/tunnel encoding ON/OFF, nil omission, mode-only patch, legacy startup conversion, overlay precedence and diagnostic guards")
    }
}
'''
with tempfile.TemporaryDirectory() as temp:
    source = pathlib.Path(temp) / 'UnifiedDelay.swift'
    source.write_text(swift)
    binary = pathlib.Path(temp) / 'test'
    subprocess.run(['swiftc', '-parse-as-library', str(source), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
