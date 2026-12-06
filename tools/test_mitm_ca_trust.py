#!/usr/bin/env python3
"""Compile/run production MITM identity/state helpers; macOS also runs Security.

Default requires swiftc (never silently source-only). --source-only explicitly
limits checks to source wiring/integrity. Fixtures are new temporary OpenSSL
CA/leaf certificates, never user data. No root is installed in any keychain.
"""
from pathlib import Path
import argparse
import hashlib
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'ConcordiOS/Views/MitmCertificateView.swift'
SETTINGS = ROOT / 'ConcordiOS/Models/SettingsStore.swift'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--source-only', action='store_true')
args = parser.parse_args()
swift = SOURCE.read_text()
settings = SETTINGS.read_text()


def region(source, start, end):
    assert source.count(start) == source.count(end) == 1, (start, end)
    return source.split(start, 1)[1].split(end, 1)[0]


foundation = region(swift, '// BEGIN MITM TRUST FOUNDATION', '// END MITM TRUST FOUNDATION')
# Marker descriptions intentionally have a trailing parenthesis on the line.
foundation = foundation.split('\n', 1)[1]
security = region(swift, '// BEGIN MITM TRUST SECURITY', '// END MITM TRUST SECURITY')
security = security.split('\n', 1)[1]
record = region(settings, '// BEGIN MITM_CA_TRUST_RECORD', '// END MITM_CA_TRUST_RECORD')
view = swift.split('struct MitmOptionsView: View {', 1)[1].split('// MARK: - Shared MITM enable toggle', 1)[0]
bridge = swift.split('private func mitmTrustCheckResult(', 1)[1].split('// MARK: - MITM hostname list editor', 1)[0]

# Actual system evaluation must be a fresh trust with the complete chain and
# no custom anchors. Static wiring guards supplement, not replace real eval.
system = security.split('var systemTrust: SecTrust?', 1)[1]
assert 'SecTrustCreateWithCertificates(chain, policy, &systemTrust)' in system
assert 'SecTrustSetNetworkFetchAllowed(systemTrust, false)' in system
assert 'SecTrustSetAnchorCertificates(' not in system
assert 'SecTrustSetAnchorCertificatesOnly(' not in system
assert 'let chain = [leaf, ca] as CFArray' in security
assert 'SecPolicyCreateSSL(true, MitmTrustResult.checkHost as CFString)' in security
assert 'SecTrustSetAnchorCertificatesOnly(preflight, true)' in security
assert 'SecTrustSetNetworkFetchAllowed(preflight, false)' in security
assert 'case .deny, .recoverableTrustFailure, .fatalTrustFailure:' in security
assert 'mitmCaTrustReady =' not in view
assert 'caCertificateFileExists' not in view
assert 'ensureMitmCertificate(regenerate: true)' in view
assert 'recordMitmTrust(isTrusted: verdict, fingerprint:' in view
assert '.onChange(of: tunnelManager.status)' in view
active = view.split('.onChange(of: scenePhase)', 1)[1].split('.onChange(of: tunnelManager.status)', 1)[0]
assert 'TunnelManager.shared.isRunning' not in active
assert 'await refreshAndCheckTrust()' in active
assert 'AppCore.shared.mitmCertificate()' in bridge
assert 'AppCore.shared.mitmIssueCertificate(' in bridge
assert 'client.mitmIssueCertificate' not in bridge
assert 'trustRefreshPending' in view
assert 'else if trustResult?.state == .noCertificate' in view
assert 'decryptTLS' not in view
assert '不是网站服务器证书 pin' in view
assert '不会将 CA 标记为系统已信任' in view
assert '受信任的服务器证书指纹' not in view
assert view.count('MitmTrustGate.shouldApply(') == 2
running = view.split('private func refreshRunningCAIdentity()', 1)[1].split('/// Generates the first CA', 1)[0]
assert 'tunnelManager.status == .connected' in running
assert 'client.mitmCertificate()' in running
assert 'recordMitmTrust' not in running
assert 'Task.detached(priority: .utility)' in bridge
# Literal hashes captured from the pre-edit HEAD; not derived from new source.
from advanced_page_chrome_guards import reverse_reviewed_page_chrome
# Only the hash snapshot reverses reviewed page-bar metadata. Real trust helpers
# and the Swift/Security runtime harness above/below still use unmodified swift.
protected_swift = reverse_reviewed_page_chrome('ConcordiOS/Views/MitmCertificateView.swift', swift)
protected = {
    'hostname/editors': (protected_swift.split('// MARK: - MITM hostname list editor', 1)[1].split('struct MitmOptionsView: View {', 1)[0],
                        '0a7558456456087e36f9d4b5dd1a1f16eb836c9a57bfc16bdd5f5ac00a9e9df4', '// MARK: - MITM hostname list editor'),
    'shared-enable-toggle': (swift.split('// MARK: - Shared MITM enable toggle', 1)[1],
                             'be4a4a4b26a88254b9bcdd88a3b1c2d6392907d5a8ed78e3d12c50e3515a0931', '// MARK: - Shared MITM enable toggle'),
}
for name, (body, expected_hash, marker) in protected.items():
    if name == 'hostname/editors':
        # One reviewed field-fill change is allowed, not a new blanket hash.
        # Reverse that exact presentation expression; every other byte keeps
        # the original CA/security/editor integrity requirement.
        changed = '.background((!ThemeStore.shared.isDark && ConcordTheme.usesUpstreamDefaultPalette) ? ConcordTheme.softFill : Color(.systemGray6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))'
        original = '.background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))'
        assert body.count(changed) == 1, 'Reviewed hostname field palette binding drifted'
        body = body.replace(changed, original, 1)
    assert hashlib.sha256((marker + body).encode()).hexdigest() == expected_hash, name
