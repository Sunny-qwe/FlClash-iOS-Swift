// Fixture-only code. Production navigation + theme are concatenated ABOVE this
// file verbatim; no fake resolver/nav bar/theme store is used. No VPN/core import.
import SwiftUI
import UIKit
import ImageIO

// Explicit dependency substitution: theme preference label localization only.
// Navigation test titles are provided below and do not depend on this fallback.
extension String { var l10n: String { self } }

private struct ChromeConfiguration {
    let width: CGFloat
    let height: CGFloat
    let empty: Bool
    let dark: Bool
    let inject: Bool
    let session: String
    init() {
        let args = ProcessInfo.processInfo.arguments
        func value(_ key: String, _ fallback: String) -> String {
            guard let i = args.firstIndex(of: key), i + 1 < args.count else { return fallback }
            return args[i + 1]
        }
        width = CGFloat(Double(value("--width", "390")) ?? 390)
        height = CGFloat(Double(value("--height", "844")) ?? 844)
        empty = args.contains("--empty")
        dark = args.contains("--dark")
        inject = args.contains("--controlled-item-override")
        session = value("--session", "manual")
    }
}

private func chromeRect(_ rect: CGRect) -> [Double] {
    [Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height)]
}
private func chromeRGBA(_ color: UIColor?, traits: UITraitCollection) -> [Double]? {
    guard let color else { return nil }
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    guard color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
    return [Double(r), Double(g), Double(b), Double(a)]
}
// Additive readback only: never used by appearanceIsWrong or pixel eligibility.
// Preserve nil versus failed conversion, and keep CGColor in its native space.
private func chromeDiagnosticNumber(_ value: CGFloat) -> Any {
    let number = Double(value)
    return number.isFinite ? number as Any : NSNull()
}
private func chromeShadowDiagnostics(_ color: UIColor?, image: UIImage?, traits: UITraitCollection) -> [String: Any] {
    var result: [String: Any] = [
        "shadowColorIsNil": color == nil,
        "getRedSucceeded": NSNull(),
        "resolvedCGColor": NSNull(),
        "rawShadowImageExists": image != nil,
        "rawShadowImageSize": image.map { [chromeDiagnosticNumber($0.size.width), chromeDiagnosticNumber($0.size.height)] } as Any? ?? NSNull()
    ]
    guard let color else { return result }
    let resolved = color.resolvedColor(with: traits)
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    result["getRedSucceeded"] = resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
    let cg = resolved.cgColor
    result["resolvedCGColor"] = [
        "alpha": chromeDiagnosticNumber(cg.alpha),
        "components": cg.components.map { $0.map { chromeDiagnosticNumber($0) } } as Any? ?? NSNull(),
        "colorSpaceName": cg.colorSpace.flatMap { $0.name }.map { String(describing: $0) } as Any? ?? NSNull(),
        "colorSpaceModel": cg.colorSpace.map { Int($0.model.rawValue) } as Any? ?? NSNull()
    ] as [String: Any]
    return result
}
private func chromeAppearance(_ appearance: UINavigationBarAppearance?, traits: UITraitCollection) -> [String: Any] {
    guard let appearance else { return ["isNil": true] }
    return ["isNil": false,
            "identity": String(describing: ObjectIdentifier(appearance)),
            "backgroundColor": chromeRGBA(appearance.backgroundColor, traits: traits) as Any? ?? NSNull(),
            "shadowColor": chromeRGBA(appearance.shadowColor, traits: traits) as Any? ?? NSNull(),
            "shadowDiagnostics": chromeShadowDiagnostics(appearance.shadowColor, image: appearance.shadowImage, traits: traits),
            "backgroundEffect": appearance.backgroundEffect.map { String(describing: type(of: $0)) } as Any? ?? NSNull(),
            "shadowImageSize": appearance.shadowImage.map { [Double($0.size.width), Double($0.size.height)] } as Any? ?? NSNull()]
}
private func chromeAppearances(_ item: UINavigationItem, traits: UITraitCollection) -> [String: Any] {
    ["standard": chromeAppearance(item.standardAppearance, traits: traits),
     "scrollEdge": chromeAppearance(item.scrollEdgeAppearance, traits: traits),
     "compact": chromeAppearance(item.compactAppearance, traits: traits),
     "compactScrollEdge": chromeAppearance(item.compactScrollEdgeAppearance, traits: traits)]
}
private func chromeNavigation(_ controller: UIViewController?) -> UINavigationController? {
    guard let controller else { return nil }
    if let nav = controller as? UINavigationController { return nav }
    for child in controller.children {
        if let nav = chromeNavigation(child) { return nav }
    }
    return chromeNavigation(controller.presentedViewController)
}

// Immutable CoreGraphics value crosses the queue; no UIView/UIImage/traits do.
private struct ChromePixelSnapshot {
    let image: CGImage
    let crop: CGRect
    let barRect: CGRect
    let scale: Double
    let expected: [Double]
    var byteCount: Int { image.bytesPerRow * image.height }
}

