import SwiftUI
import AVFoundation
import UIKit
import CoreImage
import PhotosUI

// MARK: - Scan import (FlClash: lib/pages/scan.dart)
// Camera QR scanner for subscription / node-link import. A scanned
// code is handed back to the caller, which feeds the EXISTING
// UnifiedImportView import path — this view parses nothing itself.
// NOTE: the camera needs NSCameraUsageDescription in
// ConcordiOS/Info.plist (the coordinator adds it); without it the
// app crashes the moment the camera is requested.

struct ScanImportView: View {
    /// Called once with the scanned text (subscription URL or node
    /// link). The caller imports it through UnifiedImporter.
    var onScanned: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var authorization: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var invalidHint = false
    @State private var torchOn = false
    @State private var didScan = false
    /// Pick-from-album (FlClash scan.dart _pickFromAlbum): scan a QR
    /// code from a saved image instead of the camera.
    @State private var albumItem: PhotosPickerItem?
    @State private var albumError: String?
    /// v0.2.192 (C-53, upstream scan.dart:586-626): the camera
    /// failed to start (no device / input / output) — the error
    /// state with a retry button. `cameraSessionID` remounts the
    /// preview on retry.
    @State private var cameraError = false
    @State private var cameraSessionID = UUID()
    @Environment(\.scenePhase) private var scenePhase

    /// False when pushed by ProfilesView: never nest NavigationStack inside
    /// its bound navigation path (iOS 17 keeps separate path coordinators).
    var ownsNavigationStack = true
    var body: some View {
        Group {
            if ownsNavigationStack { NavigationStack { scannerContent } }
            else { scannerContent }
        }
    }

    private var scannerContent: some View {
            ZStack {
                Color.black.ignoresSafeArea()
                switch authorization {
                case .authorized:
                    if cameraError {
                        cameraErrorView
                    } else {
                        QRScannerCameraView(
                            torchOn: $torchOn,
                            onCode: handleCode,
                            onError: { cameraError = true }
                        )
                        .id(cameraSessionID)
                        .ignoresSafeArea()
                        scanOverlay
                    }
                case .denied, .restricted:
                    permissionDeniedView
                case .notDetermined:
                    ProgressView()
                        .tint(.white)
                @unknown default:
                    permissionDeniedView
                }
            }
            // v0.2.192 (C-50, upstream scan.dart:328-351): the top
            // bar floats over the camera, with no title — close ×
            // (bare icon) top-left, pick-from-album (C-51) top-right.
            // The navigation bar is hidden entirely, so the bar
            // sits over the camera below the status bar.
            .safeAreaInset(edge: .top) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                    }
                    // v0.2.216 C3: top-bar button = swell + tint.
                    .buttonStyle(UpstreamSwellTintButtonStyle())
                    .accessibilityLabel("关闭")
                    Spacer()
                    PhotosPicker(selection: $albumItem, matching: .images) {
                        // v0.2.216 C4: a PhotosPicker label gets no
                        // ButtonStyle (the Tint below was a no-op),
                        // so the merged effect is applied via the
                        // press-tracking wrapper, like a Menu label.
                        UpstreamPressEffect {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                        }
                    }
                    .accessibilityLabel("从相册选择")
                }
                .padding(.horizontal, 8)
            }
            .toolbar(.hidden, for: .navigationBar)
            .task {
                if authorization == .notDetermined {
                    let granted = await AVCaptureDevice.requestAccess(for: .video)
                    authorization = granted ? .authorized : .denied
                }
            }
            .onChange(of: scenePhase) { _, phase in
                // Returning from Settings after granting the camera:
                // re-read the status so the camera starts without
                // leaving and re-entering the page. A denied status
                // is never re-requested here (that would re-open the
                // system dialog as soon as the user dismisses it).
                if phase == .active {
                    authorization = AVCaptureDevice.authorizationStatus(for: .video)
                }
            }
            .onChange(of: albumItem) { _, item in
                guard let item else { return }
                Task { await scanAlbumItem(item) }
            }
    }

    private var scanOverlay: some View {
        VStack {
            Spacer()
            RoundedRectangle(cornerRadius: 24)
                .stroke(Color.white, lineWidth: 2)
                .frame(width: 260, height: 260)
                .overlay(alignment: .topLeading) {
                    cornerMarks
                }
            Text(invalidHint ? "该二维码不包含配置文件链接" : "扫描二维码获取配置文件")
                .font(.footnote)
                .foregroundStyle(invalidHint ? .red : .white)
                .padding(.top, 20)
            if let albumError {
                Text(albumError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            Spacer()
            // v0.2.192 (C-51): "从相册选择" moved to the floating
            // top bar (top-right bare icon) — the bottom capsule
            // is gone. Only the torch stays down here.
            HStack {
                Spacer()
                // FlClash scan.dart:454-456: torch is 64pt,
                // bottom-right (beside the scan window on wide
                // screens). Ours was a 56pt circle centred below
                // the frame.
                Button {
                    torchOn.toggle()
                } label: {
                    Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(Color.white.opacity(0.2), in: Circle())
                }
                // v0.2.216: 64pt circle, swell by the size formula.
                .buttonStyle(UpstreamSwellButtonStyle(longestSide: 64))
                .accessibilityLabel("手电筒")
                .disabled(!(AVCaptureDevice.default(for: .video)?.hasTorch ?? false))
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
    }

    /// v0.2.192 (C-53, upstream scan.dart:586-626): the camera
    /// error state — a retry button that remounts the preview.
    /// (The no-permission page keeps its own 去设置 + 直接粘贴
    /// 链接导入， per the 192 decision.)
    private var cameraErrorView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 44))
                .foregroundStyle(.white.opacity(0.7))
            Text("相机启动失败")
                .font(.headline)
                .foregroundStyle(.white)
            Text("无法打开相机，请重试。")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("重试") {
                cameraError = false
                cameraSessionID = UUID()
            }
            // v0.2.218 P2-7: upstream is a TonalButton (tonal
            // capsule + swell), not a solid prominent button.
            // Longest side is the capsule's ~72pt width.
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color(.label))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(ConcordTheme.tonalFill, in: Capsule())
            .buttonStyle(UpstreamSwellButtonStyle(longestSide: 72))
        }
    }

    /// Decode a QR code from a picked album image (CIDetector) and
    /// feed it through the same handleCode path as a camera scan.
    private func scanAlbumItem(_ item: PhotosPickerItem) async {
        albumError = nil
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let cgImage = image.cgImage else {
            albumError = "读取图片失败"
            return
        }
        let code = await Task.detached(priority: .userInitiated) {
            let ciImage = CIImage(cgImage: cgImage)
            let options = [CIDetectorAccuracy: CIDetectorAccuracyHigh]
            guard let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: options) else { return nil as String? }
            let features = detector.features(in: ciImage)
            return (features.first as? CIQRCodeFeature)?.messageString
        }.value
        guard let code else {
            albumError = "图片里没有可识别的二维码"
            return
        }
        handleCode(code)
    }

    private static let cornerAlignments: [Alignment] = [.topLeading, .topTrailing, .bottomLeading, .bottomTrailing]

    private var cornerMarks: some View {
        ZStack {
            ForEach(Self.cornerAlignments.indices, id: \.self) { index in
                let alignment = Self.cornerAlignments[index]
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white)
                    .frame(width: 28, height: 4)
                    .frame(width: 260, height: 260, alignment: alignment)
            }
        }
    }

    private var permissionDeniedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 44))
                .foregroundStyle(.white.opacity(0.7))
            Text("需要相机权限才能扫码")
                .font(.headline)
                .foregroundStyle(.white)
            Text("请在系统「设置 → Concord → 相机」中允许访问相机，然后返回这里重新扫码。也可以直接粘贴链接导入，不用扫码。")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("打开系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            // v0.2.218 P2-7: upstream is a TonalButton (tonal
            // capsule + swell), not a solid prominent button.
            // Longest side is the capsule's ~144pt width.
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color(.label))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(ConcordTheme.tonalFill, in: Capsule())
            .buttonStyle(UpstreamSwellButtonStyle(longestSide: 144))
            Button("直接粘贴链接导入") { dismiss() }
                .foregroundStyle(.white)
                // v0.2.216: plain text button = TextButton kind.
                .buttonStyle(UpstreamTintButtonStyle())
        }
    }

    /// Accepts subscription URLs and node share links; anything
    /// else flashes the invalid hint and keeps scanning.
    private func handleCode(_ code: String) {
        guard !didScan else { return }
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        switch UnifiedImporter.kind(of: trimmed) {
        case .subscription, .nodeLink:
            didScan = true
            onScanned(trimmed)
            dismiss()
        case .unknown:
            invalidHint = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                invalidHint = false
            }
        }
    }
}

