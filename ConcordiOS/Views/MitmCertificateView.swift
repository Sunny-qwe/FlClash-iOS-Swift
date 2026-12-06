import SwiftUI
import Foundation
import Security
import CryptoKit
import UniformTypeIdentifiers
import UIKit

// MARK: - MITM options (FlClash: mitm.dart MitmOptionsView, "选项")
// TWO sections, as upstream has them (v0.2.234): the certificate
// card (no "CA 证书" header) and the four toggles card, with the
// footer note "只有信任用户证书的应用（多为浏览器）会被解密。" under
// the certificate card. The trust-check section, the capture
// section (抓包 / 重启隧道）, the mitmStatusMessage line, the
// engine-capability note, the install hint/message lines and the
// export confirm dialog are gone (upstream has none of them).
// The "MITM 的改动需重启隧道后生效。" note is back in v0.2.249
// under the toggles card, reworded for the live re-apply (S-P7):
// the switches re-apply live while the VPN runs. Two flagged
// keeps: the
// manual CA-fingerprint field (core `ca-fingerprint`,
// no upstream UI) and the 保留条数 picker (the only UI for the
// capture-entries limit — deleting it would remove the setting
// entirely; it lives as an extra row in the toggles card). The
// enable toggle and the hostname link are NOT here: upstream keeps
// them in the Advanced Config MITM section (advanced.dart), which
// our 进阶配置 MITM card already mirrors. The CA itself must be
// installed and trusted by the user in iOS Settings — the app
// cannot install a trusted CA. The exchange log lives in MitmView
// (reachable from 常规）.
//
// Trust is a verdict about one CA's DER SHA-256 identity, never about
// VPN state or a certificate file's presence. Issuance/setup failures are
// unavailable, not negative system-trust verdicts. iOS cannot distinguish
// an absent system CA from one installed without full trust.

// MARK: - Live re-apply after shared-file changes (S-P5/S-P6/S-P7, v0.2.249)

/// The outcome of re-applying the active config after a page saved
/// a shared file (mitm.json / hosts.json / added-rules.json): the
/// extension merges those files fresh into config.apply's overlay
/// (PacketTunnelProvider.buildApplyOverlay), so a live re-apply
/// picks them up without restarting the tunnel — the same channel
/// OverrideStore.applyOverrides uses for DNS. config.patch has no
/// mitm/hosts/rules fields (core schema at pin 9c417da), so there
/// is no lighter patch for these; the full re-apply IS the live
/// channel. The capture switch rides along too: the extension
/// merges mitm.json's "capture" into config.apply's
/// options.mitmCapture on the live path.
enum LiveApplyOutcome {
    /// The running core re-applied the fresh files: live now.
    case appliedLive
    /// No tunnel is running: the files are saved and the next VPN
    /// start applies them.
    case deferredToNextStart
    /// A tunnel IS running but the live re-apply did not take
    /// (the core rejected it) — offer a tunnel restart.
    case needsRestart
}

/// Re-applies the active config live after a shared-file save.
/// Callers save first, then call this; success and the VPN-off
/// case stay silent (the change just works / applies at the next
/// start, like the DNS pages), and only .needsRestart needs UI —
/// the restart tip below. Uses configApply(profilePath: nil),
/// like applyGeneralToCore / applyDnsSettings, so it also works
/// for custom profiles (whose shared config.yaml IS the applied
/// config); ProfileStore.reapplyActive would fail for those — its
/// profile path is nil for a synthetic .custom profile.
struct LiveApplyAfterSave {
    @MainActor
    static func apply(client: ConcordClient) async -> LiveApplyOutcome {
        guard client.mode == .live else { return .deferredToNextStart }
        guard TunnelManager.shared.isRunning else { return .deferredToNextStart }
        do {
            _ = try await client.configApply(profilePath: nil)
            return .appliedLive
        } catch {
            return .needsRestart
        }
    }

    /// Restarts the tunnel (stop, then start), like the MITM
    /// module switch's restart tip. Returns an error message, or
    /// nil on success.
    @MainActor
    static func restartTunnel() async -> String? {
        await TunnelManager.shared.stop()
        do {
            try await TunnelManager.shared.start()
            return nil
        } catch {
            return "重启 VPN 失败：\(error.localizedDescription)"
        }
    }
}

/// The floating restart tip (the same banner the MITM module
/// switch shows — MitmModulesView's MitmFloatingBanner, which is
/// private to that file): "VPN 相关配置已改动，点击重启", the
/// whole banner tappable to restart the tunnel. Shown only when
/// a live re-apply failed while the VPN is running.
struct LiveApplyRestartBanner: View {
    var isBusy: Bool = false
    var onTap: () -> Void

    var body: some View {
        Button {
            UpstreamHaptics.tap()
            onTap()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("VPN 相关配置已改动，点击重启")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.leading)
                Spacer()
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }
}
// BEGIN MITM TRUST FOUNDATION (compiled verbatim by test_mitm_ca_trust.py)
private enum MitmTrustState: Equatable, Sendable {
    case trusted, notTrusted, unavailable, noCertificate
}

private enum MitmTrustIdentity {
    static func matches(_ first: String?, _ second: String?) -> Bool {
        guard let first, let second else { return false }
        let a = MitmCATrustRecord.normalizedFingerprint(first)
        let b = MitmCATrustRecord.normalizedFingerprint(second)
        return a.count == 64 && a == b
    }

    /// Issuance is asynchronous: an old CA's leaf must never update a new CA.
    static func unchanged(before: String?, after: String?, expected: String?) -> Bool {
        matches(before, after) && matches(before, expected)
    }
}

private struct MitmTrustResult: Equatable, Sendable {
    static let checkHost = "mitm-check.flclash.invalid"
    let state: MitmTrustState
    let fingerprint: String?
    let message: String

    static func unavailable(_ message: String, fingerprint: String?) -> Self {
        Self(state: .unavailable, fingerprint: fingerprint, message: message)
    }

    /// Only actual system evaluation of the CURRENT CA may reach persistence.
    func recordableVerdict(currentFingerprint: String?) -> Bool? {
        guard MitmTrustIdentity.matches(fingerprint, currentFingerprint) else { return nil }
        switch state {
        case .trusted: return true
        case .notTrusted: return false
        case .unavailable, .noCertificate: return nil
        }
    }
}

private struct MitmTrustPresentation {
    let title: String
    let detail: String?
    let isTrusted: Bool

    init(currentFingerprint: String?, result: MitmTrustResult?, history: MitmCATrustRecord?) {
        let sameResult = MitmTrustIdentity.matches(result?.fingerprint, currentFingerprint)
        let sameHistory = MitmTrustIdentity.matches(history?.fingerprint, currentFingerprint)
        let current = sameResult ? result : nil
        if current?.state == .trusted {
            title = "已信任"
            detail = nil
            isTrusted = true
        } else if current?.state == .notTrusted {
            title = "未受系统信任"
            detail = "未安装，或安装后尚未开启完全信任；请在 iOS 设置中确认。"
            isTrusted = false
        } else if currentFingerprint == nil && result?.state == .noCertificate {
            title = "尚未生成证书"
            detail = nil
            isTrusted = false
        } else {
            title = result == nil ? "尚未检测" : "本次检测未完成"
            let reason = current?.message ?? (sameResult ? nil : result?.state == .unavailable ? result?.message : nil)
            if sameHistory, let history {
                let verdict = history.isTrusted ? "已信任" : "未受系统信任"
                let date = history.checkedAt.formatted(date: .abbreviated, time: .shortened)
                detail = "上次检查：\(verdict)（\(date)）。\(reason ?? "本次尚未完成系统检查。")"
            } else {
                detail = reason ?? "尚无此 CA 的有效系统检查结果，请重试。"
            }
            // A historical pass is not a fresh successful check (no green seal).
            isTrusted = false
        }
    }
}
private enum MitmTrustGate {
    static func shouldApply(enabled: Bool, beforeTLS: Bool, beforeFingerprint: String,
                            afterTLS: Bool, afterFingerprint: String) -> Bool {
        enabled && (beforeTLS != afterTLS || beforeFingerprint != afterFingerprint)
    }
}

private enum MitmRunningCAIdentity {
    static func message(currentFingerprint: String?, runningFingerprint: String?) -> String? {
        guard let currentFingerprint, let runningFingerprint,
              !MitmCATrustRecord.normalizedFingerprint(runningFingerprint).isEmpty else {
            return "无法确认运行中 VPN 的 CA 身份；系统信任判定不受此影响。"
        }
        guard MitmTrustIdentity.matches(currentFingerprint, runningFingerprint) else {
            return "运行中的 VPN 仍使用另一张 CA，请重启 VPN 后重试；这不表示当前 CA 未受系统信任。"
        }
        return nil
    }
}

private struct MitmTrustCA: Sendable {
    let fingerprint: String
    let pem: String
}

/// Exercise the real asynchronous identity fence in regression tests, not a
/// Python reimplementation. No caller-supplied failure can become notTrusted.
@MainActor
private enum MitmTrustProbe {
    static func run(expectedFingerprint: String?,
                    readCA: () async throws -> MitmTrustCA?,
                    issueLeaf: () async throws -> String,
                    evaluate: (String, MitmTrustCA) async -> MitmTrustResult) async -> MitmTrustResult {
        var testedFingerprint = expectedFingerprint
        do {
            guard let before = try await readCA() else {
                if expectedFingerprint != nil {
                    return .unavailable("无法检测：读取期间 CA 已改变", fingerprint: expectedFingerprint)
                }
                return MitmTrustResult(state: .noCertificate, fingerprint: nil, message: "尚未生成 CA 证书")
            }
            let expected = expectedFingerprint ?? before.fingerprint
            testedFingerprint = expected
            guard MitmTrustIdentity.matches(before.fingerprint, expected) else {
                return .unavailable("无法检测：CA 已改变，请重试", fingerprint: expected)
            }
            let leaf = try await issueLeaf()
            let after = try await readCA()
            guard MitmTrustIdentity.unchanged(before: before.fingerprint,
                                              after: after?.fingerprint, expected: expected) else {
                return .unavailable("无法检测：签发期间 CA 已改变，已丢弃旧结果", fingerprint: expected)
            }
            let result = await evaluate(leaf, before)
            let final = try await readCA()
            guard MitmTrustIdentity.unchanged(before: before.fingerprint,
                                              after: final?.fingerprint, expected: expected) else {
                return .unavailable("无法检测：评估期间 CA 已改变，已丢弃旧结果", fingerprint: expected)
            }
            return result
        } catch {
            return .unavailable("无法检测：读取 CA 或签发叶证书未完成，请重试", fingerprint: testedFingerprint)
        }
    }
}
// END MITM TRUST FOUNDATION