private struct ChromeFrameResult {
    let pngWritten: Bool
    let recordWritten: Bool
    let pixelFailed: Bool
    let error: String?
    let failedStage: String?
    let timing: [String: Double]
}

// Queue-confined file handle. Admission/backpressure and UI state are main-owned.
private final class ChromeEvidencePipeline {
    let queue = DispatchQueue(label: "org.navigationchrome.evidence", qos: .userInitiated)
    private let directory: URL
    private var records: FileHandle?
    private var timings: FileHandle?
    init(directory: URL) { self.directory = directory }

    private func prepare() throws {
        if records != nil && timings != nil { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("frames.jsonl")
        // One writer/session. Do not silently mix a previous session's evidence.
        guard !FileManager.default.fileExists(atPath: path.path) else {
            throw NSError(domain: "ChromeEvidenceAlreadyExists", code: 1)
        }
        guard FileManager.default.createFile(atPath: path.path, contents: nil) else {
            throw NSError(domain: "ChromeEvidenceCreate", code: 1)
        }
        records = try FileHandle(forWritingTo: path)
        let timingPath = directory.appendingPathComponent("frame-timings.jsonl")
        guard !FileManager.default.fileExists(atPath: timingPath.path),
              FileManager.default.createFile(atPath: timingPath.path, contents: nil) else {
            throw NSError(domain: "ChromeTimingCreate", code: 1)
        }
        timings = try FileHandle(forWritingTo: timingPath)
    }

    func submit(snapshot: ChromePixelSnapshot, record: [String: Any],
                enqueued: Double, captureSeconds: Double,
                completion: @escaping (ChromeFrameResult) -> Void) {
        queue.async {
            let result: ChromeFrameResult = autoreleasepool {
                let began = CACurrentMediaTime()
                var timing = ["captureSeconds": captureSeconds, "queueSeconds": began - enqueued,
                              "mainCallbackSeconds": record["mainCallbackSeconds"] as! Double]
                var pngWritten = false
                var recordWritten = false
                var failed = false
                var stage = "encode"
                do {
                    let pngStart = CACurrentMediaTime()
                    let data = NSMutableData()
                    guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil) else {
                        throw NSError(domain: "ChromePNGDestination", code: 1)
                    }
                    CGImageDestinationAddImage(dest, snapshot.image, nil)
                    guard CGImageDestinationFinalize(dest), data.length > 0 else {
                        throw NSError(domain: "ChromePNGEncode", code: 1)
                    }
                    timing["encodeSeconds"] = CACurrentMediaTime() - pngStart
                    stage = "analysis"
                    let analysisStart = CACurrentMediaTime()
                    let pixels = try chromeAnalyze(snapshot)
                    failed = pixels.failed
                    timing["analysisSeconds"] = CACurrentMediaTime() - analysisStart
                    stage = "pngWrite"
                    let writeStart = CACurrentMediaTime()
                    try self.prepare()
                    let serial = record["frame"] as! Int
                    let name = String(format: "frame-%06d.png", serial)
                    try (data as Data).write(to: self.directory.appendingPathComponent(name), options: .atomic)
                    pngWritten = true
                    timing["pngWriteSeconds"] = CACurrentMediaTime() - writeStart
                    stage = "recordWrite"
                    var output = record
                    output["png"] = name
                    output["pixels"] = pixels.metrics
                    output["pipelineTiming"] = timing
                    let recordStart = CACurrentMediaTime()
                    var json = try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys])
                    json.append(0x0A)
                    try self.records!.write(contentsOf: json)
                    recordWritten = true
                    timing["recordWriteSeconds"] = CACurrentMediaTime() - recordStart
                    timing["workerSeconds"] = CACurrentMediaTime() - began
                    // The frame cannot contain its own completed write latency.
                    // A keyed sidecar records it after that actual write returns.
                    stage = "timingWrite"
                    let diagnostic: [String: Any] = ["frame": serial, "phase": record["phase"]!,
                        "timestamp": record["timestamp"]!, "wallTimeUnix": record["wallTimeUnix"]!,
                        "durationsSeconds": timing]
                    var timingJSON = try JSONSerialization.data(withJSONObject: diagnostic, options: [.sortedKeys])
                    timingJSON.append(0x0A)
                    try self.timings!.write(contentsOf: timingJSON)
                    return ChromeFrameResult(pngWritten: true, recordWritten: true, pixelFailed: failed, error: nil, failedStage: nil, timing: timing)
                } catch {
                    timing["workerSeconds"] = CACurrentMediaTime() - began
                    return ChromeFrameResult(pngWritten: pngWritten, recordWritten: recordWritten, pixelFailed: failed,
                        error: String(describing: error), failedStage: stage, timing: timing)
                }
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    func flush(summary: [String: Any], completion: @escaping (String?) -> Void) {
        queue.async {
            var failure: String?
            autoreleasepool {
                do {
                    try self.prepare()
                    try self.records!.synchronize()
                    try self.timings!.synchronize()
                    let data = try JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys, .prettyPrinted])
                    try data.write(to: self.directory.appendingPathComponent("summary.json"), options: .atomic)
                } catch { failure = String(describing: error) }
            }
            DispatchQueue.main.async { completion(failure) }
        }
    }
}