// MARK: - Camera preview + metadata output

private struct QRScannerCameraView: UIViewRepresentable {
    @Binding var torchOn: Bool
    var onCode: (String) -> Void
    /// v0.2.192 (C-53): reports a camera start failure (no
    /// device / input / output) so the parent can show the
    /// retry state instead of a black screen.
    var onError: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(onCode: onCode, onError: onError)
    }

    func makeUIView(context: Context) -> QRScannerPreviewView {
        let view = QRScannerPreviewView()
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: QRScannerPreviewView, context: Context) {
        context.coordinator.setTorch(on: torchOn)
    }

    static func dismantleUIView(_ uiView: QRScannerPreviewView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        private let onCode: (String) -> Void
        private let onError: (() -> Void)?
        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "concord.qr-scanner")

        init(onCode: @escaping (String) -> Void, onError: (() -> Void)? = nil) {
            self.onCode = onCode
            self.onError = onError
        }

        private var attached = false
        private var didReportError = false

        /// Reports a start failure once, on the main thread.
        private func reportError() {
            guard !didReportError else { return }
            didReportError = true
            Task { @MainActor in onError?() }
        }

        func attach(to view: QRScannerPreviewView) {
            guard !attached else { return }
            attached = true
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else { reportError(); return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { reportError(); return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: queue)
            output.metadataObjectTypes = [.qr]
            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            view.attach(layer: layer)
            queue.async { [weak self] in
                self?.session.startRunning()
            }
        }

        func setTorch(on: Bool) {
            guard let device = AVCaptureDevice.default(for: .video),
                  device.hasTorch else { return }
            try? device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        }

        func stop() {
            queue.async { [weak self] in
                self?.session.stopRunning()
            }
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let code = object.stringValue else { return }
            Task { @MainActor in
                onCode(code)
            }
        }
    }
}

/// Plain UIView hosting the AVCaptureVideoPreviewLayer.
private final class QRScannerPreviewView: UIView {
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override class var layerClass: AnyClass { CALayer.self }

    func attach(layer: AVCaptureVideoPreviewLayer) {
        previewLayer?.removeFromSuperlayer()
        previewLayer = layer
        layer.frame = bounds
        self.layer.addSublayer(layer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
}