print('PASS: original protected hashes retained after reversing exactly one reviewed hostname-field colour binding; CA behavior and shared toggle unchanged')
print('PASS: system anchors/chain/SSL/offline, CA-owner routing, lifecycle and persistence wiring')

if args.source_only:
    print('MODE: SOURCE-ONLY. No Swift/Security execution or device/VPN verification claimed.')
    raise SystemExit(0)
if not shutil.which('swiftc'):
    raise SystemExit('ERROR: swiftc required; use --source-only explicitly for limited source checks')

HARNESS = r'''
private enum ProbeError: Error { case failed }
@main private struct TrustTests {
    @MainActor static func main() async throws {
        let a = String(repeating: "a1", count: 32)
        let b = String(repeating: "b2", count: 32)
        let separated = stride(from: 0, to: a.count, by: 2).map { i in
            let start = a.index(a.startIndex, offsetBy: i)
            return String(a[start..<a.index(start, offsetBy: 2)]).uppercased()
        }.joined(separator: ":")
        precondition(MitmTrustIdentity.matches(a, " \n" + separated + "\n"))
        precondition(!MitmTrustIdentity.matches("", ""))
        precondition(!MitmTrustIdentity.matches(a, b))
        precondition(!MitmTrustIdentity.unchanged(before: a, after: b, expected: a))
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let history = MitmCATrustRecord(fingerprint: a, isTrusted: true, checkedAt: date)
        let negative = MitmTrustResult(state: .notTrusted, fingerprint: a, message: "negative")
        let positive = MitmTrustResult(state: .trusted, fingerprint: a, message: "positive")
        let unknown = MitmTrustResult.unavailable("暂时无法检测", fingerprint: a)
        precondition(positive.recordableVerdict(currentFingerprint: a) == true)
        precondition(negative.recordableVerdict(currentFingerprint: a) == false)
        precondition(positive.recordableVerdict(currentFingerprint: b) == nil)
        precondition(unknown.recordableVerdict(currentFingerprint: a) == nil)
        let kept = MitmCATrustRecord.applying(nil, testedFingerprint: a,
                       currentFingerprint: a, previous: history)
        precondition(kept == history)
        let stale = MitmCATrustRecord.applying(true, testedFingerprint: a,
                       currentFingerprint: b, previous: history)
        precondition(stale == nil)
        let shown = MitmTrustPresentation(currentFingerprint: a, result: unknown, history: history)
        precondition(shown.title == "本次检测未完成" && !shown.isTrusted)
        precondition(shown.detail!.contains("上次检查：已信任"))
        let other = MitmTrustPresentation(currentFingerprint: b, result: unknown, history: history)
        precondition(!(other.detail?.contains("上次检查：已信任") ?? false))
        let denied = MitmTrustPresentation(currentFingerprint: a, result: negative, history: history)
        precondition(denied.title == "未受系统信任" && !denied.isTrusted)
        precondition(MitmTrustPresentation(currentFingerprint: a, result: positive, history: nil).isTrusted)
        precondition(MitmRunningCAIdentity.message(currentFingerprint: a, runningFingerprint: a) == nil)
        precondition(MitmRunningCAIdentity.message(currentFingerprint: a, runningFingerprint: b)!.contains("重启 VPN"))
        precondition(MitmRunningCAIdentity.message(currentFingerprint: a, runningFingerprint: nil)!.contains("无法确认"))
        precondition(!MitmTrustGate.shouldApply(enabled: true, beforeTLS: true, beforeFingerprint: a,
                                               afterTLS: true, afterFingerprint: a))
        precondition(MitmTrustGate.shouldApply(enabled: true, beforeTLS: false, beforeFingerprint: "",
                                              afterTLS: true, afterFingerprint: a))
        precondition(!MitmTrustGate.shouldApply(enabled: false, beforeTLS: false, beforeFingerprint: "",
                                               afterTLS: true, afterFingerprint: a))
        let ca = MitmTrustCA(fingerprint: a, pem: "test-ca")
        var reads = 0
        var evaluated = false
        let changed = await MitmTrustProbe.run(expectedFingerprint: a, readCA: {
            reads += 1
            return MitmTrustCA(fingerprint: reads == 1 ? a : b, pem: "test-ca")
        }, issueLeaf: { "leaf" }, evaluate: { _, _ in evaluated = true; return positive })
        precondition(changed.state == .unavailable && !evaluated && reads == 2)
        reads = 0
        let changedDuringEvaluation = await MitmTrustProbe.run(expectedFingerprint: a, readCA: {
            reads += 1
            return MitmTrustCA(fingerprint: reads < 3 ? a : b, pem: "test-ca")
        }, issueLeaf: { "leaf" }, evaluate: { _, _ in positive })
        precondition(changedDuringEvaluation.state == .unavailable && reads == 3)
        let issueError = await MitmTrustProbe.run(expectedFingerprint: a, readCA: { ca },
            issueLeaf: { throw ProbeError.failed }, evaluate: { _, _ in fatalError("not reached") })
        precondition(issueError.state == .unavailable && issueError.fingerprint == a)
        let readError = await MitmTrustProbe.run(expectedFingerprint: a,
            readCA: { throw ProbeError.failed }, issueLeaf: { fatalError("not reached") },
            evaluate: { _, _ in fatalError("not reached") })
        precondition(readError.state == .unavailable)
        let noCA = await MitmTrustProbe.run(expectedFingerprint: nil, readCA: { nil },
            issueLeaf: { fatalError("must not generate") }, evaluate: { _, _ in fatalError("not reached") })
        precondition(noCA.state == .noCertificate)
        let disappeared = await MitmTrustProbe.run(expectedFingerprint: a, readCA: { nil },
            issueLeaf: { fatalError("not reached") }, evaluate: { _, _ in fatalError("not reached") })
        precondition(disappeared.state == .unavailable)
        // VPN is deliberately not an input: identical identity/leaf produces
        // identical verdict with either simulated caller lifecycle state.
        for _ in [false, true, false] {
            let result = await MitmTrustProbe.run(expectedFingerprint: a, readCA: { ca },
                issueLeaf: { "leaf" }, evaluate: { _, _ in positive })
            precondition(result == positive)
        }
        print("PASS: production Swift identity, stale-result fence, read/issue failures, four-state presentation and matching history")
SECURITY_CALL
    }
}
'''