private func chromeAnalyze(_ snapshot: ChromePixelSnapshot) throws -> (metrics: [String: Any], failed: Bool) {
    let image = snapshot.image, crop = snapshot.crop, barRect = snapshot.barRect
    let scale = snapshot.scale, expected = snapshot.expected
    let w = image.width, h = image.height
    let bytesPerRow = w * 4
    var bytes = [UInt8](repeating: 0, count: bytesPerRow * h)
    let normalizeStart = CACurrentMediaTime()
    let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
        guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
        context.draw(image, in: CGRect(x: CGFloat.zero, y: CGFloat.zero, width: CGFloat(w), height: CGFloat(h)))
        return true
    }
    guard ok else { throw NSError(domain: "ChromeCapture", code: 2) }
    let normalizeSeconds = CACurrentMediaTime() - normalizeStart
    let edge = Int(((Double(barRect.maxY - crop.minY)) * scale).rounded())
    let left = max(1, Int(5 * scale)), right = min(w - 1, w - Int(5 * scale))
    let expectedRGB = expected.prefix(3).map { Int(($0 * 255).rounded()) }
    let span = max(1, right - left)
    let rowStart = CACurrentMediaTime()
    // Exact old RGB max-distance arithmetic, without per-pixel RGB arrays,
    // zip/map closures or temporary Double collections in this Debug fixture.
    return bytes.withUnsafeBufferPointer { pixels in
        let expectedR = expectedRGB[0], expectedG = expectedRGB[1], expectedB = expectedRGB[2]
        func offset(_ x: Int, _ y: Int) -> Int {
            min(max(y, 0), h - 1) * bytesPerRow + min(max(x, 0), w - 1) * 4
        }
        func mismatch(_ at: Int) -> Int {
            max(abs(Int(pixels[at]) - expectedR),
                max(abs(Int(pixels[at + 1]) - expectedG), abs(Int(pixels[at + 2]) - expectedB)))
        }
        func contrast(_ a: Int, _ b: Int) -> Int {
            max(abs(Int(pixels[a]) - Int(pixels[b])),
                max(abs(Int(pixels[a + 1]) - Int(pixels[b + 1])), abs(Int(pixels[a + 2]) - Int(pixels[b + 2]))))
        }
        var longestLineRatio = 0.0
        var edgeRows: [[String: Any]] = []
        for y in max(2, edge - 2)...min(h - 3, edge + 2) {
            var linePixels = 0
            var mismatchPixels = 0
            let row = y * bytesPerRow
            for x in left..<right {
                let at = row + x * 4
                let isMismatch = mismatch(at) > 12
                if isMismatch { mismatchPixels += 1 }
                // Same stationary-boundary test; no pixel/row subsampling.
                if isMismatch && contrast(at, at - 2 * bytesPerRow) > 6 && contrast(at, at + 2 * bytesPerRow) > 6 { linePixels += 1 }
            }
            let ratio = Double(linePixels) / Double(span)
            longestLineRatio = max(longestLineRatio, ratio)
            edgeRows.append(["pixelY": y, "thinLineFraction": ratio,
                             "backgroundMismatchFraction": Double(mismatchPixels) / Double(span)])
        }
        let topRow = max(0, edge - Int(6 * scale))
        let belowRow = min(h - 1, edge + Int(8 * scale))
        var topCount = 0, belowCount = 0
        for x in left..<right {
            if mismatch(offset(x, topRow)) > 12 { topCount += 1 }
            if mismatch(offset(x, belowRow)) > 12 { belowCount += 1 }
        }
        let topMismatch = Double(topCount) / Double(span)
        let belowMismatch = Double(belowCount) / Double(span)
        let metrics: [String: Any] = ["cropWindowRect": chromeRect(crop), "pixelDimensions": [w, h],
            "barBottomPixelY": edge, "edgeRows": edgeRows,
            "longSeparatorFraction": longestLineRatio, "topBackgroundMismatchFraction": topMismatch,
            "belowBarBandMismatchFraction": belowMismatch,
            "rawEdgeRGBSamples": stride(from: left, to: right, by: max(1, span / 16)).map { x -> [String: Any] in
                let at = offset(x, edge)
                return ["x": x, "rgb": [Int(pixels[at]), Int(pixels[at + 1]), Int(pixels[at + 2])]]
            },
            "analysisDiagnostics": ["rgbaNormalizeSeconds": normalizeSeconds,
                                    "rowScanSeconds": CACurrentMediaTime() - rowStart,
                                    "algorithm": "exact scalar max-RGB distance; all original rows/pixels"],
            "classification": "long thin stationary edge != broad moving content shadow"]
        return (metrics, longestLineRatio >= 0.80 || topMismatch >= 0.50)
    }
}

