#!/usr/bin/env python3
"""Compile/execute extracted production CA helpers with real temporary CAs.

Normal macOS CI requires swiftc, Security, CryptoKit and openssl. --source-only
is explicitly NON-COMPILING and never claims real cryptographic execution.
All fixtures are generated inside a disposable directory; no user CA, App Group
or system trust settings are accessed, and no private key is printed.
"""
from pathlib import Path
import argparse
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--source-only', action='store_true')
args = p.parse_args()
settings = (ROOT / 'ConcordiOS/Models/SettingsStore.swift').read_text()
core = (ROOT / 'ConcordiOS/Models/AppCore.swift').read_text()

def block(source, name):
    start, end = '// BEGIN ' + name, '// END ' + name
    assert source.count(start) == source.count(end) == 1, name
    return source.split(start, 1)[1].split(end, 1)[0]

record = block(settings, 'MITM_CA_TRUST_RECORD')
sync = block(core, 'MITM_CA_FILE_SYNC')
for token in ['func mitmTrustRecord(for fingerprint: String)',
              'func recordMitmTrust(isTrusted: Bool, fingerprint: String)',
              'func clearMitmTrustRecord()', 'record.matches(fingerprint)',
              'func ensureMitmCertificate(regenerate: Bool = false)',
              'mitmTrustRecord(for: mitmCaFingerprint)?.isTrusted == true']:
    assert token in settings, token
assert 'get { UserDefaults.standard.bool(forKey: "ConcordiOS.mitmCaTrustReady") }' not in settings
assert 'sourceMtime' not in sync and 'sourceSize' not in sync
assert 'try Data(contentsOf: destination) == data' in sync
assert '.posixPermissions: 0o600' in sync and 'written.reversed()' in sync
assert 'validatePair: PairValidator' in sync
assert 'validatePair: MitmCAFileSync.validateCertificatePair' in core
assert sync.count('try validatePair(pair[1], pair[0])') == 2
assert sync.index('try validatePair(pair[1], pair[0])') < sync.index('try publish(pair, to: app')
assert 'SecKeyVerifySignature' in sync and 'P256.Signing.PrivateKey(derRepresentation:' in sync
assert 'SecKeyCreateSignature' in sync and 'SecCertificateCopyKey' in sync
assert 'if rollbackFailed' in sync
assert 'if let pending = openingMitmSession' in core
assert 'private func openMitmSession() async throws' in core
opening = core.split('private func openMitmSession() async throws', 1)[1].split('// MARK: MITM CA', 1)[0]
assert opening.index('Self.mirrorCAFiles()') < opening.index('"core.init"')
assert '"config.apply"' not in opening and '"engine.start"' not in opening
print('PASS: SOURCE CONTRACTS ONLY: fingerprint-bound records, mandatory real pair validator, checked rollback and bare-session single-flight')
if args.source_only:
    print('LIMITATION: SOURCE-ONLY; NO Swift compile, cryptographic execution, CA fixture generation, system trust evaluation or device execution')
    raise SystemExit(0)
compiler, openssl = shutil.which('swiftc'), shutil.which('openssl')
if not compiler or not openssl:
    raise SystemExit('swiftc + macOS Security/CryptoKit + openssl required; --source-only is non-compiling')