SECURITY_CALL = r'''
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        func pem(_ name: String) throws -> String {
            try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
        }
        let root = try pem("ca.pem"), wrongRoot = try pem("other.pem"), leaf = try pem("leaf.pem")
        let fingerprint = MitmSystemTrustEvaluator.fingerprint(caPEM: root)!
        let normal = MitmSystemTrustEvaluator.evaluate(leafPEM: leaf, caPEM: root,
                         expectedFingerprint: fingerprint)
        precondition(normal.state == .notTrusted, "Fresh random CA must not be installed/trusted on runner")
        precondition(normal.fingerprint == fingerprint)
        // A successful private-anchor preflight MUST NOT yield trusted.
        let again = MitmSystemTrustEvaluator.evaluate(leafPEM: leaf, caPEM: root,
                         expectedFingerprint: fingerprint)
        precondition(again.state == .notTrusted)
        let wrong = MitmSystemTrustEvaluator.evaluate(leafPEM: leaf, caPEM: wrongRoot,
                        expectedFingerprint: MitmSystemTrustEvaluator.fingerprint(caPEM: wrongRoot)!)
        precondition(wrong.state == .unavailable)
        let bad = MitmSystemTrustEvaluator.evaluate(leafPEM: "broken", caPEM: root,
                        expectedFingerprint: fingerprint)
        precondition(bad.state == .unavailable)
        let badCA = MitmSystemTrustEvaluator.evaluate(leafPEM: leaf, caPEM: "broken",
                        expectedFingerprint: fingerprint)
        precondition(badCA.state == .unavailable)
        let wrongMetadata = MitmSystemTrustEvaluator.evaluate(leafPEM: leaf, caPEM: root,
                        expectedFingerprint: b)
        precondition(wrongMetadata.state == .unavailable)
        let wrongHost = MitmSystemTrustEvaluator.evaluate(leafPEM: try pem("wrong-host.pem"), caPEM: root,
                        expectedFingerprint: fingerprint)
        precondition(wrongHost.state == .unavailable)
        let corrupted = MitmSystemTrustEvaluator.evaluate(leafPEM: try pem("bad-signature.pem"), caPEM: root,
                        expectedFingerprint: fingerprint)
        precondition(corrupted.state == .unavailable)
        print("PASS: real macOS Security: uninstalled CA negative; wrong CA/metadata/host, corrupt signature, malformed CA/leaf unavailable; no roots installed")
'''