// BEGIN MITM TRUST SECURITY (compiled verbatim on macOS; never installs roots)
private enum MitmSystemTrustEvaluator {
    static func fingerprint(caPEM: String) -> String? {
        guard let data = mitmDerData(fromPEM: caPEM),
              SecCertificateCreateWithData(nil, data as CFData) != nil else { return nil }
        let hex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return MitmCATrustRecord.normalizedFingerprint(hex)
    }

    static func evaluate(leafPEM: String, caPEM: String, expectedFingerprint: String) -> MitmTrustResult {
        func unknown(_ message: String) -> MitmTrustResult {
            .unavailable(message, fingerprint: expectedFingerprint)
        }
        guard let leafData = mitmDerData(fromPEM: leafPEM),
              let leaf = SecCertificateCreateWithData(nil, leafData as CFData),
              let caData = mitmDerData(fromPEM: caPEM),
              let ca = SecCertificateCreateWithData(nil, caData as CFData),
              MitmTrustIdentity.matches(fingerprint(caPEM: caPEM), expectedFingerprint) else {
            return unknown("无法检测：证书格式或 CA 指纹不匹配")
        }
        let policy = SecPolicyCreateSSL(true, MitmTrustResult.checkHost as CFString)
        let chain = [leaf, ca] as CFArray
        // PRECHECK ONLY. This anchor proves issuer/hostname/validity, NOT that
        // the user installed or trusted this CA in the system trust store.
        var preflight: SecTrust?
        guard SecTrustCreateWithCertificates(chain, policy, &preflight) == errSecSuccess,
              let preflight,
              SecTrustSetNetworkFetchAllowed(preflight, false) == errSecSuccess,
              SecTrustSetAnchorCertificates(preflight, [ca] as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(preflight, true) == errSecSuccess else {
            return unknown("无法检测：叶证书预检创建失败")
        }
        var preflightError: CFError?
        guard SecTrustEvaluateWithError(preflight, &preflightError),
              chainEndsWithCA(preflight, ca: ca) else {
            return unknown("无法检测：叶证书不属于当前 CA，或主机名、签名、有效期预检失败")
        }
        // An INDEPENDENT trust object with default SYSTEM anchors. Never set
        // custom anchors/anchorsOnly on this object, even after preflight.
        var systemTrust: SecTrust?
        guard SecTrustCreateWithCertificates(chain, policy, &systemTrust) == errSecSuccess,
              let systemTrust,
              SecTrustSetNetworkFetchAllowed(systemTrust, false) == errSecSuccess else {
            return unknown("无法检测：系统信任评估创建失败")
        }
        var systemError: CFError?
        if SecTrustEvaluateWithError(systemTrust, &systemError) {
            guard chainEndsWithCA(systemTrust, ca: ca) else {
                return unknown("无法检测：系统评估的 CA 身份与当前 CA 不一致")
            }
            return MitmTrustResult(state: .trusted, fingerprint: expectedFingerprint,
                                   message: "当前 CA 已受系统信任")
        }
        var verdict = SecTrustResultType.invalid
        guard SecTrustGetTrustResult(systemTrust, &verdict) == errSecSuccess else {
            return unknown("无法检测：读取系统评估结果失败")
        }
        switch verdict {
        case .deny, .recoverableTrustFailure, .fatalTrustFailure:
            return MitmTrustResult(state: .notTrusted, fingerprint: expectedFingerprint,
                                   message: "当前 CA 未受系统信任：未安装或未开启完全信任")
        default:
            return unknown("无法检测：系统未完成有效的信任评估")
        }
    }

    private static func chainEndsWithCA(_ trust: SecTrust, ca: SecCertificate) -> Bool {
        let count = SecTrustGetCertificateCount(trust)
        guard count >= 2, let root = SecTrustGetCertificateAtIndex(trust, count - 1) else { return false }
        return (SecCertificateCopyData(root) as Data) == (SecCertificateCopyData(ca) as Data)
    }
}

/// One PEM certificate only; never accept a bundled/partially decoded identity.
private func mitmDerData(fromPEM pem: String) -> Data? {
    let lines = pem.components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    guard lines.first == "-----BEGIN CERTIFICATE-----",
          lines.last == "-----END CERTIFICATE-----", lines.count > 2 else { return nil }
    let body = lines.dropFirst().dropLast().joined()
    return Data(base64Encoded: body)
}
// END MITM TRUST SECURITY

/// Always read/sign through the same in-app CA owner, VPN on or off.
@MainActor
private func mitmTrustCheckResult(expectedFingerprint: String?) async -> MitmTrustResult {
    do {
        try await AppCore.shared.ensureMitmSession()
        return await MitmTrustProbe.run(expectedFingerprint: expectedFingerprint, readCA: {
            guard let info = try await AppCore.shared.mitmCertificate().certificate else { return nil }
            guard let fingerprint = MitmSystemTrustEvaluator.fingerprint(caPEM: info.pem),
                  MitmTrustIdentity.matches(fingerprint, info.fingerprint) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return MitmTrustCA(fingerprint: fingerprint, pem: info.pem)
        }, issueLeaf: {
            try await AppCore.shared.mitmIssueCertificate(host: MitmTrustResult.checkHost).pem
        }, evaluate: { leaf, ca in
            await Task.detached(priority: .utility) {
                MitmSystemTrustEvaluator.evaluate(leafPEM: leaf, caPEM: ca.pem,
                                                  expectedFingerprint: ca.fingerprint)
            }.value
        })
    } catch {
        return .unavailable("无法检测：应用内核心尚未就绪，请重试", fingerprint: expectedFingerprint)
    }
}

// MARK: - MITM hostname list editor (FlClash: _MitmHostnameView,
// lib/views/config/mitm.dart:682-760)
// One hostname per row in a continuous 24-radius card, with a
// trailing circular checkbox that is always visible (tap it to
// select; the row body taps to edit, or toggles selection while
// selecting). Long-press drag reorders (upstream
// ReorderDragStartListener); swipe-delete is gone; multi-select
// delete asks first. Add / edit is the upstream EntryDialog
// (centred card, one blue 确定 button, inline error, stays open).
// 快速编辑 is a full EditorPage (line numbers, find bar, ⋯ menu,
// save-on-pop with per-line validation). The docked search pill is
// always visible at the bottom. Stored as the comma-joined string
// in SettingsStore.mitmHostnames, exactly as the MITM section read
// it before.

struct MitmHostnameEditorView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @State private var hostnames: [String] = []
    @State private var searchText = ""
    /// The entry dialog's target (nil = add, index = edit), its
    /// text and its inline validation error. The dialog stays open
    /// while the error is set (upstream EntryDialog).
    @State private var showEntryDialog = false
    @State private var entryTarget: Int?
    @State private var entryText = ""
    @State private var entryError: String?
    /// Multi-select delete (upstream ListEditorPage): indices into
    /// `hostnames` of the rows currently selected.
    @State private var isSelecting = false
    @State private var selectedIndices: Set<Int> = []
    @State private var showDeleteConfirm = false
    @State private var showQuickEdit = false
    /// Empty-state entry animation phase (v0.2.234, same shape as
    /// ScriptsView): three-shape loading indicator, then
    /// cross-fade + scale into the illustration + label.
    @State private var emptyPhase: HostnameEmptyPhase = .loading

    private enum HostnameEmptyPhase { case loading, content }

    /// The rows the search shows, as indices into `hostnames`.
    private var visibleIndices: [Int] {
        hostnames.indices.filter {
            searchText.isEmpty || hostnames[$0].localizedCaseInsensitiveContains(searchText)
        }
    }

