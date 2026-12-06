#!/usr/bin/env python3
"""Tools → advanced proxies video regression checks.

--source-only runs dependency-free source contracts, not an iOS build.
Default additionally extracts the COMPLETE production CustomProxy declaration
using its next declaration boundary and ProxyFormLogic using explicit markers,
then compiles/runs that real Swift logic. No brace-counting/string truncation.
SwiftUI rendering, keyboard/detents and live core validation require iOS/Xcode.
"""
from __future__ import annotations

import argparse
import hashlib
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VIEW = ROOT / "ConcordiOS/Views/CustomProxiesView.swift"
MODEL = ROOT / "ConcordiOS/Models/CustomProxyStore.swift"


def require(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


def between(source: str, begin: str, end: str) -> str:
    require(source.count(begin) == 1, f"non-unique start marker: {begin}")
    require(source.count(end) == 1, f"non-unique end marker: {end}")
    start = source.index(begin) + len(begin)
    stop = source.index(end, start)
    return source[start:stop]


def source_checks(source: str, model: str) -> None:
    main = between(source, "struct CustomProxiesView: View {", "// Batch editing is presented")
    form = between(source, "struct CustomProxyFormView: View {", '// MARK: - Raw ("添加到本地") node editor')
    require("!store.proxies.isEmpty || !store.rawProxies.isEmpty" in main,
            "empty state must include BOTH real node tracks")
    for token in ["if hasNodes", 'Text("暂无代理")', "ProxyGlobeIllustration()",
                  'prompt: "搜索"', 'ReferenceScreenshotMenuItem(title: "添加", systemImage: "plus",',
                  'ReferenceScreenshotMenuItem(title: "快速编辑", systemImage: "square.and.pencil",',
                  "visibleRawIndices", "editingRawItem = RawProxyEditItem(index: index)",
                  'toggleSelection("raw:', 'ids.contains("raw:',
                  "store.rawProxies.remove(atOffsets:", "deleteRawProxies(at:",
                  "完整自定义配置编辑器", "导入 OpenVPN 链接", "导入 .ovpn 文件",
                  "copyShareLinks(for:", "copyRawShareLink", "FileImportPresenter.shared.present"]:
        require(token in main, f"missing page/data operation: {token}")
    require('Text("自定义节点会写进当前配置' not in main, "old explanation card still present")
    for token in ['.fullScreenCover(isPresented: $showQuickEdit)', "LibraryTextEditorPage(initialName: \"代理\"",
                  "requiresName: false, nameEditable: false", "await applyQuickEdit(edited)",
                  "quickEditText = \"\"", "showQuickEdit = true", "convertDecodeLinks(lines: lines)",
                  "validateProxies(proxies:", "store.save()", "await bakeIntoProfile()",
                  "CustomProxyStore.bakeCurrent(into:", "profileStore.saveActiveProfileYAML(text)",
                  "ProxyFormLogic.profileSaveIssue(outcome)", "rawDefinitions.append(definition)",
                  "Set(nested.keys).isSubset(of: supported)", "results.count == lines.count"]:
        require(token in main, f"missing core/editor chain: {token}")
    save = between(main, "private func saveProxy(_ proxy: CustomProxy) async -> String? {",
                   "/// Copies share links for the given custom proxies")
    require('return await bakeIntoProfile()' in save and
            'if let issue = await bakeIntoProfile() { return issue }' in main,
            "save/apply failures must propagate and retain editor drafts")
    for token in ('AppCore.shared.ensureValidationSession()',
                  'AppCore.shared.validateProxies(proxies: proxies)',
                  'AppCore.shared.convertDecodeLinks(lines: lines)'):
        require(token in main, "VPN-off form/import core route missing: " + token)
    require('profileStore.reapplyActive()' not in main, "saveActiveProfileYAML already applies; do not apply twice")
    require(save.index("validateProxies") < save.index("guard errors.isEmpty"),
            "empty form must reach the core before returning local errors")
    require(save.index("guard errors.isEmpty") < save.index("store.save()"),
            "invalid form must never persist")
    require("issues.map" in save and '"名称为空"' in save, "local/core errors must be aggregated")
    for token in ['Image(systemName: "xmark")', 'Image(systemName: "square.and.pencil")',
                  'Image(systemName: "checkmark")', 'videoSection("基础信息")',
                  'entryRow("名称"', 'entryRow("服务器"', 'Text("端口")',
                  'disclosureRow("代理类型"', 'disclosureRow("加密方式"',
                  'Toggle("UDP"', 'videoSection("认证")', 'videoSection("选项")',
                  'SecureField("必填"', 'passwordVisible ? "eye.slash" : "eye"',
                  "nameIsInvalid ? ProxyVideoStyle.errorBackground", "errorBanner",
                  "showOptionsPage", 'Text("添加设置项")',
                  'optionsGroup("TLS"', 'optionsGroup("其他"', 'optionsGroup("连接"',
                  "onDecodeLink(link, proxy.id)", "ProxyFormLogic.activeOptions(for: proxy)",
                  "ProxyFormLogic.removingOption(id, from: proxy)",
                  "discardChangesGuard(isDirty: isDirty", "interactiveDismissDisabled(isSaving"]:
        require(token in form, f"missing form behavior: {token}")
    for token in ['Text("快速编辑")', 'Text("vless://...")', "TextEditor(text: $link)",
                  "error = await onImport(link)", 'Text("确定")']:
        require(token in source, f"missing small link dialog: {token}")
    expected_types = {"ss", "vmess", "vless", "trojan", "socks5", "http", "hysteria2", "tuic",
                      "openvpn", "wireguard", "hysteria", "ssr", "snell", "mieru", "ssh",
                      "shadowquic", "anytls", "direct", "reject"}
    types_match = re.search(r"static let types = \[(.*?)\]", model, re.S)
    require(types_match is not None, "type list not found")
    require(set(re.findall(r'"([^"]+)"', types_match.group(1))) == expected_types, "protocol list changed")
    # Frozen from remote 6d869c1. Comparing against HEAD would compare
    # the modified page with itself after CI checks out this new commit.
    marker = "// MARK: - Custom proxies (FlClash: Tools"
    require(hashlib.sha256(source.split(marker)[0].encode()).hexdigest() ==
            "7427d706b3d88f0c7e3624a442e0bcce6fba0ab877b9e00d4172d38c78e5f32a",
            "shared form chrome/dirty guard changed")
    original_bindings = set("anytlsClientMetadata anytlsDisableReuse certificate cipher clientFingerprint congestionController dialerProxy encryption fingerprint flow grpcServiceName h2Path httpHeaders httpMethod hyDown hyHopInterval hyObfs hyObfsPassword hyUp hysteriaAuth hysteriaAuthStr hysteriaDown hysteriaObfs hysteriaObfsProtocol hysteriaProtocol hysteriaUp interfaceName ipVersion mieruHandshakeMode mieruMultiplexing mieruTrafficPattern mieruTransport mptcp name nameCertVerify network ovpnAuth ovpnCa ovpnCert ovpnCompLzo ovpnDataCiphers ovpnDataCiphersFallback ovpnDns ovpnHandshakeTimeout ovpnKey ovpnKeyDirection ovpnMtu ovpnPing ovpnPingRestart ovpnProto ovpnRemoteDnsResolve ovpnTlsAuth ovpnTlsCrypt ovpnTlsCryptV2 ovpnTranWindow ovpnUsername password plugin pluginHost pluginMode pluginPath pluginTls port ports privateKey realityMlkem realityPublicKey realityShortId server skipCertVerify snellObfsHost snellObfsMode snellPsk snellReuse snellVersion sni sqDown sqUdpOverStream sqUp ssClientFingerprint sshPrivateKey sshPrivateKeyPassphrase ssrObfs ssrObfsParam ssrProtocol ssrProtocolParam tfo tls tlsEnabled token tuicIp type udp udpOverTcp username uuid wgIp wgIpv6 wgPreSharedKey wgPrivateKey wgPublicKey wgRemoteDnsResolve wsEarlyDataHeaderName wsHost wsPath xhttpHost xhttpPath".split())
    require('selection: proxyTypeBinding' in form and
            'Binding(get: { proxy.type }, set: { selectProxyType($0) })' in form,
            "type switching must sanitize synchronously before replacing the form subtree")
    require('.onChange(of: proxy.type)' not in form, "type cleanup must not depend on a disappearing branch")
    require('ProxyFormLogic.webSocketHost(from:' in main and 'wsHost: wsHost' in main,
            "share-link form must use lossless case-insensitive Host mapping")
    new_bindings = set(re.findall(r"\$proxy\.([A-Za-z0-9_]+)", source))
    new_bindings.add("type")  # Explicit, verified Binding above replaces $proxy.type.
    require(original_bindings <= new_bindings, f"lost real protocol fields: {original_bindings - new_bindings}")
    options = set(re.findall(r'ProxyOption\(id: "([^"]+)"', form))
    logic = between(source, "// PROXY_FORM_LOGIC_BEGIN", "// PROXY_FORM_LOGIC_END")
    for option in options:
        require(f'ids.insert("{option}")' in logic, f"saved option cannot be redisplayed: {option}")
        require(f'case "{option}":' in logic, f"option removal only hides value: {option}")
        require(f'case "{option}":' in form, f"option lacks a real editor: {option}")
    require(".fraction(0.5625)" in main and ".fraction(0.9)" in main, "form detents lost")
    print(f"PASS source contracts: 19 protocols, {len(original_bindings)} preserved bindings, {len(options)} real options")

SWIFT_TESTS = r'''
func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}
let expectedTypes = ["ss", "vmess", "vless", "trojan", "socks5", "http", "hysteria2", "tuic", "openvpn", "wireguard", "hysteria", "ssr", "snell", "mieru", "ssh", "shadowquic", "anytls", "direct", "reject"]
expect(CustomProxy.types == expectedTypes, "all production types retained")
for type in expectedTypes {
    let blank = CustomProxy(type: type)
    expect(blank.missingRequiredField() == "名称", "empty name: \(type)")
}
var ss = CustomProxy(name: "Node", type: "ss", server: "example.org", port: 443, password: "secret", cipher: "aes-128-gcm")
expect(ss.missingRequiredField() == nil, "valid SS fields")
expect(ProxyFormLogic.activeOptions(for: ss).isEmpty, "new form starts with no optional rows")
ss.plugin = "obfs"; ss.pluginMode = "tls"; ss.pluginHost = "example.org"
ss.udpOverTcp = true; ss.ssClientFingerprint = "chrome"
ss.tfo = true; ss.mptcp = true; ss.interfaceName = "en0"
ss.routingMark = 42; ss.ipVersion = "ipv4"; ss.dialerProxy = "DIRECT"
let active = ProxyFormLogic.activeOptions(for: ss)
expect(active == Set(["plugin", "udpOverTcp", "ssClientFingerprint", "tfo", "mptcp", "interfaceName", "routingMark", "ipVersion", "dialerProxy"]), "saved SS optional values visible")
let yaml = ss.yamlLines().joined(separator: "\n")
expect(yaml.contains("plugin-opts:") && yaml.contains("client-fingerprint: chrome"), "real plugin/TLS YAML")
expect(yaml.contains("udp-over-tcp: true") && yaml.contains("routing-mark: 42"), "real connection YAML")
let withoutPlugin = ProxyFormLogic.removingOption("plugin", from: ss)
expect(withoutPlugin.plugin.isEmpty && withoutPlugin.pluginHost.isEmpty && withoutPlugin.pluginMode.isEmpty, "plugin removal resets actual fields")
expect(withoutPlugin.password == ss.password && withoutPlugin.tfo, "removal retains unrelated values")
var removed = ss
for id in active { removed = ProxyFormLogic.removingOption(id, from: removed) }
expect(ProxyFormLogic.activeOptions(for: removed).isEmpty, "all SS optional values removed")
expect(removed.name == ss.name && removed.id == ss.id && removed.password == ss.password, "identity/auth unchanged")
let switched = ss.withType("vmess")
expect(switched.tfo && switched.dialerProxy == "DIRECT", "type switch preserves CommonOpts")
expect(switched.plugin.isEmpty && !switched.udpOverTcp, "type switch clears SS-only fields")
expect(switched.cipher == ss.cipher && switched.alterId == 0, "existing type defaults retained")
var tls = CustomProxy(name: "TLS", type: "vless", server: "example.org", port: 443)
tls.uuid = "123"; tls.alpn = ["h2"]; tls.clientFingerprint = "chrome"
tls.realityPublicKey = "pk"; tls.realityShortId = "ab"; tls.realityMlkem = true
tls.network = "ws"; tls.wsPath = "/socket"; tls.wsHost = "host.example"
let tlsOptions = ProxyFormLogic.activeOptions(for: tls)
expect(tlsOptions.isSuperset(of: ["alpn", "clientFingerprint", "realityPublicKey", "realityShortId", "realityMlkem"]), "TLS/REALITY editing retained")
expect(tls.yamlLines().joined(separator: "\n").contains("ws-opts:"), "transport stays nested")
let tlsToSS = tls.withType("ss")
expect(tlsToSS.uuid.isEmpty && tlsToSS.alpn.isEmpty && tlsToSS.realityPublicKey.isEmpty && tlsToSS.wsHost.isEmpty,
       "VLESS to SS clears incompatible fields before the subtree switches")
expect(ProxyFormLogic.activeOptions(for: tlsToSS).isEmpty, "SS cannot show stale TLS options")
let backToTLS = tlsToSS.withType("vless")
expect(backToTLS.uuid.isEmpty && backToTLS.realityPublicKey.isEmpty, "returning to VLESS cannot resurrect stale values")
expect(ProxyFormLogic.webSocketHost(from: [:]) == "", "no WS header")
expect(ProxyFormLogic.profileSaveIssue("已保存并立即应用到核心") == nil, "live save success")
expect(ProxyFormLogic.profileSaveIssue("已保存，下次启动 VPN 时生效") == nil, "honest offline success")
for failure in ["保存失败：磁盘只读", "已保存到订阅文件，但未应用：bad config", "已保存到文件，但实时应用失败：timeout", "未知返回"] {
    expect(ProxyFormLogic.profileSaveIssue(failure) == failure, "failed/unknown save outcome retains editor")
}
expect(ProxyFormLogic.webSocketHost(from: ["host": "front.example"]) == "front.example", "lowercase WS Host")
expect(ProxyFormLogic.webSocketHost(from: ["HOST": "front.example"]) == "front.example", "uppercase WS Host")
expect(ProxyFormLogic.webSocketHost(from: ["Host": "a", "host": "b"]) == nil, "ambiguous Host remains raw")
expect(ProxyFormLogic.webSocketHost(from: ["X-Token": "v"]) == nil, "unknown WS header remains raw")
let encoded = try JSONEncoder().encode(tls)
let decoded = try JSONDecoder().decode(CustomProxy.self, from: encoded)
expect(decoded == tls, "full model persistence roundtrip")
var ovpn = CustomProxy(name: "VPN", type: "openvpn", server: "example.org", port: 1194)
expect(ovpn.missingRequiredField() == "CA 证书", "OpenVPN validation retained")
ovpn.ovpnCa = "PEM"; ovpn.ovpnUsername = "user"
expect(ovpn.missingRequiredField() == nil, "OpenVPN username auth retained")
let ovpnText = ovpn.yamlLines().joined(separator: "\n")
expect(ovpnText.contains("ca:") && ovpnText.contains("username:"), "OpenVPN real YAML fields")
print("PASS Swift production model + ProxyFormLogic regression checks")
'''


def swift_checks(source: str, model: str) -> None:
    swiftc = shutil.which("swiftc")
    if not swiftc:
        raise SystemExit("swiftc is required; --source-only explicitly skips Swift production-logic checks.")
    declaration = "struct CustomProxy: Codable, Equatable, Identifiable {"
    require(model.count(declaration) == 1, "model declaration changed")
    require(model.count("final class CustomProxyStore:") == 1, "model boundary changed")
    production_model = model[model.index(declaration):model.index("final class CustomProxyStore:")]
    marked = between(source, "// PROXY_FORM_LOGIC_BEGIN", "// PROXY_FORM_LOGIC_END")
    production_logic = marked.split("\n", 1)[1]
    with tempfile.TemporaryDirectory(prefix="custom-proxies-video-") as temp:
        path = Path(temp)
        swift_file = path / "main.swift"
        swift_file.write_text("import Foundation\n" + production_model + "\n" + production_logic + SWIFT_TESTS)
        subprocess.run([swiftc, "-swift-version", "5", str(swift_file), "-o", str(path / "test")], check=True)
        subprocess.run([str(path / "test")], check=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-only", action="store_true", help="skip optional Swift production-logic compilation")
    args = parser.parse_args()
    source, model = VIEW.read_text(), MODEL.read_text()
    source_checks(source, model)
    if args.source_only:
        print("NOT RUN Swift compile/logic checks: --source-only selected.")
    else:
        swift_checks(source, model)


if __name__ == "__main__":
    main()