def run(command):
    # OpenSSL progress can contain no user data, but keep output compact and
    # never expose fixture keys. Diagnostics are stderr only on failure.
    completed = subprocess.run(command, capture_output=True, text=True)
    if completed.returncode:
        raise RuntimeError(f'{command[0]} failed ({completed.returncode}): {completed.stderr}')
    return completed.stdout


def fixtures(directory):
    if not shutil.which('openssl'):
        raise SystemExit('ERROR: openssl required for temporary macOS Security fixtures')
    def openssl(*arguments):
        return run(['openssl', *map(str, arguments)])
    for name in ['ca', 'other']:
        config = directory / (name + '.cnf')
        config.write_text('[req]\nprompt=no\ndistinguished_name=dn\nx509_extensions=root\n'
                          '[dn]\nCN=Temporary MITM trust regression ' + name + '\n'
                          '[root]\nbasicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign,cRLSign\n')
        openssl('req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-sha256', '-days', '2',
                '-config', config,
                '-keyout', directory / (name + '.key'), '-out', directory / (name + '.pem'))
    for name, host in [('leaf', 'mitm-check.flclash.invalid'), ('wrong-host', 'wrong.invalid')]:
        openssl('req', '-new', '-newkey', 'rsa:2048', '-nodes', '-sha256',
                '-subj', '/CN=' + host, '-keyout', directory / (name + '.key'),
                '-out', directory / (name + '.csr'))
        ext = directory / (name + '.ext')
        ext.write_text('basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\n'
                       'extendedKeyUsage=serverAuth\nsubjectAltName=DNS:' + host + '\n')
        openssl('x509', '-req', '-in', directory / (name + '.csr'), '-CA', directory / 'ca.pem',
                '-CAkey', directory / 'ca.key', '-set_serial', '2' if name == 'leaf' else '3',
                '-days', '1', '-sha256', '-extfile', ext, '-out', directory / (name + '.pem'))
    # Flip a signature byte without breaking DER syntax or changing issuer.
    import base64
    original = (directory / 'leaf.pem').read_text()
    der = bytearray(base64.b64decode(''.join(original.splitlines()[1:-1])))
    der[-1] ^= 1
    encoded = base64.b64encode(der).decode()
    (directory / 'bad-signature.pem').write_text('-----BEGIN CERTIFICATE-----\n' +
        '\n'.join(encoded[i:i + 64] for i in range(0, len(encoded), 64)) + '\n-----END CERTIFICATE-----\n')


with tempfile.TemporaryDirectory(prefix='mitm-ca-trust-') as temporary:
    temp = Path(temporary)
    imports = 'import Foundation\n'
    if sys.platform == 'darwin':
        imports += 'import Security\nimport CryptoKit\n'
        fixtures(temp)
        security_source, calls = security, SECURITY_CALL
    else:
        security_source, calls = '', 'print("SKIP: Security requires macOS; Foundation production helpers executed")'
    source = temp / 'main.swift'
    source.write_text(imports + record + foundation + security_source + HARNESS.replace('SECURITY_CALL', calls))
    binary = temp / 'test-mitm-ca-trust'
    run(['swiftc', '-parse-as-library', str(source), '-o', str(binary)])
    print(run([str(binary), str(temp)]), end='')
print('PASS: production Swift compiled and executed; temporary fixture directory removed')
