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
        let all = app.buttons.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
        return all.first { $0.identifier == token } ?? all.first { $0.label == token }
            ?? (exact ? nil : all.first { $0.label.contains(token) })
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
    private func show(_ row: String) {
        for _ in 0..<10 {
            if button(row, exact: false) != nil { tap(row, exact: false); return }
            if let scroll = app.scrollViews.allElementsBoundByIndex.first(where: { $0.isHittable }) {
                scroll.swipeUp()
            } else if let table = app.tables.allElementsBoundByIndex.first(where: { $0.isHittable }) {
                table.swipeUp()
            } else { app.swipeUp() }
        }
        XCTFail("Real row not found after bounded scrolling: \(row)")
    }
    private func back() {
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
    private func checkpoint(_ name: String, heading: String) {
        serial += 1
        let prefix = String(format: "fullapp-%03d-", serial) + name
        let shot = XCUIScreen.main.screenshot()
        attach(XCTAttachment(screenshot: shot), prefix + "-screen")
        attach(XCTAttachment(string: app.debugDescription), prefix + "-AX")
        var record: [String: Any] = ["step": name, "heading": heading,
            "scope": "real-app-system-screenshot", "visual_acceptance": "REVIEW_REQUIRED"]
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
            tap("dns.closeAddSheet")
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
            tap("customProviders.add"); tap("customProviders.menu.proxy")
            wait("Custom provider form absent") { self.button("取消") != nil && self.button("保存") != nil }
            checkpoint("custom-provider-form", heading: "添加代理提供方")
            tap("取消")
        case "DNS":
            tap("profileDns.addSetting")
            XCTAssertTrue(element("profileDns.addSheet").waitForExistence(timeout: 5))
            checkpoint("custom-dns-add", heading: "添加设置项")
            tap("profileDns.closeAddSheet")
        case "更多":
            // No trailing button exists. Verify real deeper destination/back.
            show("拨号代理"); title("拨号代理")
            checkpoint("custom-dialers", heading: "拨号代理")
            back(); title("更多")
        default: XCTFail("Unexpected custom route")
        }
    }
    private func nativeSecondary(_ route: String) {
        if route == "网络" {
            show("路由地址")
            title("路由地址")
            wait("Native route-list bar did not recover after hidden parent") {
                self.app.navigationBars.allElementsBoundByIndex.contains { $0.exists && $0.isHittable }
                    && self.button("添加") != nil
            }
            checkpoint("native-network-route-list", heading: "路由地址")
            tap("添加"); tap("添加")
            XCTAssertTrue(app.alerts["添加"].waitForExistence(timeout: 5))
            tap("取消")
            back(); title("网络")
        } else if route == "图标集" {
            // Empty illustration is a real Button that previews the built-in pack.
            tap("暂无图标集", exact: false)
            title("预览：默认")
            wait("Native icon preview bar did not recover after hidden parent") {
                self.app.navigationBars.allElementsBoundByIndex.contains { $0.exists && $0.isHittable }
                    && self.button("搜索") != nil
            }
            checkpoint("native-iconset-preview", heading: "预览：默认")
            tap("搜索"); tap("搜索")
            back(); destination("图标集")
        }
        // ProviderDetailView is NOT reachable in live VPN-off production:
        // openProviderPreview gates it on TunnelManager.isRunning || .sample.
        // Never turn on VPN or switch to sample merely to manufacture coverage.
    }
    func testFullAppNavigation() throws {
        tap("工具")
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
                back(); hub()
                checkpoint("A\(index+1)-back-\(attempt)", heading: "进阶配置")
            }
        }
        back()
        wait("Tools dock did not return") { self.button("配置") != nil }
        checkpoint("tools-root-returned", heading: "工具")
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
                if route == "DNS" { XCTAssertTrue(element("profileDns.addSetting").exists) }
                if route == "更多" { XCTAssertTrue(button("拨号代理", exact: false) != nil) }
                checkpoint("C\(index+1)-enter-\(attempt)", heading: route)
                if attempt == 1 { customCancel(route); title(route)
                    checkpoint("C\(index+1)-cancelled", heading: route) }
                back(); editor()
                checkpoint("C\(index+1)-back-\(attempt)", heading: "未命名")
            }
        }
        // Root back intentionally discards the untouched NEW draft. Child backs
        // above must not discard it; no rename, save, activate, VPN or import.
        back()
        wait("Profiles root not restored") { self.button("添加配置") != nil || self.button("profiles.add") != nil }
        checkpoint("profiles-root-returned", heading: "配置")
        print("FULL_APP_NAVIGATION_COMPLETE 11+4; VISUAL_REVIEW_REQUIRED; VPN_NOT_STARTED")
    }
}
