import XCTest
import UIKit

// This target launches the real ConcordiOSApp. It never imports/constructs Views,
// injects NavigationStack/Core, or reads/writes a user device's container.
final class FullAppNavigationUITests: XCTestCase {
    private var app: XCUIApplication!
    private var serial = 0
    private let advanced = ["网络", "DNS", "附加规则", "脚本", "代理", "规则集", "筛选", "图标集", "模块", "主机名", "选项"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication(bundleIdentifier: "com.lumen.ios")
        // Native UserDefaults arguments, not production test hooks.
        app.launchArguments = ["-ConcordiOS.appLanguage", "zh-Hans", "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
    }
    override func tearDownWithError() throws {
        if let app = app, testRun?.hasSucceeded == false {
            attach(XCTAttachment(screenshot: XCUIScreen.main.screenshot()), "fullapp-failure-screen")
            attach(XCTAttachment(string: app.debugDescription), "fullapp-failure-AX")
        }
        app?.terminate()
    }
    private func attach(_ a: XCTAttachment, _ name: String) {
        a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func wait(_ message: String, timeout: TimeInterval = 12, _ predicate: @escaping () -> Bool) {
        let e = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in predicate() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [e], timeout: timeout), .completed, message)
    }
    private func button(_ token: String, exact: Bool = true) -> XCUIElement? {
        // Filter in the AX query BEFORE resolving hittability. The real first
        // dashboard exposes off-screen tab trees; checking every indexed
        // button exhausted the wait before reaching its visible Tools button.
        var predicates = [NSPredicate(format: "identifier == %@", token),
                          NSPredicate(format: "label == %@", token)]
        if !exact { predicates.append(NSPredicate(format: "label CONTAINS %@", token)) }
        for predicate in predicates {
            let matches = app.buttons.matching(predicate).allElementsBoundByIndex
            if let match = matches.first(where: { $0.exists && $0.isHittable }) { return match }
        }
        return nil
    }
    private func tap(_ token: String, exact: Bool = true) {
        wait("Real visible button missing: \(token)") { self.button(token, exact: exact) != nil }
        button(token, exact: exact)!.tap()
    }
    private func visibleText(_ value: String) -> XCUIElement? {
        app.staticTexts.matching(NSPredicate(format: "label == %@", value)).allElementsBoundByIndex
            .filter { $0.exists && $0.isHittable }.sorted { $0.frame.minY < $1.frame.minY }.first
    }
    private func title(_ value: String) {
        wait("Destination title absent: \(value)") { self.visibleText(value) != nil }
        XCTAssertFalse(app.staticTexts["配置不存在"].exists, "A push must not destroy the real new profile")
    }
    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    // A failed lookup is evidence, not a reason to tap a guessed coordinate.
    private func reveal(_ row: String) -> Bool {
        for direction in [false, true] {
            for _ in 0..<6 {
                if button(row, exact: false) != nil { return true }
                let surface = app.scrollViews.allElementsBoundByIndex.first { $0.isHittable }
                    ?? app.tables.allElementsBoundByIndex.first { $0.isHittable } ?? app!
                if direction { surface.swipeDown() } else { surface.swipeUp() }
            }
        }
        return button(row, exact: false) != nil
    }
    private func show(_ row: String) {
        guard reveal(row) else {
            checkpoint("missing-row-\(row)", heading: row, details: ["status": "BLOCKED", "reason": "No real AX button after bounded scrolling"])
            XCTFail("Real row missing after bounded scrolling: \(row); inspect AX"); return
        }
        tap(row, exact: false)
    }
    private func back() {
        // A body control can also be top-left (Requests' "连接" segment).
        // Resolve the actual visible native bar first; never choose by index
        // from the whole App's geometric candidates or silently take firstMatch.
        let nativeBars = app.navigationBars.allElementsBoundByIndex.filter {
            $0.exists && $0.isHittable && !$0.frame.isEmpty
        }
        if !nativeBars.isEmpty {
            XCTAssertEqual(nativeBars.count, 1, "Ambiguous active native bar; inspect AX attachment")
            guard nativeBars.count == 1 else { return }
            let candidates = nativeBars[0].buttons.matching(NSPredicate(
                format: "identifier == %@ OR label == %@", "arrow.left", "返回"
            )).allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
            XCTAssertEqual(candidates.count, 1, "Ambiguous real native back target; inspect AX attachment")
            guard candidates.count == 1 else { return }
            candidates[0].tap()
            return
        }
        if let labelled = button("返回") { labelled.tap(); return }
        // UpstreamBackButton does not promise an AX label. Do not pick an
        // arbitrary trailing control: require a real top-left 40pt+ hit target.
        let candidates = app.buttons.allElementsBoundByIndex.filter {
            $0.exists && $0.isHittable && $0.frame.minX < 40 && $0.frame.midY < 150
                && $0.frame.width >= 40 && $0.frame.height >= 40
        }.sorted { $0.frame.minX < $1.frame.minX }
        XCTAssertEqual(candidates.count, 1, "Ambiguous real back target; inspect AX attachment")
        candidates.first?.tap()
    }
    private func hub() {
        title("进阶配置")
        XCTAssertTrue(button("返回") != nil || app.buttons.allElementsBoundByIndex.contains { $0.isHittable && $0.frame.minX < 40 })
    }
    private func editor() {
        wait("New custom profile editor not preserved") {
            self.button("导入") != nil && self.button("外部资源", exact: false) != nil
                && self.button("更多", exact: false) != nil
        }
        XCTAssertFalse(app.staticTexts["配置不存在"].exists)
    }
    // Record a system screen PNG and actual edge-background RGB measurements.
    // Measurements are EVIDENCE, not an automatic black-line/visual PASS.
    private func checkpoint(_ name: String, heading: String, details: [String: Any] = [:],
                            screenshot: XCUIScreenshot? = nil, ax: String? = nil,
                            capturedAt: TimeInterval? = nil) {
        serial += 1
        let prefix = String(format: "fullapp-%03d-", serial) + name
        let wallTime = capturedAt ?? Date().timeIntervalSince1970
        let shot = screenshot ?? XCUIScreen.main.screenshot()
        attach(XCTAttachment(screenshot: shot), prefix + "-screen")
        attach(XCTAttachment(string: ax ?? app.debugDescription), prefix + "-AX")
        var record: [String: Any] = ["step": name, "heading": heading,
            "wallTimeUnix": wallTime, "recordedAtWallTimeUnix": Date().timeIntervalSince1970,
            "scope": "real-app-system-screenshot", "visual_acceptance": "REVIEW_REQUIRED"]
        record.merge(details) { _, value in value }
        func rect(_ r: CGRect) -> [Double] { [Double(r.minX), Double(r.minY), Double(r.width), Double(r.height)] }
        let nativeBars = app.navigationBars.allElementsBoundByIndex.filter { $0.exists && $0.isHittable && !$0.frame.isEmpty }
        let headers = app.staticTexts.matching(NSPredicate(format: "label == %@", heading)).allElementsBoundByIndex
            .filter { $0.exists && $0.isHittable && !$0.frame.isEmpty }
            + app.textFields.allElementsBoundByIndex.filter { $0.exists && $0.isHittable && $0.placeholderValue == heading }
        record["native_navigation_bar_frames_points"] = nativeBars.map { rect($0.frame) }
        record["heading_frames_points"] = headers.map { rect($0.frame) }
        record["native_header_frames_points"] = headers.filter { h in nativeBars.contains { $0.frame.intersects(h.frame) } }.map { rect($0.frame) }
        record["page_owned_header_frames_points"] = headers.filter { h in !nativeBars.contains { $0.frame.intersects(h.frame) } }.map { rect($0.frame) }
        let ids = ["customRules.pageBar", "customProviders.pageBar"]
        record["page_owned_bar_frames_points"] = ids.compactMap { id -> [String: Any]? in
            let bar = element(id)
            return bar.exists && !bar.frame.isEmpty ? ["identifier": id, "frame": rect(bar.frame)] : nil
        }
        if let header = visibleText(heading) { record["visible_header_frame_points"] = rect(header.frame) }
        // Empty frame arrays mean unavailable; never infer a page-owned bar's
        // frame from a native bar or from a hard-coded production geometry.
        if let cg = shot.image.cgImage, let header = visibleText(heading) {
            let w = cg.width, h = cg.height
            let sx = CGFloat(w) / app.frame.width, sy = CGFloat(h) / app.frame.height
            func sample(_ y: CGFloat) -> [String: Any] {
                let x0 = min(w-1, max(0, Int(3 * sx)))
                let y0 = min(h-1, max(0, Int(y * sy)))
                let rw = min(w-x0, max(1, Int(7 * sx)))
                let rh = min(h-y0, max(1, Int(3 * sy)))
                // Crop in CGImage top-left pixel coordinates BEFORE rendering;
                // row orientation inside the tiny ROI cannot change its mean.
                guard let crop = cg.cropping(to: CGRect(x: CGFloat(x0), y: CGFloat(y0),
                    width: CGFloat(rw), height: CGFloat(rh))) else { return ["error": "crop-failed"] }
                var rgba = [UInt8](repeating: 0, count: rw * rh * 4)
                let ok = rgba.withUnsafeMutableBytes { raw -> Bool in
                    guard let ctx = CGContext(data: raw.baseAddress, width: rw, height: rh,
                        bitsPerComponent: 8, bytesPerRow: rw * 4, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
                    ctx.draw(crop, in: CGRect(x: 0, y: 0, width: CGFloat(rw), height: CGFloat(rh)))
                    return true
                }
                guard ok else { return ["error": "bitmap-failed"] }
                var sum = [Double](repeating: 0, count: 3)
                var square = sum
                let n = Double(rw * rh)
                for pixel in 0..<(rw * rh) { for c in 0..<3 {
                    let v = Double(rgba[pixel*4+c]); sum[c] += v; square[c] += v*v
                }}
                let mean = sum.map { $0/n }
                let variance = (0..<3).map { max(0, square[$0]/n - mean[$0]*mean[$0]) }
                return ["pixel_rect": [x0,y0,rw,rh], "rgb_mean": mean, "rgb_variance": variance]
            }
            record["header_frame_points"] = [Double(header.frame.minX),Double(header.frame.minY),Double(header.frame.width),Double(header.frame.height)]
            record["top_background"] = sample(header.frame.midY)
            record["body_background"] = sample(header.frame.maxY + 36)
            record["pixel_dimensions"] = [w,h]
        }
        if let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .prettyPrinted]) {
            attach(XCTAttachment(data: data, uniformTypeIdentifier: "public.json"), prefix + "-samples.json")
        }
        print("FULL_APP_NAVIGATION_STEP \(name)")
    }

    private func settled(_ heading: String, verify: () -> Void) {
        verify()
        var last = CGRect.null
        var repeats = 0
        wait("Page did not settle at \(heading)") {
            // CustomProfileView's real title is a Button, not a guaranteed
            // standalone StaticText in SwiftUI's merged accessibility tree.
            let h = self.visibleText(heading) ?? (heading == "未命名" ? self.button(heading) : nil)
            guard let h = h else { return false }
            let f = h.frame
            if !last.isNull && abs(f.minX-last.minX) < 1 && abs(f.minY-last.minY) < 1 { repeats += 1 }
            else { repeats = 0 }
            last = f
            return repeats >= 2
        }
        verify()
    }
    private func nativeBar(_ heading: String) {
        title(heading)
        wait("Native bar/title missing after page-owned parent: \(heading)") {
            self.app.navigationBars.allElementsBoundByIndex.contains {
                $0.exists && $0.isHittable && $0.frame.intersects(self.visibleText(heading)?.frame ?? .zero)
            }
        }
    }
    private func postBack(_ name: String, heading: String, verify: () -> Void) {
        settled(heading, verify: verify)
        checkpoint(name, heading: heading, details: ["boundary": "post-back-settled", "status": "OBSERVED"])
    }
    private final class HeldCapture {
        let lock = NSLock()
        var shot: XCUIScreenshot?
        var started: TimeInterval = 0
        var finished: TimeInterval = 0
        var ax = ""
        var axFinished: TimeInterval = 0
    }
    // A textured title must translate in the HELD system screenshot. A drag
    // request or an unchanged final screenshot alone is not cancellation proof.
    private func translation(_ before: XCUIScreenshot, _ mid: XCUIScreenshot,
                             frame: CGRect, distance: CGFloat) -> [String: Any] {
        func patch(_ shot: XCUIScreenshot, _ shift: CGFloat) -> [UInt8]? {
            guard let cg = shot.image.cgImage else { return nil }
            let sx = CGFloat(cg.width) / app.frame.width, sy = CGFloat(cg.height) / app.frame.height
            let r = frame.insetBy(dx: -3, dy: -2).offsetBy(dx: shift, dy: 0)
            let roi = CGRect(x: r.minX*sx, y: r.minY*sy, width: r.width*sx, height: r.height*sy)
            guard roi.minX >= 0, roi.maxX <= CGFloat(cg.width), let crop = cg.cropping(to: roi) else { return nil }
            var data = [UInt8](repeating: 0, count: 64*24*4)
            let ok = data.withUnsafeMutableBytes { raw -> Bool in
                guard let c = CGContext(data: raw.baseAddress, width: 64, height: 24, bitsPerComponent: 8,
                    bytesPerRow: 256, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                c.draw(crop, in: CGRect(x: 0, y: 0, width: 64, height: 24)); return true
            }
            return ok ? data : nil
        }
        guard let original = patch(before, 0), let zero = patch(mid, 0) else { return ["movement_observed": false] }
        func error(_ p: [UInt8]) -> Double {
            var sum = 0.0
            for i in original.indices where i % 4 != 3 { sum += abs(Double(original[i])-Double(p[i])) }
            return sum / Double(64*24*3)
        }
        let zeroError = error(zero)
        var best = zeroError, shift: CGFloat = 0
        for dx in stride(from: CGFloat(12), through: distance + 24, by: CGFloat(3)) {
            if let p = patch(mid, dx), error(p) < best { best = error(p); shift = dx }
        }
        let moved = shift >= 12 && abs(shift-distance) < 26 && best < 24 && zeroError-best > 7
        return ["movement_observed": moved, "title_translation_points": Double(shift),
                "zero_shift_pixel_error": zeroError, "best_shift_pixel_error": best]
    }
    // Public XCTest touch injection. Native edge recognition is NOT assumed.
    // FullScreenDragBack is separately labelled content-offset + dismiss.
    private func cancelDrag(_ name: String, heading: String, contentOffset: Bool, verify: () -> Void) {
        settled(heading, verify: verify)
        guard let header = visibleText(heading) else { return }
        let oldFrame = header.frame
        let before = XCUIScreen.main.screenshot()
        checkpoint(name + "-pre-drag", heading: heading)
        let capture = HeldCapture(), group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 1.5) {
            let start = Date().timeIntervalSince1970
            let shot = XCUIScreen.main.screenshot()
            let end = Date().timeIntervalSince1970
            capture.lock.lock(); capture.started = start; capture.finished = end; capture.shot = shot; capture.lock.unlock()
            let ax = self.app.debugDescription
            capture.lock.lock(); capture.ax = ax; capture.axFinished = Date().timeIntervalSince1970; capture.lock.unlock()
            group.leave()
        }
        let x: CGFloat = contentOffset ? 0.24 : 0.01
        let distance = app.frame.width * 0.20
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.43))
        let end = start.withOffset(CGVector(dx: distance, dy: 0))
        let started = Date().timeIntervalSince1970
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 5)
        let returned = Date().timeIntervalSince1970
        let completed = group.wait(timeout: .now() + 12) == .success
        capture.lock.lock()
        let shot = capture.shot, ax = capture.ax, captured = capture.started, finished = capture.finished, axTime = capture.axFinished
        capture.lock.unlock()
        var evidence: [String: Any] = ["gesture_kind": contentOffset ? "FullScreenDragBack-content-offset-dismiss" : "native-edge-pop-candidate",
            "native_percent_driven_pop_claimed": false, "touch_start_wallTimeUnix": started,
            "touch_command_return_wallTimeUnix": returned, "mid_capture_complete": completed,
            "mid_screenshot_finished_wallTimeUnix": finished, "mid_AX_finished_wallTimeUnix": axTime,
            "geometry_timing": "post-release; use pre-drag title frame for pixel translation",
            "pre_drag_header_frame_points": [Double(oldFrame.minX),Double(oldFrame.minY),Double(oldFrame.width),Double(oldFrame.height)]]
        // The entire screenshot request must lie inside the touch command's
        // existing five-second conservative window. A request begun before
        // injection, or an unfinished AX/capture worker, is BLOCKED evidence.
        let captureComplete = completed && !ax.isEmpty && axTime >= finished
        let definitelyHeld = captured >= started && finished >= captured
            && finished < started + 5 && returned >= started + 5
        if let shot = shot {
            let movement = translation(before, shot, frame: oldFrame, distance: distance)
            evidence.merge(movement) { _, new in new }
            evidence["capture_during_held_touch"] = definitelyHeld
            let observed = captureComplete && definitelyHeld && movement["movement_observed"] as? Bool == true
            evidence["status"] = observed ? "MOVED_CANCEL_RETURN_REQUIRES_SAME_PAGE_CHECK" : "BLOCKED"
            evidence["reason"] = observed ? "Real title translation in held touch screenshot" : "NO_REAL_INTERACTIVE_POP_OR_CONTENT_MOVEMENT_PROVEN"
            checkpoint(name + "-mid-drag", heading: heading, details: evidence, screenshot: shot,
                       ax: ax.isEmpty ? "MID_AX_UNAVAILABLE" : ax, capturedAt: captured)
        } else {
            evidence["status"] = "BLOCKED"; evidence["reason"] = "MID_TOUCH_CAPTURE_UNAVAILABLE"
            checkpoint(name + "-mid-drag-unavailable", heading: heading, details: evidence)
        }
        settled(heading, verify: verify)
        guard let after = visibleText(heading) else { return }
        XCTAssertEqual(after.frame.minX, oldFrame.minX, accuracy: 2, "Cancelled drag did not restore same-page header X")
        XCTAssertEqual(after.frame.minY, oldFrame.minY, accuracy: 2, "Cancelled drag did not restore same-page header Y")
        evidence["same_page_after_release"] = true
        evidence["status"] = captureComplete && definitelyHeld && evidence["movement_observed"] as? Bool == true ? "OBSERVED_CANCEL_RETURN" : "BLOCKED"
        checkpoint(name + "-cancel-return", heading: heading, details: evidence)
    }
    private func completedDrag(_ name: String, heading: String, contentOffset: Bool,
                               parent: String, verifyParent: () -> Void, verifyChild: () -> Void) {
        settled(heading, verify: verifyChild)
        checkpoint(name + "-pre-completed-drag", heading: heading)
        let x: CGFloat = contentOffset ? 0.20 : 0.01
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.43)).press(forDuration: 0.05,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.43)),
            withVelocity: .slow, thenHoldForDuration: 0.3)
        let released = Date().timeIntervalSince1970
        checkpoint(name + "-drag-release-boundary", heading: parent, details: ["boundary": "drag-release",
            "touch_command_return_wallTimeUnix": released,
            "gesture_kind": contentOffset ? "FullScreenDragBack-content-offset-dismiss" : "native-edge-pop-candidate"])
        let parentPresent = parent == "工具" ? button("配置") != nil : visibleText(parent) != nil
        if parentPresent {
            postBack(name + "-completed-drag-post-back", heading: parent, verify: verifyParent)
        } else {
            verifyChild()
            checkpoint(name + "-completed-drag-blocked", heading: heading, details: ["status": "BLOCKED",
                "reason": "No completed real drag pop; using real back button, not gesture PASS",
                "gesture_kind": contentOffset ? "FullScreenDragBack-content-offset-dismiss" : "native-edge-pop-candidate"])
            back(); postBack(name + "-button-post-back", heading: parent, verify: verifyParent)
        }
    }
    private func toolsRoot() {
        wait("Tools root dock missing") { self.button("配置") != nil && self.button("工具") != nil }
        tap("工具") // Real tab re-selection scroll-to-top, no injected route.
        title("工具")
    }
    private func nativeToolsRoots() {
        let routes = ["常规", "关于", "免责声明", "资源", "快捷指令", "主题", "备份与恢复", "请求", "日志", "开发者模式"]
        for (i, route) in routes.enumerated() {
            toolsRoot()
            if !reveal(route) {
                checkpoint("T\(i+1)-unavailable", heading: "工具", details: ["status": "BLOCKED", "route": route,
                    "reason": "Real entry not visible; do not enable logging/developer settings to manufacture coverage"])
                continue
            }
            for attempt in 1...2 {
                if attempt > 1 { toolsRoot(); show(route) } else { tap(route, exact: false) }
                nativeBar(route)
                checkpoint("T\(i+1)-enter-\(attempt)", heading: route)
                if route == "关于" && attempt == 1 {
                    cancelDrag("tools-about", heading: route, contentOffset: false) { self.nativeBar(route) }
                    completedDrag("tools-about", heading: route, contentOffset: false, parent: "工具",
                                  verifyParent: { self.toolsRoot() }, verifyChild: { self.nativeBar(route) })
                } else {
                    checkpoint("T\(i+1)-pre-back-\(attempt)", heading: route)
                    back()
                }
                checkpoint("T\(i+1)-return-boundary-\(attempt)", heading: "工具", details: ["boundary": "post-back-before-tab-reset"])
                toolsRoot()
                postBack("T\(i+1)-post-back-\(attempt)", heading: "工具") { self.toolsRootWithoutTap() }
            }
        }
    }
    private func toolsRootWithoutTap() {
        title("工具"); XCTAssertNotNil(button("配置")); XCTAssertNotNil(button("工具"))
    }
    // A native confirmationDialog can expose a popover Sheet without a
    // Cancel button. Require its actual message and both destructive/save
    // actions; never confuse a background editor's Save/Cancel controls.
    private func scriptDirtyConfirmation() -> XCUIElement? {
        let sheets = app.sheets.allElementsBoundByIndex.filter {
            $0.exists && $0.staticTexts["是否保存更改？"].exists
                && $0.buttons["保存"].isHittable && $0.buttons["不保存"].isHittable
        }
        return sheets.count == 1 ? sheets[0] : nil
    }
    private func cancelScriptDirtyConfirmation() {
        guard let sheet = scriptDirtyConfirmation() else {
            XCTFail("Unique real script dirty confirmation missing"); return
        }
        let cancels = sheet.buttons.matching(NSPredicate(format: "label == %@", "取消"))
            .allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
        XCTAssertLessThanOrEqual(cancels.count, 1, "Ambiguous confirmation Cancel")
        guard cancels.count <= 1 else { return }
        if let cancel = cancels.first {
            cancel.tap()
        } else {
            // Use the system AX dismissal target, not guessed coordinates,
            // Escape, Save, or destructive discard. Ambiguity is a failure.
            let regions = app.otherElements.matching(NSPredicate(
                format: "identifier == %@ AND label == %@",
                "PopoverDismissRegion", "关闭弹出式窗口"
            )).allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
            XCTAssertEqual(regions.count, 1, "Unique real popover dismissal region missing")
            guard regions.count == 1 else { return }
            regions[0].tap()
        }
        wait("Script dirty confirmation did not dismiss") { self.scriptDirtyConfirmation() == nil }
    }
    private func scriptEditorCancel() {
        tap("添加脚本"); tap("从零开始")
        let name = app.textFields["未命名"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        wait("Real script template not loaded") {
            self.app.textViews.allElementsBoundByIndex.contains { $0.isHittable && ($0.value as? String)?.contains("main") == true }
        }
        guard let original = app.textViews.allElementsBoundByIndex.first(where: { $0.isHittable })?.value as? String,
              original.contains("main") else {
            XCTFail("Real editable script template unavailable; no dirty edit attempted"); return
        }
        checkpoint("script-editor-clean", heading: "未命名")
        name.tap(); name.typeText("Navigation unsaved draft")
        back()
        wait("Real dirty-back confirmation missing") { self.scriptDirtyConfirmation() != nil }
        checkpoint("script-dirty-back-confirm", heading: "是否保存更改？")
        cancelScriptDirtyConfirmation()
        wait("Cancel did not return same unsaved script") { (name.value as? String) == "Navigation unsaved draft" && self.button("不保存") == nil }
        XCTAssertEqual(app.textViews.allElementsBoundByIndex.first { $0.isHittable }?.value as? String, original)
        checkpoint("script-dirty-back-cancel-return", heading: "未命名", details: ["same_unsaved_title": true])
        back(); tap("不保存")
        postBack("script-discard-post-back", heading: "脚本") { self.destination("脚本") }
        XCTAssertFalse(app.staticTexts["Navigation unsaved draft"].exists)
        tap("添加脚本"); tap("从零开始")
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        wait("Reopened script draft not clean") { self.app.textViews.allElementsBoundByIndex.first { $0.isHittable }?.value as? String == original }
        XCTAssertNotEqual(name.value as? String, "Navigation unsaved draft")
        back(); postBack("script-clean-post-back", heading: "脚本") { self.destination("脚本") }
    }
    private func hostnameQuickCancel() {
        func open() {
            tap("添加"); tap("快速编辑"); nativeBar("主机名")
            wait("Real hostname editor absent") { self.app.textViews.allElementsBoundByIndex.contains { $0.isHittable } }
            XCTAssertNotNil(button("查找"))
        }
        open()
        let text = app.textViews.allElementsBoundByIndex.first { $0.isHittable }!
        guard let original = text.value as? String else {
            XCTFail("Real hostname baseline unreadable; no dirty edit attempted"); return
        }
        checkpoint("hostname-quick-clean", heading: "主机名")
        back(); destination("主机名")
        checkpoint("hostname-quick-clean-post-back", heading: "主机名")
        open()
        let edit = app.textViews.allElementsBoundByIndex.first { $0.isHittable }!
        // Deliberately INVALID text: valid dirty back auto-saves in production.
        // This never invokes onSave; do not use a valid test hostname here.
        edit.tap(); edit.typeText("\nnot a valid host\n")
        wait("Invalid text not entered in real editor") { (edit.value as? String)?.contains("not a valid host") == true }
        back(); XCTAssertTrue(app.alerts["无法保存"].waitForExistence(timeout: 5))
        checkpoint("hostname-invalid-back-confirm", heading: "无法保存")
        tap("取消")
        XCTAssertTrue((edit.value as? String)?.contains("not a valid host") == true)
        XCTAssertFalse(app.alerts["无法保存"].exists)
        checkpoint("hostname-invalid-cancel-return", heading: "主机名")
        back(); tap("放弃更改")
        destination("主机名"); checkpoint("hostname-invalid-discard-post-back", heading: "主机名")
        open()
        XCTAssertEqual(app.textViews.allElementsBoundByIndex.first { $0.isHittable }?.value as? String, original,
                       "Discard must not persist hostname changes")
        back(); destination("主机名")
        checkpoint("hostname-quick-reopened-post-back", heading: "主机名")
    }

    private func cancelAction(_ route: String) {
        switch route {
        case "网络":
            // There is no real trailing action on Network; exercise real MTU input.
            show("MTU")
            XCTAssertTrue(app.alerts["MTU"].waitForExistence(timeout: 5))
            checkpoint("network-mtu-dialog", heading: "MTU")
            tap("取消")
        case "DNS":
            tap("dns.addOverride")
            XCTAssertTrue(element("dns.addSheet").waitForExistence(timeout: 5))
            checkpoint("global-dns-add", heading: "添加覆写项")
            // SDK AX inherits the sheet identifier onto this real Button.
            // Match BOTH actual sheet identity and close semantics, never a
            // generic global close label or the nonexistent source-only ID.
            let closeButtons = app.buttons.matching(NSPredicate(
                format: "identifier == %@ AND label == %@", "dns.addSheet", "关闭"
            )).allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
            XCTAssertEqual(closeButtons.count, 1, "Ambiguous real DNS sheet close; inspect AX attachment")
            guard closeButtons.count == 1 else { return }
            closeButtons[0].tap()
        case "附加规则":
            tap("添加规则")
            wait("Real rule sheet absent") { self.button("关闭") != nil && self.button("保存") != nil }
            checkpoint("added-rule-form", heading: "添加规则")
            tap("关闭")
        case "脚本":
            tap("添加脚本"); tap("通过URL导入")
            XCTAssertTrue(app.alerts["通过URL导入"].waitForExistence(timeout: 5))
            checkpoint("script-url-alert", heading: "通过URL导入")
            tap("取消")
        case "代理":
            tap("proxies.add"); tap("proxies.addMenu.add")
            title("添加代理")
            checkpoint("proxy-add-form", heading: "添加代理")
            for (index, child) in ["代理类型", "加密方式"].enumerated() {
                show(child); nativeBar(child)
                checkpoint("proxy-picker-\(index)-entered", heading: child)
                back()
                title("添加代理")
                checkpoint("proxy-picker-\(index)-returned", heading: "添加代理")
            }
            tap("关闭")
        case "规则集":
            tap("添加规则集"); tap("通过URL导入")
            XCTAssertTrue(element("rulesetSingleURL").waitForExistence(timeout: 5))
            checkpoint("ruleset-url-sheet", heading: "通过URL导入")
            tap("关闭")
        case "筛选":
            tap("添加筛选")
            XCTAssertTrue(app.textFields["标签，必填"].waitForExistence(timeout: 5))
            checkpoint("filter-add-form", heading: "添加")
            tap("取消")
        case "图标集":
            tap("添加"); tap("通过URL导入")
            XCTAssertTrue(app.textFields["URL（必填）"].waitForExistence(timeout: 5))
            checkpoint("iconset-url-sheet", heading: "通过URL导入")
            tap("取消")
        case "模块":
            tap("导入模块"); tap("通过URL导入")
            wait("Real module URL dialog absent") { self.button("提交") != nil && self.button("取消") != nil }
            checkpoint("module-url-dialog", heading: "通过URL导入")
            tap("取消")
        case "主机名":
            tap("添加"); tap("添加")
            XCTAssertTrue(app.textFields["主机名"].waitForExistence(timeout: 5))
            checkpoint("hostname-add-dialog", heading: "添加")
            // The REAL dialog has no Cancel button. Tapping its scrim is its
            // production onDismiss path; never submit a hostname or invent UI.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.20)).tap()
            wait("Hostname scrim cancellation did not dismiss") { !self.app.textFields["主机名"].exists }
        case "选项":
            wait("Real MITM options content not loaded", timeout: 90) {
                self.app.switches["跳过服务器证书验证"].exists || self.visibleText("跳过服务器证书验证") != nil
            }
            // No trailing action exists here. Do not generate/install/export CA.
        default: XCTFail("Uncovered real route: \(route)")
        }
    }
    private func destination(_ route: String) {
        title(route)
        switch route {
        case "网络": wait("MTU absent") { self.button("MTU", exact: false) != nil }
        case "DNS": XCTAssertTrue(element("dns.addOverride").waitForExistence(timeout: 8))
        case "附加规则": wait("Added-rule action absent") { self.button("添加规则") != nil }
        case "脚本": wait("Script action absent") { self.button("添加脚本") != nil }
        case "代理": XCTAssertTrue(element("proxies.add").waitForExistence(timeout: 8))
        case "规则集": wait("Ruleset action absent") { self.button("添加规则集") != nil }
        case "筛选": wait("Filter action absent") { self.button("添加筛选") != nil }
        case "图标集": wait("Iconset action absent") { self.button("添加") != nil }
        case "模块": wait("Module action absent") { self.button("导入模块") != nil }
        case "主机名": wait("Hostname action absent") { self.button("添加") != nil }
        case "选项": wait("Options content absent", timeout: 90) {
            self.app.switches["跳过服务器证书验证"].exists || self.visibleText("跳过服务器证书验证") != nil
        }
        default: XCTFail("Unexpected route")
        }
    }
    private func customCancel(_ route: String) {
        switch route {
        case "规则":
            tap("customRules.add"); tap("customRules.menu.add")
            wait("Custom rule form absent") { self.button("取消") != nil && self.button("保存") != nil }
            checkpoint("custom-rule-form", heading: "添加规则")
            tap("取消")
        case "外部资源":
            tap("customProviders.add")
            XCTAssertNotNil(button("customProviders.menu.proxy"))
            XCTAssertNotNil(button("customProviders.menu.rule"), "Last wrapped menu item must remain tappable")
            checkpoint("custom-provider-menu", heading: "外部资源")
            tap("customProviders.menu.proxy")
            wait("Custom provider form absent") { self.button("取消") != nil && self.button("保存") != nil }
            checkpoint("custom-provider-form", heading: "添加代理提供方")
            tap("取消")
            tap("customProviders.add"); tap("customProviders.menu.rule")
            wait("Custom rule-provider form absent") { self.button("取消") != nil && self.button("保存") != nil }
            checkpoint("custom-rule-provider-form", heading: "添加规则提供方")
            tap("取消")
        case "DNS":
            tap("profileDns.addSetting")
            XCTAssertTrue(element("profileDns.addSheet").waitForExistence(timeout: 5))
            checkpoint("custom-dns-add", heading: "添加设置项")
            tap("profileDns.closeAddSheet")
        case "更多":
            for (index, child) in ["拨号代理", "NTP", "域名嗅探"].enumerated() {
                show(child); nativeBar(child)
                checkpoint(index == 0 ? "custom-dialers" : "custom-more-\(index)-native", heading: child)
                if child != "拨号代理" {
                    XCTAssertNotNil(button("添加设置项", exact: false), "Empty real NTP/sniffer should remain reachable without adding keys")
                }
                cancelDrag("custom-more-\(index)", heading: child, contentOffset: false) { self.nativeBar(child) }
                checkpoint("custom-more-\(index)-pre-back", heading: child)
                back(); postBack("custom-more-\(index)-post-back", heading: "更多") {
                    self.title("更多"); XCTAssertNotNil(self.button("拨号代理", exact: false))
                }
            }
        default: XCTFail("Unexpected custom route")
        }
    }
    private func nativeSecondary(_ route: String) {
        if route == "网络" {
            for (index, child) in ["路由地址", "排除路由地址"].enumerated() {
                show(child); nativeBar(child)
                XCTAssertNotNil(button("添加"))
                checkpoint(index == 0 ? "native-network-route-list" : "native-network-exclude-route-list", heading: child)
                tap("添加"); tap("添加")
                XCTAssertTrue(app.alerts["添加"].waitForExistence(timeout: 5))
                checkpoint("network-route-\(index)-add-dialog", heading: "添加")
                tap("取消"); nativeBar(child)
                checkpoint("network-route-\(index)-add-cancel-return", heading: child)
                tap("添加"); tap("快速编辑")
                wait("Real route quick editor absent") { self.app.textViews.allElementsBoundByIndex.contains { $0.isHittable } }
                checkpoint("network-route-\(index)-quick-editor", heading: "快速编辑")
                back(); nativeBar(child)
                checkpoint("network-route-\(index)-quick-cancel-return", heading: child)
                cancelDrag("network-route-\(index)", heading: child, contentOffset: false) { self.nativeBar(child) }
                completedDrag("network-route-\(index)", heading: child, contentOffset: false, parent: "网络",
                    verifyParent: { self.title("网络") }, verifyChild: { self.nativeBar(child) })
                postBack("network-route-\(index)-post-back", heading: "网络") { self.title("网络") }
                // Re-enter the same native child after return, not just sibling.
                show(child); nativeBar(child)
                checkpoint("network-route-\(index)-reentered", heading: child)
                back(); postBack("network-route-\(index)-reentered-post-back", heading: "网络") { self.title("网络") }
            }
            // Parent was scrolled to route rows: MTU lives above them.
            XCTAssertTrue(reveal("MTU"))
        } else if route == "图标集" {
            tap("暂无图标集", exact: false); nativeBar("预览：默认")
            XCTAssertNotNil(button("搜索"))
            checkpoint("native-iconset-preview", heading: "预览：默认")
            tap("搜索"); tap("搜索")
            cancelDrag("iconset-preview", heading: "预览：默认", contentOffset: false) { self.nativeBar("预览：默认") }
            completedDrag("iconset-preview", heading: "预览：默认", contentOffset: false, parent: "图标集",
                verifyParent: { self.destination("图标集") }, verifyChild: { self.nativeBar("预览：默认") })
            postBack("iconset-preview-post-back", heading: "图标集") { self.destination("图标集") }
        } else if route == "脚本" {
            scriptEditorCancel()
        } else if route == "主机名" {
            hostnameQuickCancel()
            cancelDrag("hostname-fullscreen", heading: "主机名", contentOffset: true) { self.destination("主机名") }
        } else if route == "规则集" {
            checkpoint("provider-detail-unavailable", heading: route, details: ["status": "BLOCKED",
                "reason": "ProviderDetailView requires real running tunnel or sample mode; neither allowed in live VPN-off test"])
        }
    }
    func testFullAppNavigation() throws {
        tap("工具"); nativeToolsRoots(); toolsRoot()
        show("进阶配置"); hub()
        checkpoint("advanced-hub", heading: "进阶配置")
        for (index, route) in advanced.enumerated() {
            for attempt in 1...2 {
                hub(); show(route); destination(route)
                checkpoint("A\(index+1)-enter-\(attempt)", heading: route)
                if attempt == 1 {
                    cancelAction(route); destination(route)
                    checkpoint("A\(index+1)-cancelled", heading: route)
                    nativeSecondary(route)
                }
                if route == "主机名" && attempt == 1 {
                    completedDrag("hostname-fullscreen", heading: route, contentOffset: true, parent: "进阶配置",
                                  verifyParent: { self.hub() }, verifyChild: { self.destination(route) })
                } else {
                    checkpoint("A\(index+1)-pre-back-\(attempt)", heading: route)
                    back(); hub()
                }
                checkpoint("A\(index+1)-back-\(attempt)", heading: "进阶配置")
                postBack("A\(index+1)-post-back-\(attempt)", heading: "进阶配置") { self.hub() }
            }
        }
        checkpoint("advanced-hub-pre-back", heading: "进阶配置")
        back()
        wait("Tools dock did not return") { self.button("配置") != nil }
        checkpoint("tools-root-returned", heading: "工具")
        toolsRoot(); postBack("tools-root-post-back", heading: "工具") { self.toolsRootWithoutTap() }
        tap("配置")
        if button("profiles.add") != nil { tap("profiles.add") }
        else { tap("添加配置") }
        tap("profiles.addMenu.custom")
        editor(); checkpoint("new-custom-editor", heading: "未命名")
        let custom = ["规则", "外部资源", "DNS", "更多"]
        for (index, route) in custom.enumerated() {
            for attempt in 1...2 {
                editor(); show(route); title(route)
                if route == "规则" { XCTAssertTrue(element("customRules.pageBar").exists) }
                if route == "外部资源" { XCTAssertTrue(element("customProviders.pageBar").exists) }
                if route == "DNS" {
                    XCTAssertTrue(element("profileDns.addSetting").exists)
                    nativeBar("DNS")
                    if attempt == 1 { cancelDrag("custom-dns", heading: "DNS", contentOffset: false) {
                        self.nativeBar("DNS"); XCTAssertTrue(self.element("profileDns.addSetting").exists)
                    } }
                }
                if route == "更多" { XCTAssertTrue(button("拨号代理", exact: false) != nil) }
                checkpoint("C\(index+1)-enter-\(attempt)", heading: route)
                if attempt == 1 { customCancel(route); title(route)
                    checkpoint("C\(index+1)-cancelled", heading: route) }
                checkpoint("C\(index+1)-pre-back-\(attempt)", heading: route)
                back(); editor()
                checkpoint("C\(index+1)-back-\(attempt)", heading: "未命名")
                postBack("C\(index+1)-post-back-\(attempt)", heading: "未命名") { self.editor() }
            }
        }
        // Root back intentionally discards the untouched NEW draft. Child backs
        // above must not discard it; no rename, save, activate, VPN or import.
        checkpoint("custom-editor-root-pre-back", heading: "未命名")
        back()
        wait("Profiles root not restored") { self.button("添加配置") != nil || self.button("profiles.add") != nil }
        checkpoint("profiles-root-returned", heading: "配置")
        postBack("profiles-root-post-back", heading: "配置") {
            XCTAssertTrue(self.button("添加配置") != nil || self.button("profiles.add") != nil)
            XCTAssertFalse(self.app.staticTexts["配置不存在"].exists)
        }
        print("FULL_APP_NAVIGATION_COMPLETE 11+4; VISUAL_REVIEW_REQUIRED; VPN_NOT_STARTED")
    }
}