// Read-only diagnostics except for the explicitly enabled controlled override.
// No navigation delegate replacement, swizzling, private view traversal, display
// hiding, translucency/safe-area manipulation or production instrumentation.
private final class ChromeRecorder: NSObject, ObservableObject {
    static let shared = ChromeRecorder()
    let config = ChromeConfiguration()
    @Published var status = "idle"
    weak var window: UIWindow?
    private var displayLink: CADisplayLink?
    private var expires: CFTimeInterval = 0
    private var started: CFTimeInterval = 0
    private var frame = 0
    private var phase = "initial"
    private var events: [[String: Any]] = []
    // Eight in-flight images, including worker execution and queued completions.
    // Raw image retention is additionally capped at 32 MiB; one main capture
    // plus one worker RGBA/PNG scratch buffer may exist transiently outside it.
    private let queueCapacity = 8
    private let byteCapacity = 32 * 1024 * 1024
    private lazy var pipeline = ChromeEvidencePipeline(directory: directory)
    private var pendingFrames = 0
    private var pendingBytes = 0
    private var peakPendingFrames = 0
    private var peakPendingBytes = 0
    private var capturedSnapshots = 0
    private var completedJobs = 0
    private var writtenRecords = 0
    private var overflowErrors = 0
    private var captureErrors = 0
    private var summaryWriteErrors = 0
    private var workerStageErrors: [String: Int] = [:]
    private var durationTotals: [String: Double] = [:]
    private var durationMax: [String: Double] = [:]
    private var durationCounts: [String: Int] = [:]
    private var finishing = false
    private var finalFlushInFlight = false
    private var saveGeneration = 0
    private var injectedTransitions = Set<ObjectIdentifier>()
    private var transitionFirstFrame: [ObjectIdentifier: Int] = [:]
    private var injectedAt: [ObjectIdentifier: Int] = [:]
    private var transitionIDs: [ObjectIdentifier: Int] = [:]
    // Prevent address reuse from making a later native transition look like an
    // already-injected one. Fixture-only strong retention, released on exit.
    private var retainedCoordinators: [UIViewControllerTransitionCoordinator] = []
    private var pngCount = 0
    private var pixelFailures = 0
    private var appearanceFailures = 0
    private var injectedAppearanceFailures = 0
    private var naturalAppearanceFailures = 0
    private var activeFrames = 0
    private var clickCount = 0
    private var errorMessages: [String] = []
    private var recordedWindowAttachment = false

    private override init() {
        super.init()
        events.append(["kind": "fixtureLaunch", "session": config.session])
        // Persist a launch checkpoint even when XCTest fails before first tap.
        // This is diagnostic state, not fabricated transition/frame evidence.
        flush()
    }