    /// Drag reorder is only meaningful on the unfiltered list, and
    /// never while selecting (a move shifts indices and would
    /// corrupt the selection).
    private var isReorderAllowed: Bool {
        searchText.isEmpty && !isSelecting
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                if hostnames.isEmpty {
                    hostnameEmptyStateView
                } else {
                    hostnamesListView
                }
            }
            // The docked search pill is ALWAYS visible (upstream
            // ListEditorPage): no top-bar search button, no 取消.
            HostnameDockedSearchBar(text: $searchText)
                .padding(.horizontal, 16)
                .padding(.bottom, ConcordTheme.dockedSearchBottomMargin)
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.dockedSearchContentInset)
        .contentMargins(.top, 40)
        .upstreamNavBar(title: "主机名")
        .concordNavBarBackground()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting {
                    // v0.2.234: bare delete + select-all icons, not
                    // the tonal capsule (upstream selectionActions).
                    // SwellTint stays (G0-3 open) — no de-tint.
                    UpstreamBarButton(systemName: "trash", label: "删除所选") {
                        showDeleteConfirm = true
                    }
                    .disabled(selectedIndices.isEmpty)
                } else {
                    // v0.2.198: tonal pill via tonal: true (painted
                    // inside the label — a background on the Menu
                    // container does not render in a toolbar).
                    // User request, IMG_1509.
                    UpstreamBarButtonMenu(systemName: "plus", label: "添加", tonal: true) {
                        Button {
                            UpstreamHaptics.tap()
                            openAddEntry()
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
            }
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting {
                    UpstreamBarButton(systemName: "checkmark.circle", label: "全选") {
                        toggleSelectAll()
                    }
                }
            }
        }
        .onAppear {
            hostnames = settingsStore.mitmHostnames
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        .onChange(of: hostnames) { _, _ in
            save()
            // A structural change (add / delete / bulk edit /
            // reorder) shifts indices — drop the selection rather
            // than risk deleting the wrong rows. (Selection
            // toggling itself never touches `hostnames`.)
            if !selectedIndices.isEmpty {
                selectedIndices.removeAll()
            }
            if hostnames.isEmpty {
                isSelecting = false
            }
        }
        // Entry animation: while the list is empty, show the
        // loading indicator briefly, then the empty state. The id
        // re-runs the sequence when the list becomes empty (e.g.
        // the last hostname was just deleted).
        .task(id: hostnames.isEmpty) {
            guard hostnames.isEmpty else { return }
            emptyPhase = .loading
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard hostnames.isEmpty else { return }
            emptyPhase = .content
        }
        .navigationDestination(isPresented: $showQuickEdit) {
            MitmHostnameQuickEditorView(
                initialText: hostnames.joined(separator: "\n"),
                onSave: { lines in hostnames = lines }
            )
        }
        .alert("确定删除选中的主机名吗？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) { UpstreamHaptics.tap() }
            Button("删除", role: .destructive) {
                UpstreamHaptics.tap()
                deleteSelected()
            }
        }
        .overlay {
            if showEntryDialog {
                MitmHostnameEntryDialog(
                    title: entryTarget == nil ? "添加" : "编辑",
                    text: $entryText,
                    error: entryError,
                    onSubmit: { commitEntry() },
                    onDismiss: { showEntryDialog = false }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .animation(.easeOut(duration: 0.2), value: showEntryDialog)
    }

    /// Empty state with the upstream entry animation (v0.2.234):
    /// three-shape loading indicator first, then cross-fade +
    /// scale 0.92→1.0 into the illustration + label, slightly
    /// above centre. No description text — "暂无主机名" only.
    private var hostnameEmptyStateView: some View {
        ZStack {
            if emptyPhase == .loading {
                MitmThreeShapeIndicator()
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            } else {
                hostnameEmptyContent
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .animation(.easeOut(duration: 0.25), value: emptyPhase)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var hostnameEmptyContent: some View {
        GeometryReader { geo in
            VStack(spacing: 24) {
                MitmHostnameEmptyIllustration(appeared: emptyPhase == .content)
                Text("暂无主机名")
                    .font(.headline)
                    .offset(y: emptyPhase == .content ? 0 : 12)
                    .opacity(emptyPhase == .content ? 1 : 0)
                    .animation(.easeOut(duration: 0.3).delay(0.1), value: emptyPhase)
            }
            .position(x: geo.size.width / 2, y: geo.size.height * 0.4)
        }
    }

    /// The list, split out so the type-checker solves it on its
    /// own: one continuous 24-radius card (first row top radius,
    /// last row bottom radius, 1pt dividers trailing indent 14).
    private var hostnamesListView: some View {
        List {
            ForEach(visibleIndices, id: \.self) { index in
                HostnameRowView(
                    hostname: hostnames[index],
                    issue: Self.hostnameIssue(hostnames[index]),
                    isSelecting: isSelecting,
                    isSelected: selectedIndices.contains(index),
                    onToggleSelect: { toggleSelection(index) },
                    onEdit: {
                        entryTarget = index
                        entryText = hostnames[index]
                        entryError = nil
                        showEntryDialog = true
                    }
                )
                .listRowBackground(rowBackground(
                    isFirst: index == visibleIndices.first,
                    isLast: index == visibleIndices.last,
                    invalid: Self.hostnameIssue(hostnames[index]) != nil
                ))
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                // Long-press drag reorder (upstream
                // ReorderDragStartListener): the dragged index
                // rides in the payload, so a drop of anything else
                // (e.g. text from another app) is ignored.
                .onDrag {
                    NSItemProvider(object: "concord-hostname-drag:\(index)" as NSString)
                }
                .onDrop(of: [.text], delegate: HostnameReorderDelegate(
                    destinationIndex: index,
                    hostnames: $hostnames,
                    isReorderAllowed: isReorderAllowed,
                    onMoved: save
                ))
            }
        }
        // Drops in the empty space below the last row land at the
        // end of the list (the row delegates above win for drops
        // on a row itself).
        .onDrop(of: [.text], delegate: HostnameReorderDelegate(
            destinationIndex: hostnames.count,
            hostnames: $hostnames,
            isReorderAllowed: isReorderAllowed,
            onMoved: save
        ))
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .scrollContentBackground(.hidden)
        .listStyle(.plain)
        .padding(.horizontal, 16)
    }

    /// The continuous-card row background: 24pt radius on the
    /// outer corners only (first row top, last row bottom). An
    /// invalid row takes the error-container tint instead of the
    /// card fill (upstream SelectedDecorationListItem invalid).
    private func rowBackground(isFirst: Bool, isLast: Bool, invalid: Bool) -> some View {
        UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? 24 : 0,
            bottomLeadingRadius: isLast ? 24 : 0,
            bottomTrailingRadius: isLast ? 24 : 0,
            topTrailingRadius: isFirst ? 24 : 0,
            style: .continuous
        )
        .fill(invalid ? Color.red.opacity(0.08) : ConcordTheme.cardBackground)
    }

    /// The per-line issue for an invalid hostname (upstream
    /// _MitmHostnameView, mitm.dart:665-669: the issue is the row
    /// subtitle, in the error colour); nil when the hostname is
    /// valid. Upstream's text comes from core checkMitmRules, which
    /// our client has no API for — the local wording stays, in the
    /// upstream style.
    static func hostnameIssue(_ value: String) -> String? {
        guard !isValidHostname(value) else { return nil }
        var host = value
        if host.hasPrefix("-") {
            host = String(host.dropFirst())
        }
        if host.hasPrefix("*.") {
            host = String(host.dropFirst(2))
        }
        if host.isEmpty { return "域名不能为空" }
        return "格式不对，应为域名或 *.域名，如 *.example.com"
    }

    private func openAddEntry() {
        entryTarget = nil
        entryText = ""
        entryError = nil
        showEntryDialog = true
    }

    /// Validates the entry dialog's text (upstream
    /// showListEntryDialog: empty / duplicate / invalid). On error
    /// the message shows inline and the dialog STAYS OPEN; on
    /// success the value is committed and the dialog closes.
    private func commitEntry() {
        let value = entryText.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else {
            entryError = "主机名不能为空"
            return
        }
        guard Self.isValidHostname(value) else {
            entryError = "格式不对，应为域名或 *.域名，如 *.example.com"
            return
        }
        guard !hostnames.enumerated().contains(where: { $0.offset != entryTarget && $0.element == value }) else {
            entryError = "主机名当前已存在"
            return
        }
        if let target = entryTarget {
            hostnames[target] = value
        } else {
            hostnames.append(value)
        }
        showEntryDialog = false
        entryTarget = nil
        entryError = nil
    }

    /// Multi-select delete (upstream ListEditorPage): toggle one
    /// row's selection. Tapping a checkbox while not selecting
    /// enters selection mode; deselecting the last row leaves it.
    private func toggleSelection(_ index: Int) {
        if selectedIndices.contains(index) {
            selectedIndices.remove(index)
            if selectedIndices.isEmpty {
                isSelecting = false
            }
        } else {
            selectedIndices.insert(index)
            isSelecting = true
        }
    }

    /// Deletes the selected rows (highest index first, so earlier
    /// indices stay valid) and leaves selection mode.
    private func deleteSelected() {
        guard !selectedIndices.isEmpty else { return }
        for index in selectedIndices.sorted(by: >) {
            guard hostnames.indices.contains(index) else { continue }
            hostnames.remove(at: index)
        }
        selectedIndices.removeAll()
        isSelecting = false
        save()
    }

    /// 全选: selects every visible row; when everything visible is
    /// already selected it clears the selection and exits
    /// selection mode.
    private func toggleSelectAll() {
        if !visibleIndices.isEmpty, Set(visibleIndices).isSubset(of: selectedIndices) {
            selectedIndices.removeAll()
            isSelecting = false
        } else {
            selectedIndices = Set(visibleIndices)
        }
    }

    private func save() {
        settingsStore.mitmHostnames = hostnames.joined(separator: ", ")
        settingsStore.save()
    }

    /// A hostname, optionally with a "*." wildcard prefix and an
    /// optional "-" exclusion prefix.
    static func isValidHostname(_ value: String) -> Bool {
        var host = value
        if host.hasPrefix("-") {
            host = String(host.dropFirst())
        }
        if host.hasPrefix("*.") {
            host = String(host.dropFirst(2))
        }
        guard !host.isEmpty, !host.hasPrefix("."), !host.hasSuffix("."),
              !host.contains("..") else { return false }
        let labels = host.split(separator: ".")
        guard !labels.isEmpty else { return false }
        for label in labels {
            guard !label.isEmpty, label.count <= 63,
                  label.first != "-", label.last != "-",
                  label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else {
                return false
            }
        }
        return true
    }
}

/// One MITM hostname row (upstream _MitmHostnameView,
/// mitm.dart:665-669): the stored value as-is (a leading "-" means
/// excluded), with an invalid line's issue as a footnote subtitle
/// in the error colour. The trailing circular checkbox is ALWAYS
/// visible (48pt target, 18pt box); tapping it toggles selection.
/// Tapping the row body edits it, or toggles selection while
/// selecting. No red trailing icon, no long-press menu (long-press
/// is the drag reorder).
private struct HostnameRowView: View {
    let hostname: String
    let issue: String?
    var isSelecting = false
    var isSelected = false
    var onToggleSelect: (() -> Void)? = nil
    var onEdit: (() -> Void)? = nil

    var body: some View {
        Button(action: {
            if isSelecting {
                onToggleSelect?()
            } else {
                onEdit?()
            }
        }) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(hostname)
                        .foregroundStyle(Color(.label))
                    if let issue {
                        Text(issue)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                Spacer()
                // Upstream Checkbox has no grey fill on press
                // (G0-7): plain style + tap haptic, not Ink. The
                // check itself still draws over 150 ms easeOut
                // (UpstreamAnimatedCheckmark).
                Button(action: {
                    UpstreamHaptics.tap()
                    onToggleSelect?()
                }) {
                    UpstreamAnimatedCheckmark(isSelected: isSelected, kind: .circle, size: 18)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isSelected ? "取消选择 \(hostname)" : "选择 \(hostname)")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
        }
        .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
    }
}

/// The long-press drag reorder target (upstream
/// ReorderDragStartListener + onReorder): dropping the dragged row
/// onto `destinationIndex` moves it there, Flutter convention —
/// when the source sits above the destination the destination
/// shifts down by one after the removal (prototyped in
/// /tmp/mitm_reorder_proto.py). The dragged index rides in the
/// drop payload, so drops of anything else are ignored.
private struct HostnameReorderDelegate: DropDelegate {
    let destinationIndex: Int
    @Binding var hostnames: [String]
    var isReorderAllowed: Bool
    var onMoved: () -> Void

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard isReorderAllowed else { return nil }
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard isReorderAllowed,
              let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { value, _ in
            guard let raw = value as? String,
                  raw.hasPrefix("concord-hostname-drag:"),
                  let from = Int(raw.dropFirst("concord-hostname-drag:".count)) else { return }
            Task { @MainActor in
                guard hostnames.indices.contains(from) else { return }
                var to = min(destinationIndex, hostnames.count)
                if from < to { to -= 1 }
                guard from != to else { return }
                hostnames.move(fromOffsets: IndexSet(integer: from), toOffset: to)
                onMoved()
            }
        }
        return true
    }
}

/// The add / edit dialog (upstream EntryDialog, input.dart:52 +
/// list_edit_view.dart:431): a centred card, title "添加" / "编辑",
/// field hint "主机名", ONE blue full-width 确定 button, no 取消，
/// no message text; the error shows inline under the field and the
/// dialog stays open until the value validates. Scrim tap
/// dismisses (upstream AlertDialog).
private struct MitmHostnameEntryDialog: View {
    var title: String
    @Binding var text: String
    var error: String?
    var onSubmit: () -> Void
    var onDismiss: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }
            VStack(alignment: .leading, spacing: 16) {
                Text(title)
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .center)
                VStack(alignment: .leading, spacing: 6) {
                    TextField("主机名", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($isFocused)
                        .onSubmit { onSubmit() }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background((!ThemeStore.shared.isDark && ConcordTheme.usesUpstreamDefaultPalette) ? ConcordTheme.softFill : Color(.systemGray6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                Button {
                    UpstreamHaptics.tap()
                    onSubmit()
                } label: {
                    Text("确定")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(ConcordTheme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(20)
            .background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, 32)
        }
        .onAppear { isFocused = true }
    }
}

/// The empty-state illustration (v0.2.234, upstream
/// EmptyIllustration): 160pt rounded square, primary 15% fill,
/// blue archive glyph (the resources glyph), 3 blue decorations
/// entering one by one over ~900ms once `appeared` flips.
private struct MitmHostnameEmptyIllustration: View {
    var appeared: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(ConcordTheme.accent.opacity(0.15))
                .frame(width: 160, height: 160)
            Image(systemName: "archivebox.fill")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(ConcordTheme.accent)
            decoration(Circle().fill(ConcordTheme.accent).frame(width: 10, height: 10), offset: CGPoint(x: -96, y: -88), delay: 0.15)
            decoration(Circle().stroke(ConcordTheme.accent, lineWidth: 3).frame(width: 22, height: 22), offset: CGPoint(x: 96, y: -40), delay: 0.3)
            decoration(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(ConcordTheme.accent).frame(width: 20, height: 20), offset: CGPoint(x: -92, y: 88), delay: 0.45)
        }
        .frame(width: 220, height: 220)
    }

    private func decoration<V: View>(_ content: V, offset: CGPoint, delay: Double) -> some View {
        content
            .foregroundStyle(ConcordTheme.accent)
            .offset(x: offset.x, y: offset.y)
            .opacity(appeared ? 1 : 0)
            .scaleEffect(appeared ? 1 : 0.5)
            .animation(.easeOut(duration: 0.3).delay(delay), value: appeared)
    }
}

/// The three-shape loading indicator (upstream entry animation:
/// 1200ms bounce loop, shown when the load runs past 400ms).
/// Same shapes as ScriptsLoadingIndicator (circle, Cookie12Shape,
/// rounded square + dashes).
private struct MitmThreeShapeIndicator: View {
    @State private var bounce = false

    var body: some View {
        HStack(alignment: .top, spacing: 52) {
            ForEach(0..<3) { index in
                VStack(spacing: 12) {
                    shape(for: index)
                        .offset(y: bounce ? -30 : 0)
                        .animation(
                            .timingCurve(0.3, 0, 0.3, 1, duration: 1.2).repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.2),
                            value: bounce
                        )
                    RoundedRectangle(cornerRadius: 3)
                        .fill(ConcordTheme.accent.opacity(0.4))
                        .frame(width: 44, height: 6)
                }
            }
        }
        .frame(width: 160, height: 160)
        .scaleEffect(bounce ? 1 : 0.6)
        .animation(.timingCurve(0.3, 0, 0.3, 1, duration: 0.24), value: bounce)
        .onAppear { bounce = true }
    }

    @ViewBuilder
    private func shape(for index: Int) -> some View {
        switch index {
        case 0:
            Circle()
                .fill(ConcordTheme.accent)
                .frame(width: 40, height: 40)
        case 1:
            Cookie12Shape()
                .fill(ConcordTheme.accent)
                .frame(width: 40, height: 40)
        default:
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(ConcordTheme.accent)
                .frame(width: 40, height: 40)
        }
    }
}

/// The docked search pill (upstream ListEditorPage): always
/// visible at the bottom, 48pt, no 取消 button — a × clears the
/// text (same in-use affordance as the Logs docked search).
private struct HostnameDockedSearchBar: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20))
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
            TextField("搜索", text: $text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($isFocused)
            if !text.isEmpty {
                Button {
                    UpstreamHaptics.tap()
                    text = ""
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .font(.body)
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(ConcordTheme.cardBackground, in: Capsule())
        .shadow(color: ConcordTheme.cardShadow, radius: 8, x: 0, y: 2)
    }
}

// MARK: - Hostname quick edit (FlClash: showListQuickEdit,
// quick_edit.dart:106 — EditorPage, save-on-pop with per-line
// validation). One hostname per line; empty lines are dropped.
// Popping with invalid lines shows the line issues and offers to
// discard; popping with valid changes saves them.

struct MitmHostnameQuickEditorView: View {
    let initialText: String
    var onSave: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @StateObject private var editorController = HostnameEditorController()
    @State private var showFind = false
    @State private var findText = ""
    @State private var findIndex = 0
    @State private var replaceMode = false
    @State private var replaceText = ""
    @State private var findBarPressed = false
    @State private var editorFontSize: CGFloat = 14
    @State private var editorWraps = true
    @State private var showInvalidAlert = false
    /// Set when the user chooses to discard invalid changes, so
    /// the swipe-back auto-save in onDisappear does not resurrect
    /// them.
    @State private var discarded = false

    private var isDirty: Bool { text != initialText }

    init(initialText: String, onSave: @escaping ([String]) -> Void) {
        self.initialText = initialText
        self.onSave = onSave
        _text = State(initialValue: initialText)
    }

    /// Non-empty lines, trimmed, with their 1-based line numbers.
    private var parsedLines: [(line: Int, value: String)] {
        text.components(separatedBy: "\n").enumerated().compactMap { index, raw in
            let value = raw.trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : (line: index + 1, value: value)
        }
    }

    /// Per-line validation issues, in line order (upstream
    /// _throwIssues → lineIssueTip, first BatchInput.maxShownIssues
    /// shown).
    private var lineIssues: [(line: Int, issue: String)] {
        parsedLines.compactMap { entry in
            MitmHostnameEditorView.hostnameIssue(entry.value).map { (line: entry.line, issue: $0) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if showFind {
                findBar
            }
            if replaceMode {
                replaceBar
            }
            HostnameListEditorView(text: $text, fontSize: editorFontSize, wraps: editorWraps, controller: editorController)
        }
        .background(ConcordTheme.pageBackground)
        .contentMargins(.top, 40)
        .upstreamNavBar(title: "主机名")
        .concordNavBarBackground()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButton(systemName: "magnifyingglass", label: "查找") {
                    showFind.toggle()
                    if !showFind { replaceMode = false }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButton(systemName: "checkmark", label: "保存") {
                    attemptSaveAndDismiss()
                }
                .disabled(!isDirty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                editorMoreMenu
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    attemptSaveAndDismiss()
                } label: {
                    Path { path in
                        path.move(to: CGPoint(x: 8, y: 0))
                        path.addLine(to: CGPoint(x: 0, y: 7.5))
                        path.addLine(to: CGPoint(x: 8, y: 15))
                    }
                    .stroke(Color(.label), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .frame(width: 8, height: 15)
                    .frame(width: 44, height: 44)
                    .background(ConcordTheme.cardBackground, in: Circle())
                }
                .buttonStyle(UpstreamInkButtonStyle())
            }
        }
        .alert("无法保存", isPresented: $showInvalidAlert) {
            Button("放弃更改", role: .destructive) {
                UpstreamHaptics.tap()
                discarded = true
                dismiss()
            }
            Button("取消", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text(lineIssues.prefix(5).map { "第 \($0.line) 行：\($0.issue)" }.joined(separator: "\n") + "\n\n放弃这些更改吗？")
        }
        .onDisappear {
            // Swipe-back bypasses the back button: save valid
            // changes the same way a pop would (upstream
            // save-on-pop); invalid text is discarded.
            guard isDirty, !discarded else { return }
            if lineIssues.isEmpty {
                onSave(parsedLines.map(\.value))
            }
        }
    }

    /// The pop path (upstream EditorPage onPop): unchanged → pop;
    /// valid changes → save + pop; invalid lines → show the issues
    /// and let the user discard or stay.
    private func attemptSaveAndDismiss() {
        guard isDirty else {
            dismiss()
            return
        }
        if lineIssues.isEmpty {
            onSave(parsedLines.map(\.value))
            dismiss()
        } else {
            showInvalidAlert = true
        }
    }

    /// The ⋯ menu (upstream editor.dart:376-440): undo / redo /
    /// font size (标准·大·特大) / auto-wrap.
    private var editorMoreMenu: some View {
        UpstreamBarButtonMenu(systemName: "ellipsis", label: "更多") {
            Button {
                UpstreamHaptics.tap()
                editorController.undo()
            } label: {
                Label("撤销", systemImage: "arrow.uturn.backward")
            }
            .disabled(!editorController.canUndo)
            Button {
                UpstreamHaptics.tap()
                editorController.redo()
            } label: {
                Label("重做", systemImage: "arrow.uturn.forward")
            }
            .disabled(!editorController.canRedo)
            Menu("字号") {
                ForEach([("标准", CGFloat(14)), ("大", CGFloat(17)), ("特大", CGFloat(20))], id: \.0) { name, size in
                    Button {
                        UpstreamHaptics.tap()
                        editorFontSize = size
                    } label: {
                        HStack {
                            Text(name)
                            if editorFontSize == size {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
            Toggle("自动换行", isOn: $editorWraps)
                .toggleStyle(UpstreamToggleStyle())
        }
    }

    /// All matches of the find text (case-insensitive, literal).
    private var findMatches: [NSRange] {
        guard !findText.isEmpty else { return [] }
        var out: [NSRange] = []
        var searchFrom = text.startIndex
        while searchFrom < text.endIndex,
              let range = text.range(of: findText, options: [.caseInsensitive], range: searchFrom..<text.endIndex) {
            out.append(NSRange(range, in: text))
            searchFrom = range.upperBound
        }
        return out
    }

    private var findBar: some View {
        HStack(spacing: 8) {
            TextField("查找", text: $findText)
                .font(.footnote.weight(.semibold))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: findText) { _, _ in findIndex = 0; jumpToFindMatch() }
            if !findText.isEmpty {
                Text(findMatches.isEmpty ? "无匹配" : "\(findIndex + 1)/\(findMatches.count)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            // Upstream TonalButtonGroup — the pair is one press
            // unit (SharedPress): either chevron held swells +
            // tints the pair together.
            MergedPressEffect(isPressed: findBarPressed, longestSide: 44) {
                HStack(spacing: 0) {
                    Button { stepFind(by: -1) } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $findBarPressed))
                    .disabled(findMatches.isEmpty)
                    Button { stepFind(by: 1) } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(UpstreamSharedPressButtonStyle(pressed: $findBarPressed))
                    .disabled(findMatches.isEmpty)
                }
            }
            Button {
                UpstreamHaptics.tap()
                replaceMode.toggle()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .foregroundStyle(replaceMode ? ConcordTheme.accent : Color(.label))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("替换")
            Button {
                UpstreamHaptics.tap()
                showFind = false
                replaceMode = false
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(Color(.label))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭查找")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var replaceBar: some View {
        HStack(spacing: 8) {
            TextField("替换为", text: $replaceText)
                .font(.footnote.weight(.semibold))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("替换") {
                replaceCurrentMatch()
            }
            .buttonStyle(UpstreamTintButtonStyle())
            .disabled(findMatches.isEmpty)
            Button("全部替换") {
                replaceAllMatches()
            }
            .buttonStyle(UpstreamTintButtonStyle())
            .disabled(findMatches.isEmpty || findText.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func jumpToFindMatch() {
        guard !findMatches.isEmpty else { return }
        if findIndex >= findMatches.count { findIndex = 0 }
        editorController.select(findMatches[findIndex])
    }

    private func stepFind(by delta: Int) {
        guard !findMatches.isEmpty else { return }
        findIndex = (findIndex + delta + findMatches.count) % findMatches.count
        jumpToFindMatch()
    }

    private func replaceCurrentMatch() {
        guard !findMatches.isEmpty, findIndex < findMatches.count else { return }
        editorController.replace(findMatches[findIndex], with: replaceText)
    }

    private func replaceAllMatches() {
        guard !findText.isEmpty else { return }
        text = text.replacingOccurrences(of: findText, with: replaceText, options: [.caseInsensitive])
        findIndex = 0
    }
}

/// Carries undo/redo + find-jump + replace for
/// HostnameListEditorView through the text view's own undoManager
/// (the same shape as MitmEditorController in MitmModulesView and
/// ScriptEditorController in ScriptsView).
private final class HostnameEditorController: ObservableObject {
    var undoHandler: (() -> Void)?
    var redoHandler: (() -> Void)?
    var selectHandler: ((NSRange) -> Void)?
    var replaceHandler: ((NSRange, String) -> Void)?
    @Published var canUndo = false
    @Published var canRedo = false

    func undo() { undoHandler?() }
    func redo() { redoHandler?() }

    /// Select a range in the text view (find jumps) and scroll it
    /// into view.
    func select(_ range: NSRange) { selectHandler?(range) }

    /// Replace a range with new text, undoably.
    func replace(_ range: NSRange, with replacement: String) { replaceHandler?(range, replacement) }
}

/// A monospace UITextView with a line-number gutter (upstream
/// EditorPage, editor.dart _lineNumberStyle 12pt). The gutter is a
/// subview of the text view, so it scrolls with the text; its rows
/// come from the TextKit 2 layout manager (first fragment of each
/// logical line), so wrapped lines report their real first row.
/// Same shape as YamlEditorView's gutter, without folds or YAML
/// highlighting (hostnames are plain text, one per line).
private struct HostnameListEditorView: UIViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat
    var wraps: Bool
    var controller: HostnameEditorController

    /// Gutter width: numbers right-aligned ending ~30pt, text at
    /// inset 44pt.
    static let gutterWidth: CGFloat = 36

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.spellCheckingType = .no
        textView.backgroundColor = UIColor(ConcordTheme.pageBackground)
        textView.textContainerInset = UIEdgeInsets(top: 8, left: Self.gutterWidth + 8, bottom: 8, right: 16)
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = context.coordinator
        textView.text = text
        context.coordinator.lastAppliedText = text
        applyWrap(textView)
        context.coordinator.lastAppliedWraps = wraps
        context.coordinator.textView = textView
        controller.undoHandler = { [weak textView] in
            guard let textView else { return }
            textView.undoManager?.undo()
            context.coordinator.refreshUndoState(textView)
        }
        controller.redoHandler = { [weak textView] in
            guard let textView else { return }
            textView.undoManager?.redo()
            context.coordinator.refreshUndoState(textView)
        }
        controller.selectHandler = { [weak textView] range in
            guard let textView else { return }
            textView.selectedRange = range
            textView.scrollRangeToVisible(range)
        }
        controller.replaceHandler = { [weak textView] range, replacement in
            guard let textView else { return }
            // UITextInput.replace takes a UITextRange, not an
            // NSRange — convert through the document positions.
            guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
                  let end = textView.position(from: start, offset: range.length),
                  let textRange = textView.textRange(from: start, to: end) else { return }
            textView.replace(textRange, withText: replacement)
            context.coordinator.textViewDidChange(textView)
        }
        context.coordinator.refreshUndoState(textView)
        let gutter = HostnameGutterView()
        gutter.coordinator = context.coordinator
        gutter.frame = CGRect(x: 0, y: 0, width: Self.gutterWidth, height: textView.contentSize.height)
        textView.addSubview(gutter)
        context.coordinator.gutterView = gutter
        context.coordinator.syncGutter(in: textView)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        textView.backgroundColor = UIColor(ConcordTheme.pageBackground)
        if textView.font?.pointSize != fontSize {
            textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
        if context.coordinator.lastAppliedWraps != wraps {
            applyWrap(textView)
            context.coordinator.lastAppliedWraps = wraps
        }
        // External change (load / replace-all): the binding moved
        // without a user edit, so replace the text and keep the
        // caret.
        if context.coordinator.lastAppliedText != text {
            let caret = textView.selectedRange
            textView.text = text
            textView.selectedRange = caret
            context.coordinator.lastAppliedText = text
        }
        context.coordinator.syncGutter(in: textView)
    }

    private func applyWrap(_ textView: UITextView) {
        if wraps {
            textView.textContainer.widthTracksTextView = true
        } else {
            textView.textContainer.widthTracksTextView = false
            textView.textContainer.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: HostnameListEditorView
        var lastAppliedText = ""
        var lastAppliedWraps: Bool?
        weak var textView: UITextView?
        fileprivate weak var gutterView: HostnameGutterView?

        init(_ parent: HostnameListEditorView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            let plain = textView.text ?? ""
            lastAppliedText = plain
            parent.text = plain
            refreshUndoState(textView)
            syncGutter(in: textView)
        }

        func refreshUndoState(_ textView: UITextView) {
            parent.controller.canUndo = textView.undoManager?.canUndo ?? false
            parent.controller.canRedo = textView.undoManager?.canRedo ?? false
        }

        /// Resize the gutter to the content height and redraw it.
        func syncGutter(in textView: UITextView) {
            guard let gutter = gutterView else { return }
            var frame = gutter.frame
            frame.size.height = max(textView.contentSize.height, textView.bounds.height)
            gutter.frame = frame
            gutter.setNeedsDisplay()
        }

        /// Rows the gutter draws: (logical line, first-fragment y).
        /// From the TextKit 2 layout manager, so wrapped lines
        /// report their real first row.
        func gutterRows(in textView: UITextView) -> [(line: Int, y: CGFloat)] {
            guard let layoutManager = textView.textLayoutManager else { return [] }
            let docRange = layoutManager.documentRange
            var rows: [(line: Int, y: CGFloat)] = []
            var seen = Set<Int>()
            let topInset = textView.textContainerInset.top
            layoutManager.enumerateTextLayoutFragments(from: docRange.location, options: [.ensuresLayout, .ensuresExtraLineFragment]) { fragment in
                let y = topInset + fragment.layoutFragmentFrame.minY
                let offset = layoutManager.offset(from: docRange.location, to: fragment.rangeInElement.location)
                let line = lineIndex(at: offset, in: textView)
                guard !seen.contains(line) else { return true }
                seen.insert(line)
                rows.append((line: line, y: y))
                return true
            }
            return rows
        }

        /// Logical line index of a character offset.
        private func lineIndex(at offset: Int, in textView: UITextView) -> Int {
            let display = textView.text ?? ""
            let ns = display as NSString
            let clamped = min(max(offset, 0), ns.length)
            var line = 0
            var idx = 0
            while idx < clamped {
                let found = ns.range(of: "\n", options: [], range: NSRange(location: idx, length: clamped - idx))
                guard found.location != NSNotFound else { break }
                line += 1
                idx = found.location + 1
            }
            return line
        }
    }
}

/// The line-number gutter (v0.2.234). A subview of the UITextView,
/// so it scrolls with the text; 36pt wide, drawn from the
/// coordinator's fragment rows (12pt tabular numbers, upstream
/// editor.dart _lineNumberStyle).
private final class HostnameGutterView: UIView {
    weak var coordinator: HostnameListEditorView.Coordinator?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let coordinator, let textView = coordinator.textView else { return }
        let rows = coordinator.gutterRows(in: textView)
        let font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let color = UIColor.secondaryLabel
        let lineHeight = textView.font?.lineHeight ?? 20
        for row in rows {
            let string = "\(row.line + 1)" as NSString
            let size = string.size(withAttributes: [.font: font])
            let y = row.y + (lineHeight - size.height) / 2
            string.draw(
                at: CGPoint(x: bounds.width - 6 - size.width, y: y),
                withAttributes: [.font: font, .foregroundColor: color]
            )
        }
    }
}

// MARK: - MITM options (FlClash: mitm.dart MitmOptionsView, "选项")
// TWO sections only (v0.2.234): the certificate card (no "CA 证书"
// header) and the four toggles card, with the footer note under
// the certificate card. Certificate first, then the four toggles,
// is upstream's order (mitm.dart). The enable toggle and the
// hostname link are NOT here: upstream keeps them in the Advanced
// Config MITM section (advanced.dart). The video's labels:
// 跳过服务器证书验证, HTTP/2, 本机未信任时也解密.
// No "解密 TLS" toggle (upstream has none — enable IS HTTPS
// decryption, v0.2.137).
struct MitmOptionsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var client: ConcordClient
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var tunnelManager = TunnelManager.shared
    // h2 / decrypt-untrusted live in UserDefaults (@AppStorage in
    // SettingsView too, same keys) — the core reads them via
    // SettingsStore.mitmConfig.
    @AppStorage("ConcordiOS.mitmH2") private var mitmH2 = false
    @AppStorage("ConcordiOS.mitmDecryptUntrusted") private var mitmDecryptUntrusted = false
    /// S-P5/S-P6/S-P7 (v0.2.249): the restart tip, shown only
    /// when a live re-apply failed while the VPN is running —
    /// the same banner the MITM module switch shows.
    @State private var showRestartTip = false
    @State private var isRestartingVpn = false
    @State private var restartError: String?

    @State private var trustResult: MitmTrustResult?
    @State private var isCheckingTrust = false
    @State private var trustRefreshPending = false
    @State private var runningCAIdentityMessage: String?
    @State private var showRegenerateConfirm = false
    @State private var showOldCertAlert = false
    /// The remove-certificate explainer (v0.2.251): the app cannot
    /// delete a system profile, so 移除证书 only explains where to
    /// remove it in Settings.
    @State private var showRemoveCAAlert = false
    @State private var caExportMessage: String?
    @State private var showCAExportAlert = false
    @State private var isInstallingProfile = false
    @State private var isGeneratingCert = false
    @State private var certErrorMessage: String?
    @State private var showCertErrorAlert = false
    @State private var installErrorMessage: String?
    @State private var showInstallErrorAlert = false
    /// The certificate detail alert's subject (nil = closed).
    /// Upstream _showDetails is an alert, not a sheet: title =
    /// subject, message = 有效期至 + SHA-256 fingerprint, with a
    /// 移除 option when the certificate is removable.
    @State private var detailInfo: ConcordCertificateInfo?
    /// Entry animation phase (v0.2.234): three-shape indicator
    /// while the certificate loads, then cross-fade + scale into
    /// the content.
    @State private var optionsPhase: OptionsLoadPhase = .loading

    private enum OptionsLoadPhase { case loading, content }

    /// Blue linear progress at the top while a certificate is
    /// being generated / regenerated / installed (upstream
    /// Scaffold isLoading, mitm.dart:53-73).
    private var isCertBusy: Bool {
        isGeneratingCert || isInstallingProfile
    }

    private var trustPresentation: MitmTrustPresentation {
        let fingerprint = settingsStore.mitmCertificate?.fingerprint
        let history = fingerprint.flatMap { settingsStore.mitmTrustRecord(for: $0) }
        return MitmTrustPresentation(currentFingerprint: fingerprint,
                                     result: trustResult, history: history)
    }

    private var trustStatusText: String { trustPresentation.title }

    /// This action only explains manual removal; file presence is never
    /// evidence of installation in iOS's system certificate store.
    private var certDetailRemovable: Bool { settingsStore.mitmCertificate != nil }

    var body: some View {
        VStack(spacing: 0) {
            if isCertBusy {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(ConcordTheme.accent)
                    .frame(height: 2)
            }
            Group {
                if optionsPhase == .loading {
                    MitmThreeShapeIndicator()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                } else {
                    optionsContent
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .animation(.easeOut(duration: 0.25), value: optionsPhase)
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
        .upstreamNavBar(title: "选项")
        .concordNavBarBackground()
        .task {
            await refreshAndCheckTrust()
            // Entry animation hold (same 600ms as the Scripts empty
            // state): the indicator shows, then the content fades
            // and scales in.
            try? await Task.sleep(nanoseconds: 600_000_000)
            optionsPhase = .content
        }
        // Returning from Settings must check even with the VPN OFF.
        // Actual running changes use the same coalesced path, not polling.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await refreshAndCheckTrust() }
        }
        .onChange(of: tunnelManager.status) { _, status in
            if status != .connected { runningCAIdentityMessage = nil }
            guard scenePhase == .active else { return }
            Task { await refreshAndCheckTrust() }
        }
        .alert("重新生成证书", isPresented: $showRegenerateConfirm) {
            Button("重新生成", role: .destructive) {
                UpstreamHaptics.tap()
                Task { await regenerateCertificate() }
            }
            Button("取消", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            // Upstream regenerateCertificateTip (l10n_zh).
            Text("新证书会替换应用当前的 CA；应用不能移除 iOS 系统里的旧 CA。请自行在「设置 → 通用 → VPN 与设备管理」移除旧描述文件，并安装、完全信任新 CA。其他设备也需要重新安装。")
        }
        .alert("提示", isPresented: $showOldCertAlert) {
            Button("好", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text("旧 CA 还留在 iPhone「设置 → 通用 → VPN 与设备管理」里，请先删掉旧的，再安装并完全信任新的 CA，否则 HTTPS 解密会失败。")
        }
        .alert("移除证书", isPresented: $showRemoveCAAlert) {
            Button("好", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text("应用不能删除系统里的证书描述文件。请到 iPhone「设置 → 通用 → VPN 与设备管理」里删掉 FlClash 描述文件；需要全新证书时，点「重新生成证书」。")
        }
        .alert("导出证书", isPresented: $showCAExportAlert) {
            Button("好", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text(caExportMessage ?? "CA 证书已保存。")
        }
        .alert("生成证书失败", isPresented: $showCertErrorAlert) {
            Button("好", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text(certErrorMessage ?? "生成证书失败，请重试")
        }
        .alert("安装失败", isPresented: $showInstallErrorAlert) {
            Button("好", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text(installErrorMessage ?? "打不开分享面板。")
        }
        .alert("重启失败", isPresented: Binding(
            get: { restartError != nil },
            set: { if !$0 { restartError = nil } }
        )) {
            Button("好", role: .cancel) { UpstreamHaptics.tap() }
        } message: {
            Text(restartError ?? "")
        }
        .alert(detailInfo?.subject ?? "", isPresented: Binding(
            get: { detailInfo != nil },
            set: { if !$0 { detailInfo = nil } }
        ), presenting: detailInfo) { info in
            if certDetailRemovable {
                Button("移除证书", role: .destructive) {
                    UpstreamHaptics.tap()
                    detailInfo = nil
                    deleteCA()
                }
            }
            Button("关闭", role: .cancel) { UpstreamHaptics.tap() }
        } message: { info in
            Text("有效期至 \(info.notAfter)\n\nSHA-256\n\(info.fingerprint)")
        }
    }

    private var optionsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    caCertificateSection
                    if let message = runningCAIdentityMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(Color.orange)
                            .padding(.leading, 16)
                    }
                    // Upstream _certificateTip footer (Android
                    // wording, mitm.dart): only apps that trust
                    // user certificates — mostly browsers — are
                    // decrypted.
                    Text("只有信任用户证书的应用（多为浏览器）会被解密。")
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.leading, 16)
                }
                mitmTogglesSection
                // S-P7 (v0.2.249): the "MITM 的改动需重启隧道后生效。"
                // note, deleted with the capture section in v0.2.234,
                // restored with the live-apply wording — the four
                // switches + 保留条数 re-apply live while the VPN
                // runs, and apply at the next start when it is off.
                Text("VPN 运行时改动立即生效；VPN 关闭时，下次启动生效。")
                    .font(.footnote)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    .padding(.leading, 16)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
    }

    /// One padded row inside an UpstreamCardSection (v0.2.159):
    /// 16pt horizontal, 10pt vertical, 56pt minimum height.
    private func cardRow<Row: View>(_ row: Row) -> some View {
        row
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
    }

    /// The four MITM toggles, in upstream order (mitm.dart:474-530):
    /// 跳过服务器证书验证 / 阻止 QUIC / HTTP/2 / 本机未信任时也解密.
    /// Upstream never greys them — the `!mitmAvailable` disable is
    /// gone. The 保留条数 picker is a flagged keep (the only UI for
    /// the capture-entries limit): the whole row is an Ink Button
    /// with the Picker inside the label, so only the value area
    /// opens the menu (常规 UpstreamPickerRow pattern).
    @ViewBuilder
    private var mitmTogglesSection: some View {
        UpstreamCardSection(header: nil) {
            cardRow(
                Toggle("跳过服务器证书验证", isOn: $settingsStore.mitmSkipServerCertVerify)
                    .toggleStyle(UpstreamToggleStyle())
                    .onChange(of: settingsStore.mitmSkipServerCertVerify) { _, _ in saveMitmOptions() }
            )
            UpstreamDivider(leading: 16)
            cardRow(
                Toggle("阻止 QUIC", isOn: $settingsStore.mitmAutoQuicBlock)
                    .toggleStyle(UpstreamToggleStyle())
                    .onChange(of: settingsStore.mitmAutoQuicBlock) { _, _ in saveMitmOptions() }
            )
            UpstreamDivider(leading: 16)
            cardRow(
                Toggle("HTTP/2", isOn: $mitmH2)
                    .toggleStyle(UpstreamToggleStyle())
                    .onChange(of: mitmH2) { _, _ in saveMitmOptions() }
            )
            UpstreamDivider(leading: 16)
            cardRow(
                Toggle("本机未信任时也解密", isOn: $mitmDecryptUntrusted)
                    .toggleStyle(UpstreamToggleStyle())
                    .onChange(of: mitmDecryptUntrusted) { _, _ in saveMitmOptions() }
            )
            UpstreamDivider(leading: 16)
            Button(action: {}) {
                UpstreamPickerRow(title: "保留条数", selection: $settingsStore.mitmCaptureEntries) {
                    ForEach([128, 500, 1000, 2000, 5000, 10000, 20000], id: \.self) { value in
                        Text("\(value) 条").tag(value)
                    }
                }
                .onChange(of: settingsStore.mitmCaptureEntries) { _, _ in saveMitmOptions() }
            }
            .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24, revealDelay: .milliseconds(150)))
        }
    }

    /// Saves mitm.json, then re-applies live when the tunnel is
    /// running (S-P6/S-P7): the extension merges the fresh
    /// mitm.json into config.apply's overlay. Success and the
    /// VPN-off case stay silent; a failed live apply shows the
    /// restart tip instead of silently doing nothing.
    private func saveMitmOptions() {
        settingsStore.save()
        Task { await liveApplyAfterSave() }
    }

    /// Re-applies after a save; shows the restart tip only when
    /// the tunnel is running and the live apply did not take.
    private func liveApplyAfterSave() async {
        if await LiveApplyAfterSave.apply(client: client) == .needsRestart {
            showRestartTip = true
        }
    }

    /// Generation can revoke the OLD CA's gate before the next trust probe
    /// starts. Apply that actual change too, rather than losing its baseline.
    @MainActor
    private func liveApplyTrustGateChange(from previous: MitmConfig) async {
        let current = settingsStore.mitmConfig
        guard MitmTrustGate.shouldApply(enabled: current.enable,
              beforeTLS: previous.decryptTls, beforeFingerprint: previous.caFingerprint,
              afterTLS: current.decryptTls, afterFingerprint: current.caFingerprint) else { return }
        await liveApplyAfterSave()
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

    /// The CA glyph colour (upstream mitm.dart:376-389 _trustGlyph):
    /// green when the CA is installed and fully trusted, red only
    /// when the trust check itself errored, grey otherwise (not
    /// installed / not fully trusted / not yet checked). The glyph
    /// itself stays `checkmark.seal` at 32pt — SF has no
    /// `certificate` symbol (no such glyph anywhere in the tree),
    /// so the name cannot be matched exactly.
    private var certGlyphColor: Color {
        guard settingsStore.mitmCertificate != nil else { return ConcordTheme.onSurfaceVariant }
        if trustPresentation.isTrusted { return .green }
        if trustResult?.state == .unavailable { return .orange }
        return ConcordTheme.onSurfaceVariant
    }

    /// The certificate card (upstream mitm.dart _certificateItems):
    /// with a CA, the certificate row (tap installs when not ready,
    /// else shows the detail alert; long-press exports) and the
    /// red 重新生成证书 row, which only exists while a CA exists;
    /// without a CA, the 生成证书 row. The trusted-fingerprint
    /// field is a flagged keep (core-supported, no upstream UI).
    /// There is no separate install row: installing is tapping the
    /// certificate row, as upstream does.
    @ViewBuilder
    private var caCertificateSection: some View {
        UpstreamCardSection(header: nil) {
            if let info = settingsStore.mitmCertificate {
                cardRow(
                    Button {
                        if trustPresentation.isTrusted {
                            detailInfo = info
                        } else {
                            installProfile()
                        }
                    } label: {
                        HStack(spacing: 12) {
                            // Upstream _trustGlyph is 32pt
                            // (mitm.dart:376-389); the video's CA
                            // icon is a green certificate with a
                            // ribbon seal and SF has no equivalent
                            // — checkmark.seal is the closest honest
                            // approximation.
                            Image(systemName: "checkmark.seal")
                                .font(.system(size: 32, weight: .semibold))
                                .foregroundStyle(certGlyphColor)
                                .frame(width: 36, height: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(info.subject)
                                    .font(.body)
                                    .foregroundStyle(Color(.label))
                                Text(trustStatusText)
                                    .font(.subheadline)
                                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                                if let message = trustPresentation.detail {
                                    Text(message)
                                        .font(.footnote)
                                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                                }
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24))
                    .contextMenu {
                        Button {
                            UpstreamHaptics.tap()
                            detailInfo = info
                        } label: {
                            Label("证书详情", systemImage: "info.circle")
                        }
                        Button {
                            Task { await refreshAndCheckTrust() }
                        } label: {
                            Label("重新检测信任", systemImage: "arrow.clockwise")
                        }
                        Button {
                            UpstreamHaptics.tap()
                            exportCA(pem: info.pem)
                        } label: {
                            Label("导出证书", systemImage: "square.and.arrow.up")
                        }
                    }
                )
                UpstreamDivider(leading: 16)
                // FlClash mitm.dart:253-340 _regenerate: confirm,
                // then generate a new CA. Only rendered while a CA
                // exists — no dead disabled red row without one.
                cardRow(
                    Button("重新生成证书", role: .destructive) {
                        showRegenerateConfirm = true
                    }
                    .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24))
                    .foregroundStyle(Color.red)
                )
            } else if trustResult?.state == .noCertificate {
                cardRow(
                    Button {
                        Task { await generateCertificate() }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.seal")
                                .font(.system(size: 32, weight: .semibold))
                                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                                .frame(width: 36, height: 36)
                            Text("生成证书")
                                .font(.body)
                                .foregroundStyle(Color(.label))
                            Spacer()
                        }
                    }
                    .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24))
                )
            } else {
                cardRow(
                    Button {
                        Task { await refreshAndCheckTrust() }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(isCheckingTrust ? "正在检测 CA…" : "CA 状态未确认，点按重试")
                            if let detail = trustPresentation.detail {
                                Text(detail).font(.footnote)
                                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            }
                        }
                    }
                    .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 24))
                    .disabled(isCheckingTrust)
                )
            }
            UpstreamDivider(leading: 16)
            fingerprintRows
        }
    }

    /// The manual local MITM CA identity field (core ca-fingerprint),
    /// NOT a pin for an origin server's TLS certificate.
    @ViewBuilder
    private var fingerprintRows: some View {
        cardRow(
            TextField("本机 MITM CA 的 SHA-256 指纹（可选）", text: $settingsStore.mitmTrustedFingerprint)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: settingsStore.mitmTrustedFingerprint) { _, _ in settingsStore.save() }
        )
        UpstreamDivider(leading: 16)
        cardRow(
            Text("此项指定核心使用的本机 MITM CA 身份（ca-fingerprint），不是网站服务器证书 pin。填写会影响核心解密配置，但不会将 CA 标记为系统已信任；仍需在 iOS 设置中安装并开启完全信任。留空时依据当前 CA 的系统信任检测结果自动配置。")
                .font(.footnote)
                .foregroundStyle(ConcordTheme.onSurfaceVariant)
        )
    }

    /// Single-flight refresh for page entry, Settings return and actual VPN
    /// transitions. Concurrent notifications collapse into one follow-up pass.
    /// A failed refresh leaves the store's last CA intact; only the probe's
    /// successful, explicit nil-CA read can produce noCertificate.
    @MainActor
    private func refreshAndCheckTrust() async {
        guard !isCertBusy else { trustRefreshPending = true; return }
        guard !isCheckingTrust else { trustRefreshPending = true; return }
        isCheckingTrust = true
        trustResult = .unavailable("正在重新检测，系统检查尚未完成。",
                                   fingerprint: settingsStore.mitmCertificate?.fingerprint)
        defer { isCheckingTrust = false }
        // Retain the pre-refresh gate across coalesced passes: a CA change
        // discovered by a discarded pass still needs one eventual re-apply.
        var appliedDecryptTLS = settingsStore.mitmConfig.decryptTls
        var appliedFingerprint = settingsStore.mitmConfig.caFingerprint
        repeat {
            trustRefreshPending = false
            await settingsStore.refreshMitmStatus()
            guard !Task.isCancelled else { return }
            let expected = settingsStore.mitmCertificate?.fingerprint
            let checked: MitmTrustResult
            if settingsStore.client.mode == .live {
                checked = await mitmTrustCheckResult(expectedFingerprint: expected)
            } else {
                checked = .unavailable("无法检测：示例模式没有真实核心", fingerprint: expected)
            }
            guard !Task.isCancelled else { return }
            // A foreground/VPN event while suspended deserves a fresh pass.
            if trustRefreshPending { continue }
            let current = settingsStore.mitmCertificate?.fingerprint
            if let verdict = checked.recordableVerdict(currentFingerprint: current),
               let testedFingerprint = checked.fingerprint {
                settingsStore.recordMitmTrust(isTrusted: verdict, fingerprint: testedFingerprint)
                trustResult = checked
            } else if checked.state == .noCertificate && current == nil {
                settingsStore.clearMitmTrustRecord()
                trustResult = checked
            } else {
                // Do not display a result from an obsolete CA; history is
                // separately filtered by the current CA in the presentation.
                trustResult = checked.state == .unavailable ? checked :
                    .unavailable("无法检测：CA 已改变，旧检查结果已丢弃", fingerprint: current)
            }
            let newConfig = settingsStore.mitmConfig
            let gateChanged = MitmTrustGate.shouldApply(enabled: newConfig.enable,
                beforeTLS: appliedDecryptTLS, beforeFingerprint: appliedFingerprint,
                afterTLS: newConfig.decryptTls, afterFingerprint: newConfig.caFingerprint)
            appliedDecryptTLS = newConfig.decryptTls
            appliedFingerprint = newConfig.caFingerprint
            if gateChanged {
                await liveApplyAfterSave()
            }
            await refreshRunningCAIdentity()
        } while trustRefreshPending && !Task.isCancelled
    }

    /// This is identity diagnostics ONLY, never a trust-check leaf source.
    /// A live config.apply may reload the CA; read back afterwards instead of
    /// assuming success means the running core is already using the new CA.
    @MainActor
    private func refreshRunningCAIdentity() async {
        guard settingsStore.client.mode == .live, tunnelManager.status == .connected else {
            runningCAIdentityMessage = nil
            return
        }
        let expected = settingsStore.mitmCertificate?.fingerprint
        do {
            let running = try await client.mitmCertificate().certificate
            guard tunnelManager.status == .connected else { runningCAIdentityMessage = nil; return }
            guard expected == settingsStore.mitmCertificate?.fingerprint else {
                trustRefreshPending = true
                return
            }
            runningCAIdentityMessage = MitmRunningCAIdentity.message(
                currentFingerprint: expected, runningFingerprint: running?.fingerprint)
        } catch {
            guard tunnelManager.status == .connected else { runningCAIdentityMessage = nil; return }
            runningCAIdentityMessage = "运行中 VPN 的 CA 身份读取未完成；无法确认是否需要重启，系统信任判定不受此影响。"
        }
    }

    /// Generates the first CA (upstream _generateCertificate).
    /// The top progress bar runs while it works; a failure reports
    /// with the store's message.
    @MainActor
    private func generateCertificate() async {
        guard !isCertBusy, !isCheckingTrust else { return }
        isGeneratingCert = true
        let previousConfig = settingsStore.mitmConfig
        let generated = await settingsStore.ensureMitmCertificate()
        if generated { await liveApplyTrustGateChange(from: previousConfig) }
        isGeneratingCert = false
        guard generated else {
            certErrorMessage = settingsStore.mitmStatusMessage ?? "生成证书失败，请重试"
            showCertErrorAlert = true
            if trustRefreshPending && scenePhase == .active { await refreshAndCheckTrust() }
            return
        }
        await refreshAndCheckTrust()
    }

    /// Regenerates the CA (upstream _regenerate). The old CA stays
    /// installed in iOS Settings until the user removes it — the
    /// alert after regenerating says so.
    @MainActor
    private func regenerateCertificate() async {
        guard !isCertBusy, !isCheckingTrust else { return }
        isGeneratingCert = true
        let previousConfig = settingsStore.mitmConfig
        let generated = await settingsStore.ensureMitmCertificate(regenerate: true)
        if generated { await liveApplyTrustGateChange(from: previousConfig) }
        isGeneratingCert = false
        guard generated else {
            certErrorMessage = settingsStore.mitmStatusMessage ?? "生成证书失败，请重试"
            showCertErrorAlert = true
            if trustRefreshPending && scenePhase == .active { await refreshAndCheckTrust() }
            return
        }
        await refreshAndCheckTrust()
        showOldCertAlert = true
    }

    /// MuYu shareMitmCertificate (v0.2.251): share the .crt file
    /// so the user saves it to Files and taps it to install the
    /// profile, then fully trusts it in Settings — the
    /// .mobileconfig install is gone. Sharing only hands the file
    /// to iOS; the app cannot observe whether the user finished
    /// installing, so nothing is claimed; the trust check re-runs
    /// when the app comes back from Settings. A failure is
    /// reported with the PEM-export fallback.
    private func installProfile() {
        guard let pem = settingsStore.mitmCertificate?.pem else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlClash CA.crt")
        do {
            try pem.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            installErrorMessage = "准备证书文件失败：\(error.localizedDescription)。可以长按证书行，选择「导出证书」。"
            showInstallErrorAlert = true
            return
        }
        isInstallingProfile = true
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        activity.completionWithItemsHandler = { _, _, _, _ in
            Task { @MainActor in
                isInstallingProfile = false
                if trustRefreshPending && scenePhase == .active {
                    await refreshAndCheckTrust()
                }
            }
        }
        guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive })
                ?? UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
                ?? scene.windows.first?.rootViewController else {
            isInstallingProfile = false
            installErrorMessage = "打不开分享面板。可以长按证书行，选择「导出证书」把证书存到「文件」再安装。"
            showInstallErrorAlert = true
            return
        }
        // iPad needs a popover anchor; the app is iPhone-first but
        // the target family includes iPad, and an unanchored share
        // sheet crashes there. Present from the topmost controller
        // (not the root): a modal already up would make a
        // root-present fail silently and leave the busy bar stuck.
        var presenter = root
        while let presented = presenter.presentedViewController {
            presenter = presented
        }
        if let popover = activity.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        presenter.present(activity, animated: true)
    }

    /// Upstream _export (mitm.dart:233): writes the PEM file to
    /// disk and shows an exportSuccess notice — no share sheet, no
    /// confirm dialog. Documents is visible in the Files app.
    private func exportCA(pem: String) {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("FlClash CA.crt")
        guard let url else { return }
        do {
            try pem.write(to: url, atomically: true, encoding: .utf8)
            caExportMessage = "CA 证书已保存到「文件」：FlClash CA.crt"
            showCAExportAlert = true
        } catch {
            certErrorMessage = "导出 CA 证书失败：\(error.localizedDescription)"
            showCertErrorAlert = true
        }
    }

    /// Removes the CA (upstream mitm.dart:125-150 _remove) — on iOS
    /// this is a no-op for the files (v0.2.251, MuYu remove(): an
    /// app cannot remove a user certificate). The CA files stay in
    /// both homes and the stored state is left alone; the user
    /// removes the profile in iOS Settings instead. A fresh CA is
    /// made with 重新生成证书, which overwrites the app home and
    /// mirrors to the tunnel home.
    private func deleteCA() {
        showRemoveCAAlert = true
    }
}

// MARK: - Shared MITM enable toggle (FlClash MitmEnableItem, mitm.dart:538-581)
// Enabling MITM asks for confirmation with mitmEnableTip, and
// auto-generates a CA when none exists; disabling needs no
// confirm. Used by the Advanced Config MITM card (the merged
// 选项 page, v0.2.143, does not have an enable toggle — upstream
// keeps it in the Advanced Config MITM section).
//
// The confirm reads the live CA first: mitmCertificate is only
// populated when a MITM page refreshed it, and regenerating over
// an installed-but-unread CA would replace it (v0.2.251: a failed
// generate changes nothing on disk, but a successful one replaces
// it in the app home and mirrors to the tunnel home).
struct MitmEnableToggle: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var client: ConcordClient
    @State private var showEnableConfirm = false
    /// S-P7 (v0.2.249): the restart prompt, shown only when a
    /// live re-apply failed while the VPN is running — the same
    /// restart the module switch's banner offers. This toggle has
    /// no page surface of its own (it lives in the Advanced
    /// Config MITM card), so the prompt is an alert, not a banner.
    @State private var showRestartAlert = false
    @State private var restartError: String?
    var onEnabled: (() -> Void)? = nil

    var body: some View {
        Toggle("HTTPS 解密", isOn: Binding(
            get: { settingsStore.mitmEnabled },
            set: { on in
                if on {
                    showEnableConfirm = true
                } else {
                    settingsStore.mitmEnabled = false
                    settingsStore.save()
                    Task { await liveApplyAfterSave() }
                }
            }
        ))
        .toggleStyle(UpstreamToggleStyle())
        .alert("HTTPS 解密", isPresented: $showEnableConfirm) {
            Button("开启") {
                Task {
                    await settingsStore.refreshMitmStatus()
                    if settingsStore.mitmCertificate == nil {
                        guard await settingsStore.ensureMitmCertificate() else { return }
                    }
                    settingsStore.mitmEnabled = true
                    settingsStore.save()
                    onEnabled?()
                    await liveApplyAfterSave()
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("开启后，FlClash 能读取发往被解密主机的全部内容，包括 Cookie 和密码。请只为需要改写的主机开启。")
        }
        .alert("VPN 相关配置已改动", isPresented: $showRestartAlert) {
            Button("重启 VPN") {
                Task { await restartVpn() }
            }
            Button("稍后", role: .cancel) {}
        } message: {
            Text("重新应用失败，重启隧道后生效。")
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

    /// Re-applies live after the toggle saved (S-P7); shows the
    /// restart prompt only when the tunnel is running and the
    /// live apply did not take.
    private func liveApplyAfterSave() async {
        if await LiveApplyAfterSave.apply(client: client) == .needsRestart {
            showRestartAlert = true
        }
    }

    /// Restarts the tunnel from the prompt; a failure surfaces as an alert.
    private func restartVpn() async {
        if let error = await LiveApplyAfterSave.restartTunnel() {
            restartError = error
        } else {
            showRestartAlert = false
        }
    }
}