# Quiet commands never expose PEM/key bytes (even if fixture generation fails).
def command(argv):
    result = subprocess.run(argv, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if result.returncode:
        raise RuntimeError('fixture/compile operation failed: ' + argv[0] + ' (exit ' + str(result.returncode) + ')')

tests = r'''
func check(_ value: Bool, _ why: String) { if !value { fatalError(why) } }
let a = String(repeating: "a", count: 64), b = String(repeating: "b", count: 64)
let colonA = Array(repeating: "AA", count: 32).joined(separator: ":")
check(MitmCATrustRecord.normalizedFingerprint(colonA) == a, "fingerprint normalization")
check(MitmCATrustRecord.normalizedFingerprint("invalid") == "", "invalid fingerprint refused")
let acceptedA = MitmCATrustRecord.applying(true, testedFingerprint: a, currentFingerprint: a, previous: nil)!
check(MitmCATrustRecord.applying(nil, testedFingerprint: a, currentFingerprint: a, previous: acceptedA) == acceptedA, "unknown preserves A history")
check(MitmCATrustRecord.applying(nil, testedFingerprint: b, currentFingerprint: b, previous: acceptedA) == nil, "B never inherits A")
check(MitmCATrustRecord.applying(true, testedFingerprint: a, currentFingerprint: b, previous: nil) == nil, "late A cannot trust B")
let rejected = MitmCATrustRecord.applying(false, testedFingerprint: a, currentFingerprint: a, previous: acceptedA)!
check(!rejected.isTrusted, "actual rejection revokes permission")
let encoded = try JSONEncoder().encode(acceptedA)
check(try JSONDecoder().decode(MitmCATrustRecord.self, from: encoded) == acceptedA, "identity/verdict coding")
let fm = FileManager.default
let root = URL(fileURLWithPath: CommandLine.arguments[1])
func home(_ name: String) -> URL { root.appendingPathComponent(name) }
func file(_ h: URL, _ n: String) -> URL { h.appendingPathComponent("mitm").appendingPathComponent(n) }
func bytes(_ h: URL, _ n: String) throws -> Data { try Data(contentsOf: file(h,n)) }
func put(_ h: URL, _ n: String, _ value: Data) throws {
    let url = file(h,n)
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try value.write(to: url, options: .atomic)
}
func seed(_ destination: URL, _ fixture: String) throws {
    for name in ["ca.key", "ca.crt"] { try put(destination, name, Data(contentsOf: home(fixture).appendingPathComponent(name))) }
}
func syncCA(_ app: URL, _ tunnel: URL, fail: Bool = false) -> MitmCAFileSync.Outcome {
    MitmCAFileSync.synchronize(appHome: app, tunnelHome: tunnel,
        validatePair: MitmCAFileSync.validateCertificatePair,
        beforeWrite: { name in if fail && name == "ca.crt" { throw NSError(domain: "injected", code: 1) } })
}
func identical(_ h: URL, _ fixture: String) throws -> Bool {
    for n in ["ca.key", "ca.crt"] {
        if try bytes(h,n) != Data(contentsOf: home(fixture).appendingPathComponent(n)) { return false }
    }
    return true
}
for fixture in ["ecA", "ecB", "rsaA"] {
    try MitmCAFileSync.validateCertificatePair(certificate: Data(contentsOf: home(fixture).appendingPathComponent("ca.crt")), privateKey: Data(contentsOf: home(fixture).appendingPathComponent("ca.key")))
}
let app = home("app"), tunnel = home("tunnel")
check(!syncCA(app,tunnel).hasFailures, "empty homes neither generate nor fail")
try seed(app,"ecA"); try seed(tunnel,"ecB")
// Force same certificate/key file sizes with legal PEM trailing whitespace.
for n in ["ca.key", "ca.crt"] {
    var source = try bytes(app,n), target = try bytes(tunnel,n)
    let size = max(source.count,target.count)
    source.append(Data(repeating: 0x0a, count: size-source.count))
    target.append(Data(repeating: 0x0a, count: size-target.count))
    try put(app,n,source); try put(tunnel,n,target)
    try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 86400)], ofItemAtPath: file(tunnel,n).path)
}
check(syncCA(app,tunnel).changed, "same-size newer target replaced by bytes")
for n in ["ca.key", "ca.crt"] { check(try bytes(app,n) == bytes(tunnel,n), "canonical bytes copied") }
check(!syncCA(app,tunnel).changed, "idempotent")
let permissions = try fm.attributesOfItem(atPath: file(tunnel,"ca.key").path)[.posixPermissions] as! NSNumber
check(permissions.intValue & 0o777 == 0o600, "private key permissions")
'''
tests += r'''
let backups = try fm.contentsOfDirectory(at: tunnel.appendingPathComponent("mitm"), includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix(".ca-previous-") }
check(backups.count == 1, "replaced complete old identity privately preserved")
for n in ["ca.key", "ca.crt"] {
    var expected = try Data(contentsOf: home("ecB").appendingPathComponent(n))
    let size = try bytes(app,n).count
    expected.append(Data(repeating: 0x0a, count: size-expected.count))
    check(try Data(contentsOf: backups[0].appendingPathComponent(n)) == expected, "backup retained old pair bytes")
}
let backupMode = try fm.attributesOfItem(atPath: backups[0].path)[.posixPermissions] as! NSNumber
let backupKeyMode = try fm.attributesOfItem(atPath: backups[0].appendingPathComponent("ca.key").path)[.posixPermissions] as! NSNumber
check(backupMode.intValue & 0o777 == 0o700 && backupKeyMode.intValue & 0o777 == 0o600, "backup private directory/key")
// Simulates upstream renew succeeding at writing key B, then failing at cert A.
let broken = home("broken")
try seed(broken,"ecA")
try put(broken,"ca.key",Data(contentsOf: home("ecB").appendingPathComponent("ca.key")))
let savedKey = try bytes(tunnel,"ca.key"), savedCert = try bytes(tunnel,"ca.crt")
check(syncCA(broken,tunnel).hasFailures, "mismatched source rejected")
check(try bytes(tunnel,"ca.key") == savedKey && bytes(tunnel,"ca.crt") == savedCert, "invalid source never overwrites last valid target")
let badLegacy = home("badLegacy"), empty = home("empty")
try seed(badLegacy,"ecA")
try put(badLegacy,"ca.key",Data(contentsOf: home("ecB").appendingPathComponent("ca.key")))
check(syncCA(empty,badLegacy).hasFailures, "invalid legacy source not restored")
check(!fm.fileExists(atPath: file(empty,"ca.key").path) && !fm.fileExists(atPath: file(empty,"ca.crt").path), "bad recovery leaves empty destination empty")
let recovered = home("recovered")
check(!syncCA(recovered,tunnel).hasFailures, "real legacy pair recovered")
check(try bytes(recovered,"ca.key") == savedKey && bytes(recovered,"ca.crt") == savedCert, "recovery preserves identity")
let failedRecovery = home("failedRecovery")
check(syncCA(failedRecovery,tunnel,fail: true).hasFailures, "second recovery write fails")
check(!fm.fileExists(atPath: file(failedRecovery,"ca.key").path) && !fm.fileExists(atPath: file(failedRecovery,"ca.crt").path), "failed recovery leaves no half pair")
let replacement = home("replacement")
try seed(replacement,"rsaA")
check(syncCA(replacement,tunnel,fail: true).hasFailures, "second replacement write fails")
check(try bytes(tunnel,"ca.key") == savedKey && bytes(tunnel,"ca.crt") == savedCert, "failed replacement restores both old files")
let backupFailure = MitmCAFileSync.synchronize(appHome: replacement,tunnelHome: tunnel,
    validatePair: MitmCAFileSync.validateCertificatePair,
    beforeWrite: { name in if name == "backup" { throw NSError(domain: "backup-fault", code: 1) } })
check(backupFailure.hasFailures, "backup failure aborts replacement")
check(try bytes(tunnel,"ca.key") == savedKey && bytes(tunnel,"ca.crt") == savedCert, "backup failure preserves active old pair")
let partial = home("partial")
try put(partial,"ca.key",Data([1]))
check(syncCA(partial,tunnel).hasFailures, "partial source refused")
let unknown = home("unknown")
try seed(unknown,"ecA"); try put(unknown,"ca.key",Data("not a private key".utf8))
check(syncCA(unknown,tunnel).hasFailures, "unknown key encoding rejected")
let notCA = home("notCA")
try seed(notCA,"leaf")
check(syncCA(notCA,tunnel).hasFailures, "matching non-CA identity rejected")
check(try bytes(tunnel,"ca.key") == savedKey && bytes(tunnel,"ca.crt") == savedCert, "all rejected inputs preserve target")
let copiedRSA = syncCA(replacement,tunnel)
let rsaMatches = try identical(tunnel,"rsaA")
check(!copiedRSA.hasFailures && rsaMatches, "pinned RSA PKCS8 real pair copied")
print("PASS: real production Swift Security/CryptoKit CA pair checks, EC/RSA, mismatch/non-CA/unknown refusal, private backups, byte identity, idempotence and rollback")
'''
with tempfile.TemporaryDirectory(prefix='mitm-ca-identity-') as tmp:
    directory = Path(tmp)
    for fixture, algorithm in [('ecA', 'EC'), ('ecB', 'EC'), ('rsaA', 'RSA'), ('leaf', 'EC')]:
        target = directory / fixture
        target.mkdir(mode=0o700)
        key = target / 'ca.key'
        options = ['-pkeyopt', 'ec_paramgen_curve:P-256'] if algorithm == 'EC' else ['-pkeyopt', 'rsa_keygen_bits:2048']
        command([openssl, 'genpkey', '-algorithm', algorithm, *options, '-out', str(key)])
        key.chmod(0o600)
        constraint = 'CA:FALSE' if fixture == 'leaf' else 'critical,CA:TRUE'
        command([openssl, 'req', '-new', '-x509', '-key', str(key), '-out', str(target / 'ca.crt'),
                 '-days', '2', '-subj', '/CN=Temporary CA Pair Test/' + 'O=Disposable Fixture',
                 '-addext', 'basicConstraints=' + constraint])
    swift, binary = directory / 'main.swift', directory / 'tests'
    swift.write_text('import Foundation\nimport Security\nimport CryptoKit\n' + record + '\n' + sync + '\n' + tests)
    # Compiler diagnostics contain only source/line references, never key bytes.
    subprocess.run([compiler, str(swift), '-o', str(binary)], check=True)
    subprocess.run([str(binary), str(directory)], check=True)
print('LIMITATION: production helpers executed on disposable CAs only; no OS trust switch, tunnel IPC, iOS build or device UI was exercised')