    private var directory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ChromeEvidence/\(config.session)", isDirectory: true)
    }

    func attach(_ window: UIWindow?) {
        precondition(Thread.isMainThread)
        guard let window else { return }
        self.window = window
        guard !recordedWindowAttachment else { return }
        recordedWindowAttachment = true
        begin("launch-baseline", seconds: 1)
        event("windowAttached", NSCoder.string(for: window.bounds))
        flush()
    }
    func begin(_ name: String, seconds: Double = 2.5) {
        precondition(Thread.isMainThread)
        guard errorMessages.isEmpty else { status = "ERROR: evidence pipeline"; return }
        saveGeneration += 1
        finishing = false
        finalFlushInFlight = false
        phase = name
        let now = CACurrentMediaTime()
        if started == 0 { started = now }
        expires = max(expires, now + seconds)
        events.append(["kind": "phase", "name": name, "t": now - started, "frame": frame])
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        status = "recording"
    }
    func event(_ kind: String, _ value: String) {
        precondition(Thread.isMainThread)
        events.append(["kind": kind, "value": value, "frame": frame, "t": CACurrentMediaTime() - started])
    }
    func clicked() {
        precondition(Thread.isMainThread)
        clickCount += 1
        event("toolbarClick", String(clickCount))
    }
    func finish() {
        precondition(Thread.isMainThread)
        displayLink?.invalidate()
        displayLink = nil
        if finishing && finalFlushInFlight { return }
        finishing = true
        status = "saving"
        finishIfDrained()
    }

    private func finishIfDrained() {
        guard finishing, pendingFrames == 0, !finalFlushInFlight else { return }
        if frame != writtenRecords || frame != pngCount {
            errorMessages.append("drain mismatch: callbacks=\(frame), records=\(writtenRecords), PNGs=\(pngCount)")
        }
        finalFlushInFlight = true
        flush(final: true)
    }

    private func flush(final: Bool = false) {
        precondition(Thread.isMainThread)
        let generation = saveGeneration
        let summary: [String: Any] = ["schema": 1, "session": config.session,
            "viewport": [Double(config.width), Double(config.height)], "empty": config.empty,
            "initialDark": config.dark, "controlledInjection": config.inject,
            "frameCount": frame, "activeTransitionFrames": activeFrames,
            "pngCount": pngCount, "pixelFailureFrames": pixelFailures,
            "appearanceFailureFrames": appearanceFailures,
            "controlledRecoveryFailureFrames": injectedAppearanceFailures,
            "naturalAppearanceFailureFrames": naturalAppearanceFailures,
            "injectionCount": injectedTransitions.count, "toolbarClicks": clickCount,
            "events": events, "errors": errorMessages,
            "pipeline": ["capacityFrames": queueCapacity, "capacitySnapshotBytes": byteCapacity,
                "pendingFrames": pendingFrames, "pendingSnapshotBytes": pendingBytes,
                "peakPendingFrames": peakPendingFrames, "peakPendingSnapshotBytes": peakPendingBytes,
                "capturedSnapshots": capturedSnapshots, "completedJobs": completedJobs,
                "writtenRecords": writtenRecords, "overflowErrors": overflowErrors,
                "captureErrors": captureErrors, "workerStageErrors": workerStageErrors,
                "summaryWriteErrors": summaryWriteErrors,
                "durationTotalsSeconds": durationTotals, "durationMaxSeconds": durationMax,
                "durationSampleCounts": durationCounts,
                "storage": "incremental frames.jsonl; atomic per-frame PNG; serial synchronized checkpoints",
                "capacityBasis": "8 in-flight snapshots including worker/main completion; 32 MiB raw snapshot cap; measured peaks above"],
            "pixelCapture": "drawHierarchy(afterScreenUpdates:false), independent compositor screen.mov retained by runner",
            "gestureSemantics": "unmodified production FullScreenDragBack (content translation, then dismiss); UIKit coordinator may be absent during finger tracking"]
        pipeline.flush(summary: summary) { [weak self] failure in
            guard let self else { return }
            precondition(Thread.isMainThread)
            if let failure {
                self.summaryWriteErrors += 1
                self.errorMessages.append("summary write: \(failure)")
                self.finish()
                self.status = "ERROR: summary write: \(failure)"
            } else if final && self.saveGeneration == generation && self.finishing && self.pendingFrames == 0 {
                self.finalFlushInFlight = false
                self.status = self.errorMessages.isEmpty ? "saved" : "ERROR: \(self.errorMessages.joined(separator: "; "))"
            }
        }
    }

    private func enqueue(_ snapshot: ChromePixelSnapshot, record: [String: Any], captureSeconds: Double) {
        precondition(Thread.isMainThread)
        let serial = record["frame"] as! Int
        let eligible = record["eligibleForFailure"] as! Bool
        let size = snapshot.byteCount
        guard pendingBytes + size <= byteCapacity else {
            overflowErrors += 1
            errorMessages.append("frame \(serial): snapshot byte capacity exceeded (\(pendingBytes)+\(size)>\(byteCapacity))")
            finish()
            return
        }
        pendingFrames += 1
        pendingBytes += size
        peakPendingFrames = max(peakPendingFrames, pendingFrames)
        peakPendingBytes = max(peakPendingBytes, pendingBytes)
        var admitted = record
        admitted["pipelineAdmission"] = ["pendingFrames": pendingFrames, "pendingSnapshotBytes": pendingBytes,
                                         "snapshotBytes": size]
        pipeline.submit(snapshot: snapshot, record: admitted, enqueued: CACurrentMediaTime(), captureSeconds: captureSeconds) { [weak self] result in
            guard let self else { return }
            precondition(Thread.isMainThread)
            self.pendingFrames -= 1
            self.pendingBytes -= size
            self.completedJobs += 1
            if result.pngWritten { self.pngCount += 1 }
            if result.recordWritten { self.writtenRecords += 1 }
            if result.pixelFailed && eligible { self.pixelFailures += 1 }
            for (key, value) in result.timing {
                self.durationTotals[key, default: 0] += value
                self.durationMax[key] = max(self.durationMax[key, default: 0], value)
                self.durationCounts[key, default: 0] += 1
            }
            if let error = result.error {
                let stage = result.failedStage ?? "unknown"
                self.workerStageErrors[stage, default: 0] += 1
                self.errorMessages.append("frame \(serial) \(stage): \(error)")
                self.finish()
            }
            if self.finishing { self.finishIfDrained() }
            else if self.completedJobs % 60 == 0 { self.flush() }
        }
    }

    private func appearanceIsWrong(_ item: UINavigationItem, bar: UINavigationBar, expected: [Double], traits: UITraitCollection) -> Bool {
        let itemValues = [item.standardAppearance, item.scrollEdgeAppearance,
                          item.compactAppearance, item.compactScrollEdgeAppearance]
        let defaults: [UINavigationBarAppearance?] = [bar.standardAppearance, bar.scrollEdgeAppearance,
                                                     bar.compactAppearance, bar.compactScrollEdgeAppearance]
        for i in 0..<4 {
            let value = itemValues[i] ?? defaults[i] ?? bar.standardAppearance
            if value.backgroundEffect != nil { return true }
            guard let background = chromeRGBA(value.backgroundColor, traits: traits) else { return true }
            if zip(background, expected).contains(where: { abs($0.0 - $0.1) > 0.035 }) { return true }
            guard let shadow = chromeRGBA(value.shadowColor, traits: traits), shadow[3] < 0.01 else { return true }
            if let image = value.shadowImage, image.size != .zero { return true }
        }
        return false
    }

    private func inject(_ owners: [UIViewController], nav: UINavigationController, id: ObjectIdentifier) {
        // CONTROLLED LIFECYCLE TEST, not a claim about SwiftUI internals. Once per
        // real transition, replace all four public item appearances with copies,
        // preserving title/button attributes but reintroducing a separator.
        for owner in owners {
            let old = owner.navigationItem
            func replaced(_ source: UINavigationBarAppearance?) -> UINavigationBarAppearance {
                let copy = ((source ?? nav.navigationBar.standardAppearance).copy() as? UINavigationBarAppearance)!
                copy.shadowColor = UIColor.black.withAlphaComponent(0.7)
                copy.shadowImage = nil
                return copy
            }
            old.standardAppearance = replaced(old.standardAppearance)
            old.scrollEdgeAppearance = replaced(old.scrollEdgeAppearance)
            old.compactAppearance = replaced(old.compactAppearance)
            old.compactScrollEdgeAppearance = replaced(old.compactScrollEdgeAppearance)
        }
        injectedTransitions.insert(id)
        injectedAt[id] = frame
        event("controlledPublicItemOverride", String(transitionIDs[id] ?? 0))
    }

    @objc private func tick(_ link: CADisplayLink) {
        precondition(Thread.isMainThread)
        let callbackStarted = CACurrentMediaTime()
        guard CACurrentMediaTime() < expires else { finish(); return }
        guard let window, let nav = chromeNavigation(window.rootViewController), !nav.navigationBar.isHidden else { return }
        let bar = nav.navigationBar
        let traits = bar.traitCollection
        let rect = bar.convert(bar.bounds, to: window)
        guard rect.width > 1, rect.height > 1, rect.minY < window.bounds.maxY else { return }
        frame += 1
        let coordinator = nav.transitionCoordinator ?? nav.topViewController?.transitionCoordinator
        let id = coordinator.map { ObjectIdentifier($0 as AnyObject) }
        var owners = nav.viewControllers
        let from = coordinator?.viewController(forKey: .from)
        let to = coordinator?.viewController(forKey: .to)
        for owner in [from, to].compactMap({ $0 }) where !owners.contains(where: { $0 === owner }) { owners.append(owner) }
        if let id, transitionIDs[id] == nil {
            if let coordinator { retainedCoordinators.append(coordinator) }
            transitionIDs[id] = transitionIDs.count + 1
            transitionFirstFrame[id] = frame
            event("transitionBegan", String(transitionIDs[id]!))
            coordinator?.animate(alongsideTransition: nil) { [weak self] context in
                self?.event("transitionCompleted", context.isCancelled ? "cancelled" : "completed")
            }
        }
        if let coordinator, let id, config.inject, !injectedTransitions.contains(id),
           frame - (transitionFirstFrame[id] ?? frame) >= 3 {
            inject([from, to].compactMap { $0 }, nav: nav, id: id)
            event("injectionPercent", String(Double(coordinator.percentComplete)))
        }
        let expected = chromeRGBA(UIColor(ConcordTheme.pageBackground), traits: traits) ?? [0, 0, 0, 1]
        let checkedOwners = coordinator == nil ? [nav.topViewController].compactMap { $0 } : [from, to].compactMap { $0 }
        let wrong = checkedOwners.contains { appearanceIsWrong($0.navigationItem, bar: bar, expected: expected, traits: traits) }
        // Injected frame and next two display callbacks are explicit recovery
        // grace; genuine longer-lived replacement is a measurable regression.
        let afterInjection = id.flatMap { injectedAt[$0] }.map { frame - $0 }
        let eligible = frame > 3 && (afterInjection == nil || afterInjection! > 2)
        if coordinator != nil { activeFrames += 1 }
        if wrong && eligible {
            appearanceFailures += 1
            if let afterInjection, afterInjection > 2 { injectedAppearanceFailures += 1 }
            else { naturalAppearanceFailures += 1 }
        }
        var record: [String: Any] = ["frame": frame, "timestamp": link.timestamp,
            "targetTimestamp": link.targetTimestamp, "t": CACurrentMediaTime() - started,
            "phase": phase, "barRect": chromeRect(rect), "windowBounds": chromeRect(window.bounds),
            "safeAreaInsets": [Double(window.safeAreaInsets.top), Double(window.safeAreaInsets.bottom)],
            "scale": Double(window.screen.scale), "expectedBackgroundRGBA": expected,
            "actualNavigationWindowRect": chromeRect(nav.view.convert(nav.view.bounds, to: window)),
            "wallTimeUnix": Date().timeIntervalSince1970,
            "topOwner": nav.topViewController.map { String(describing: ObjectIdentifier($0)) } ?? "nil",
            "transition": ["active": coordinator != nil,
                "id": id.flatMap { transitionIDs[$0] } as Any? ?? NSNull(),
                "percentComplete": Double(coordinator?.percentComplete ?? 0),
                "interactive": coordinator?.isInteractive ?? false,
                "cancelled": coordinator?.isCancelled ?? false,
                "duration": coordinator?.transitionDuration ?? 0,
                "fromOwner": from.map { String(describing: ObjectIdentifier($0)) } ?? "nil",
                "toOwner": to.map { String(describing: ObjectIdentifier($0)) } ?? "nil"],
            "barAppearances": ["standard": chromeAppearance(bar.standardAppearance, traits: traits),
                "scrollEdge": chromeAppearance(bar.scrollEdgeAppearance, traits: traits),
                "compact": chromeAppearance(bar.compactAppearance, traits: traits),
                "compactScrollEdge": chromeAppearance(bar.compactScrollEdgeAppearance, traits: traits)],
            "items": owners.map { owner in ["owner": String(describing: ObjectIdentifier(owner)),
                "class": String(describing: type(of: owner)),
                "title": owner.navigationItem.title ?? "", "appearances": chromeAppearances(owner.navigationItem, traits: traits)] },
            "appearanceWrong": wrong, "eligibleForFailure": eligible,
            "framesSinceControlledOverride": afterInjection as Any? ?? NSNull()]
        guard pendingFrames < queueCapacity else {
            overflowErrors += 1
            errorMessages.append("frame \(frame): evidence queue saturated (\(pendingFrames)/\(queueCapacity))")
            finish()
            return
        }
        let captureStarted = CACurrentMediaTime()
        do {
            let snapshot = try autoreleasepool { try capture(window: window, barRect: rect, expected: expected) }
            let captureSeconds = CACurrentMediaTime() - captureStarted
            capturedSnapshots += 1
            record["mainCallbackSeconds"] = CACurrentMediaTime() - callbackStarted
            enqueue(snapshot, record: record, captureSeconds: captureSeconds)
        } catch {
            captureErrors += 1
            errorMessages.append("frame \(frame) capture: \(error)")
            finish()
        }
    }

    private func capture(window: UIWindow, barRect: CGRect, expected: [Double]) throws -> ChromePixelSnapshot {
        precondition(Thread.isMainThread)
        let crop = CGRect(x: barRect.minX, y: max(0, barRect.minY), width: barRect.width,
                          height: min(window.bounds.maxY, barRect.maxY + 14) - max(0, barRect.minY))
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.screen.scale
        format.preferredRange = .standard
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: crop.size, format: format)
        var drawn = false
        let rendered = renderer.image { context in
            context.cgContext.translateBy(x: -crop.minX, y: -crop.minY)
            drawn = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        guard drawn, let image = rendered.cgImage else { throw NSError(domain: "ChromeCapture", code: 1) }
        return ChromePixelSnapshot(image: image, crop: crop, barRect: barRect,
                                   scale: Double(format.scale), expected: expected)
    }

}

