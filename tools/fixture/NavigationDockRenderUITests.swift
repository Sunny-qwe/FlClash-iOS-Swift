import XCTest
import UIKit

final class NavigationDockRenderTests: XCTestCase {
    private var runningApp: XCUIApplication?
    private struct Measurement {
        let json: [String: Any]
        let frames: [String: [Double]]
        func rect(_ name: String) throws -> CGRect {
            guard let v = frames[name], v.count == 4 else {
                throw NSError(domain: "DockRender", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Missing rendered frame: \(name)"])
            }
            return CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
        }
    }

    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDownWithError() throws {
        if let app = runningApp {
            if testRun?.hasSucceeded == false { attachScreenshot(app, name: "failure-screen") }
            app.terminate()
        }
    }

    private func launch(width: Int, selected: Int, legacy: Bool = false) -> XCUIApplication {
        runningApp?.terminate()
        let app = XCUIApplication()
        app.launchArguments = ["--viewport", "\(width)", "--selected", "\(selected)"]
        if legacy { app.launchArguments.append("--legacy-centering") }
        app.launch()
        runningApp = app
        XCTAssertTrue(app.staticTexts["render-measurements"].waitForExistence(timeout: 15))
        return app
    }

    private func measured(_ app: XCUIApplication, selected: Int) throws -> Measurement {
        let deadline = Date().addingTimeInterval(12)
        var last = ""
        var stableValue = ""
        var stableSince = Date()
        while Date() < deadline {
            if let string = app.staticTexts["render-measurements"].value as? String {
                last = string
                if let data = string.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let frames = json["frames"] as? [String: [Double]],
                   let observed = json["selection"] as? Int, observed == selected {
                    let result = Measurement(json: json, frames: frames)
                    if let lens = try? result.rect("lens"),
                       let button = try? result.rect("button-\(selected)"),
                       frames.count >= 7, abs(lens.midX - button.midX) < 0.75,
                       abs(lens.midY - button.midY) < 0.75 {
                        if stableValue != string {
                            stableValue = string
                            stableSince = Date()
                        } else if Date().timeIntervalSince(stableSince) >= 0.5 {
                            return result
                        }
                    }
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        throw NSError(domain: "DockRender", code: 2,
                      userInfo: [NSLocalizedDescriptionKey: "Real frame/selection/lens never settled: \(last)"])
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name + ".png"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func attach(_ value: Measurement, app: XCUIApplication, name: String) throws {
        var payload = value.json
        let dock = try value.rect("dock")
        var local: [String: [Double]] = [:]
        var native: [String: [Double]] = [:]
        for index in 0..<4 {
            let rect = try value.rect("button-\(index)")
            local["button-\(index)"] = [Double(rect.minX - dock.minX), Double(rect.minY - dock.minY),
                                        Double(rect.width), Double(rect.height)]
            let ax = app.buttons["dock-tab-\(index)"].frame
            native["button-\(index)"] = [Double(ax.minX), Double(ax.minY), Double(ax.width), Double(ax.height)]
        }
        let lens = try value.rect("lens")
        local["lens"] = [Double(lens.minX - dock.minX), Double(lens.minY - dock.minY),
                         Double(lens.width), Double(lens.height)]
        payload["localFrames"] = local
        payload["nativeAccessibilityFrames"] = native
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = name + ".frames.json"
        attachment.lifetime = .keepAlways
        add(attachment)
        attachScreenshot(app, name: name)
        // Lossless horizontal crop of the REAL screen capture, never a redraw.
        // A 390pt viewport at actual 3x therefore has a 1170px-wide artifact;
        // its height remains that of the chosen Simulator, not a faked 2532px.
        let viewport = try value.rect("viewport")
        let screenshot = app.screenshot().image
        guard let raw = screenshot.cgImage else {
            XCTFail("Native screenshot has no image data")
            return
        }
        let ratio = CGFloat(raw.width) / app.frame.width
        let crop = CGRect(x: (viewport.minX - app.frame.minX) * ratio, y: 0,
                          width: viewport.width * ratio, height: CGFloat(raw.height)).integral
        guard let pixels = raw.cropping(to: crop),
              let png = UIImage(cgImage: pixels).pngData() else {
            XCTFail("Could not crop the native viewport screenshot")
            return
        }
        XCTAssertEqual(pixels.width, Int((viewport.width * 3).rounded()))
        let viewportAttachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        viewportAttachment.name = name + ".viewport-\(pixels.width)px.png"
        viewportAttachment.lifetime = .keepAlways
        add(viewportAttachment)
    }

    private func within(_ inner: CGRect, _ outer: CGRect, _ message: String) {
        XCTAssertTrue(outer.insetBy(dx: -1, dy: -1).contains(inner),
                      "\(message): actual=\(inner), container=\(outer)")
    }

    private func validate(_ value: Measurement, app: XCUIApplication, width: Int, selection: Int) throws {
        let audit = try XCTUnwrap(value.json["paletteAudit"] as? [String: Any])
        let colors = try XCTUnwrap(audit["light"] as? [String: String])
        XCTAssertEqual(colors, ["page": "#EFEDF0", "card": "#FCF8F9", "sheet": "#FCF8F9",
            "lens": "#EFEDF0", "tonal": "#EFEDF0", "soft": "#EFEDF0", "primary": "#007AFF",
            "onPrimary": "#FFFFFF", "onSurface": "#181C23", "onSurfaceVariant": "#414755"],
            "Resolved UIColor values must match the pinned upstream default light roles")
        XCTAssertNotEqual(audit["darkPage"] as? String, "#EFEDF0")
        XCTAssertEqual(audit["pureBlackPage"] as? String, "#000000")
        for key in ["customGuard", "softGuard", "customHexGuard"] {
            XCTAssertEqual(audit[key] as? Bool, false, "Default-blue HCT roles must not override \(key)")
        }
        let dock = try value.rect("dock")
        let viewport = try value.rect("viewport")
        XCTAssertEqual(viewport.width, CGFloat(width), accuracy: 0.75)
        XCTAssertEqual(value.json["scale"] as? Double, 3.0, "Use a real 3x iPhone Simulator")
        XCTAssertGreaterThanOrEqual(app.frame.width, 430, "430pt viewport must fit physical Simulator screen")
        within(dock, viewport, "Dock must fit logical viewport")
        within(dock, app.frame, "Dock must fit real screen")
        var previous: CGFloat = -.infinity
        for index in 0..<4 {
            let actual = try value.rect("button-\(index)")
            XCTAssertGreaterThan(actual.width, 32)
            XCTAssertGreaterThanOrEqual(actual.height, 44)
            within(actual, dock, "Button \(index) must be wholly in bar")
            within(actual, viewport, "Button \(index) must be wholly visible")
            within(actual, app.frame, "Button \(index) must fit real screen")
            XCTAssertGreaterThan(actual.midX, previous, "Four native buttons must be left-to-right")
            previous = actual.midX
            let button = app.buttons["dock-tab-\(index)"]
            XCTAssertTrue(button.exists)
            XCTAssertTrue(button.isHittable, "Native button \(index) must be hittable; especially 工具")
            let ax = button.frame
            // Independent UIKit/AX read-back: the background probes must observe
            // exactly the native button position, not un-offset layout wrappers.
            XCTAssertEqual(ax.midX, actual.midX, accuracy: 1)
            XCTAssertEqual(ax.midY, actual.midY, accuracy: 1)
            XCTAssertEqual(ax.width, actual.width, accuracy: 1)
            XCTAssertEqual(ax.height, actual.height, accuracy: 1)
        }
        let first = try value.rect("button-0")
        XCTAssertLessThanOrEqual(first.midX - dock.minX, dock.width / 4 + 1,
                                 "First item belongs in LEFT quarter, never screen center")
        let lens = try value.rect("lens")
        let selected = try value.rect("button-\(selection)")
        within(lens, dock, "Selected lens must remain inside dock")
        XCTAssertEqual(lens.midX, selected.midX, accuracy: 0.75)
        XCTAssertEqual(lens.midY, selected.midY, accuracy: 0.75)
        XCTAssertGreaterThanOrEqual(lens.width + 1, selected.width)
    }

    private func checkpoint(_ app: XCUIApplication, width: Int, selection: Int) throws {
        let value = try measured(app, selected: selection)
        // Save real evidence BEFORE assertions, including when the regression returns.
        try attach(value, app: app, name: "width\(width)-selection\(selection)")
        try validate(value, app: app, width: width, selection: selection)
    }

    func testProductionRenderedFramesAndNativeTaps() throws {
        let main = launch(width: 390, selected: 0)
        try checkpoint(main, width: 390, selection: 0)
        for index in 1..<4 {
            main.buttons["dock-tab-\(index)"].tap()
            try checkpoint(main, width: 390, selection: index)
        }
        for width in [320, 430] {
            let app = launch(width: width, selected: 3)
            // Force a genuine route callback from each edge, not a no-op tap on
            // an already selected tool. Four frames are checked in each case.
            app.buttons["dock-tab-0"].tap()
            _ = try measured(app, selected: 0)
            app.buttons["dock-tab-3"].tap()
            try checkpoint(app, width: width, selection: 3)
        }
    }

    #if VERIFY_REGRESSION
    func testRegressionNegativeControl() throws {
        let fixedApp = launch(width: 390, selected: 0)
        let fixed = try measured(fixedApp, selected: 0)
        let baseline = try fixed.rect("button-0")
        let app = launch(width: 390, selected: 0, legacy: true)
        let old = try measured(app, selected: 0)
        try attach(old, app: app, name: "EXPECTED-OLD-FAILURE-width390-selection0")
        let bar = try old.rect("dock")
        let first = try old.rect("button-0")
        let tools = try old.rect("button-3")
        let viewport = try old.rect("viewport")
        // Old failure is a required observation, NOT an expected-failure mask.
        // A compile/launch/probe failure still fails this test normally.
        XCTAssertGreaterThan(first.midX - baseline.midX, 80, "Reverse mutation must visibly shift native layout")
        XCTAssertGreaterThan(first.midX - viewport.minX, viewport.width * 0.4)
        XCTAssertLessThan(first.midX - viewport.minX, viewport.width * 0.65)
        XCTAssertGreaterThan(tools.maxX, bar.maxX + 40, "Old rightmost hit target must overflow bar")
        XCTAssertEqual(app.buttons["dock-tab-0"].frame.midX, first.midX, accuracy: 1)
        XCTAssertGreaterThan(tools.maxX, app.frame.maxX, "Old 工具 must extend outside screen")
    }
    #endif
}