private struct ChromeWindowProbe: UIViewRepresentable {
    final class ProbeView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { ChromeRecorder.shared.attach(window) }
        }
    }
    func makeUIView(context: Context) -> ProbeView { ProbeView(frame: .zero) }
    func updateUIView(_ view: ProbeView, context: Context) {
        if let window = view.window { ChromeRecorder.shared.attach(window) }
    }
}

// A native leaf avoids SwiftUI container identifier propagation / Text
// collapsing. Publish both label and value explicitly; XCTest queries by ID
// across element types, rather than assuming SwiftUI emits StaticText.
private struct ChromeStateReadout: UIViewRepresentable {
    let value: String
    func makeUIView(context: Context) -> UILabel {
        let label = UILabel(frame: .zero)
        label.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        label.textAlignment = .center
        label.isAccessibilityElement = true
        label.accessibilityIdentifier = "chrome-state"
        label.accessibilityTraits = .staticText
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }
    func updateUIView(_ label: UILabel, context: Context) {
        label.text = value
        label.accessibilityLabel = value
        label.accessibilityValue = value
    }
}

private enum ChromeRoute: String, Hashable { case proxies, rules }

private struct ChromeHarnessRoot: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject private var recorder = ChromeRecorder.shared
    @State private var path: [ChromeRoute] = []
    @State private var actionClicks = 0
    private let config = ChromeRecorder.shared.config

    init() {
        let config = ChromeRecorder.shared.config
        ThemeStore.shared.appearance = config.dark ? .dark : .light
        ThemeStore.shared.accent = .blue
        ThemeStore.shared.customAccentHex = nil
        ThemeStore.shared.colorStyle = .vivid
        ThemeStore.shared.pureBlack = false
    }

    private func push(_ route: ChromeRoute) {
        recorder.begin("push-\(route.rawValue)")
        withAnimation { path.append(route) }
    }
    private var advanced: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("高级配置").font(.headline)
                Button("代理") { push(.proxies) }
                    .accessibilityIdentifier("push-proxies")
                Button("规则集") { push(.rules) }
                    .accessibilityIdentifier("push-rules")
                ForEach(0..<18) { i in
                    HStack { Text("高级设置 \(i + 1)"); Spacer(); Image(systemName: "chevron.right") }
                        .padding(12).background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
                }
            }.padding(16)
        }
        .background(ConcordTheme.pageBackground)
        .accessibilityIdentifier("page-advanced")
        .upstreamNavBar(title: "高级设置")
    }

    @ViewBuilder private func destination(_ route: ChromeRoute) -> some View {
        if route == .proxies {
            List {
                if config.empty {
                    Text("暂无代理").listRowSeparator(.hidden)
                        .listRowBackground(ConcordTheme.pageBackground)
                } else {
                    ForEach(0..<32) { i in
                        HStack { Text("代理 \(i + 1)"); Spacer(); Text("\(20 + i) ms") }
                            .listRowSeparator(.hidden).listRowBackground(ConcordTheme.cardBackground)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ConcordTheme.pageBackground)
            .upstreamNavBar(title: "代理")
            .modifier(FullScreenDragBack())
            .accessibilityIdentifier("page-proxies")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if config.empty { Text("暂无规则集") }
                    else {
                        ForEach(0..<30) { i in
                            Text("规则集 \(i + 1)").frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16).background(ConcordTheme.cardBackground, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            .background(ConcordTheme.pageBackground)
            .upstreamNavBar(title: "规则集")
            .modifier(FullScreenDragBack())
            .accessibilityIdentifier("page-rules")
        }
    }

    var body: some View {
        GeometryReader { outer in
            ZStack(alignment: .top) {
                Color.black.opacity(0.12).ignoresSafeArea()
                NavigationStack(path: $path) {
                    advanced.navigationDestination(for: ChromeRoute.self) { route in
                        destination(route)
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button {
                                        actionClicks += 1
                                        recorder.clicked()
                                    } label: { Image(systemName: "plus") }
                                    .accessibilityLabel("操作")
                                    .accessibilityIdentifier("toolbar-action")
                                }
                            }
                    }
                }
                .frame(width: min(config.width, outer.size.width),
                       height: min(config.height, outer.size.height))
                .applyOpaqueNavBarBackground()
                .tint(ConcordTheme.accent)
                .onChange(of: path) { old, new in
                    recorder.begin(new.count > old.count ? "push-depth-\(new.count)" : "pop-depth-\(new.count)")
                    recorder.event("pathDepth", String(new.count))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                VStack(spacing: 2) {
                    HStack(spacing: 16) {
                        Button("采样") { recorder.begin("gesture-or-scroll", seconds: 4) }
                            .accessibilityIdentifier("arm-capture")
                        Button("主题") {
                            recorder.begin("live-theme", seconds: 3)
                            theme.appearance = theme.appearance == .dark ? .light : .dark
                            theme.accent = theme.accent == .blue ? .magenta : .blue
                            recorder.event("theme", "\(theme.appearance.rawValue)/\(theme.accent.rawValue)")
                        }.accessibilityIdentifier("change-theme")
                        Button("保存") { recorder.finish() }.accessibilityIdentifier("save-evidence")
                    }
                    ChromeStateReadout(value: "depth:\(path.count) clicks:\(actionClicks) \(recorder.status)")
                        .frame(width: 280, height: 22)
                }
                .padding(6).background(ConcordTheme.cardBackground)
                .accessibilityElement(children: .contain)
            }
            .background(ChromeWindowProbe().frame(width: 0, height: 0))
        }
        .preferredColorScheme(theme.colorScheme)
        .environment(\.sizeCategory, .large)
    }
}

@main
private struct ChromeRenderApp: App {
    var body: some Scene { WindowGroup { ChromeHarnessRoot() } }
}
