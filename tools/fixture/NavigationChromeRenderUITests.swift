import XCTest

// The same XCTest is compiled/run unchanged for OLD_A, FIXED and OLD_B. It
// asserts interaction/navigation correctness, not an expected visual outcome;
// the runner compares frame evidence so an OLD run can complete and be audited.
final class NavigationChromeRenderUITests: XCTestCase {
    private func stateText(_ app: XCUIApplication) -> String {
        let state = app.descendants(matching: .any).matching(identifier: "chrome-state").firstMatch
        guard state.exists else { return "<missing chrome-state>" }
        return (state.value as? String ?? "") + " " + state.label
    }
    private func waitState(_ token: String, app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        // Requery the native leaf on every poll; do not assume StaticText or
        // that SwiftUI exposes the displayed string as label rather than value.
        let predicate = NSPredicate { _, _ in self.stateText(app).contains(token) }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: app)
        let result = XCTWaiter.wait(for: [expectation], timeout: 10)
        if result != .completed {
            let tree = XCTAttachment(string: "wanted: \(token)\nstate: \(stateText(app))\n\n\(app.debugDescription)")
            tree.name = "chrome-state-timeout-accessibility-tree"
            tree.lifetime = .keepAlways
            add(tree)
            screenshot("chrome-state-timeout-screen")
        }
        XCTAssertEqual(result, .completed, "Fixture state missing token \(token); actual \(stateText(app))", file: file, line: line)
    }
    private func waitDepth(_ depth: Int, app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        waitState("depth:\(depth)", app: app, file: file, line: line)
    }
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    private func save(_ app: XCUIApplication) {
        app.buttons["save-evidence"].tap()
        waitState("saved", app: app)
    }
    private func back(_ app: XCUIApplication) {
        // Real extracted UpstreamBackButton remains unchanged, including its
        // accessibility behavior and press style. Its leading target is the
        // first native navigation-bar button; trailing action is added last.
        let buttons = app.navigationBars.buttons.allElementsBoundByIndex
        let candidate = buttons.first { $0.identifier != "toolbar-action" && $0.label != "操作" }
        XCTAssertNotNil(candidate, "Production 44pt back target must exist")
        guard let candidate else { return }
        XCTAssertGreaterThanOrEqual(candidate.frame.width, 40)
        XCTAssertTrue(candidate.isHittable)
        candidate.tap()
    }

    func testProductionChromeTransitions() throws {
        continueAfterFailure = false
        let matrix: [(Int, Int, Bool, Bool, Bool)] = [
            (320, 568, false, false, false), (320, 568, true, true, false),
            (390, 844, false, false, false), (390, 844, true, true, false),
            (430, 932, false, false, false), (430, 932, true, true, false),
            (390, 844, false, false, true), (390, 844, true, true, true)
        ]
        for (width, height, empty, dark, injection) in matrix {
            let id = "w\(width)-h\(height)-\(empty ? "empty" : "populated")-\(dark ? "dark" : "light")-\(injection ? "controlled" : "natural")"
            try XCTContext.runActivity(named: id) { _ in
                let app = XCUIApplication()
                app.launchArguments = ["--width", String(width), "--height", String(height), "--session", id]
                if empty { app.launchArguments.append("--empty") }
                if dark { app.launchArguments.append("--dark") }
                if injection { app.launchArguments.append("--controlled-item-override") }
                app.launch()
                XCTAssertTrue(app.buttons["push-proxies"].waitForExistence(timeout: 10))
                XCTAssertTrue(app.staticTexts["高级设置"].firstMatch.exists)
                waitDepth(0, app: app)
                app.buttons["push-proxies"].tap()
                waitDepth(1, app: app)
                XCTAssertTrue(app.staticTexts["代理"].firstMatch.exists, "Production toolbar title remains present")
                let action = app.buttons["toolbar-action"]
                XCTAssertTrue(action.waitForExistence(timeout: 5))
                XCTAssertTrue(action.isHittable, "No diagnostic/repair overlay may eat toolbar taps")
                action.tap()
                waitState("clicks:1", app: app)
                screenshot(id + "-proxies")
                back(app)
                waitDepth(0, app: app)
                app.buttons["push-rules"].tap()
                waitDepth(1, app: app)
                XCTAssertTrue(app.staticTexts["规则集"].firstMatch.exists)
                action.tap()
                waitState("clicks:2", app: app)
                app.buttons["change-theme"].tap()
                screenshot(id + "-live-theme")

                // Observe the ACTUAL production FullScreenDragBack. It is not a
                // UIPercentDrivenInteractiveTransition: the content tracks the
                // finger and dismiss() starts a native pop only on completion.
                // Hold at the short displacement to remove velocity and cancel.
                app.buttons["arm-capture"].tap()
                let content = app.scrollViews.firstMatch
                XCTAssertTrue(content.exists)
                let start = content.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.55))
                let cancel = content.coordinate(withNormalizedOffset: CGVector(dx: 0.27, dy: 0.55))
                start.press(forDuration: 0.05, thenDragTo: cancel,
                            withVelocity: XCUIGestureVelocity(rawValue: 90), thenHoldForDuration: 0.8)
                waitDepth(1, app: app)
                XCTAssertTrue(app.staticTexts["规则集"].firstMatch.exists, "Cancelled gesture must keep source page/title")
                screenshot(id + "-gesture-cancelled")

                app.buttons["arm-capture"].tap()
                let complete = content.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.55))
                start.press(forDuration: 0.05, thenDragTo: complete,
                            withVelocity: XCUIGestureVelocity(rawValue: 250), thenHoldForDuration: 0.2)
                waitDepth(0, app: app)
                XCTAssertTrue(app.buttons["push-proxies"].isHittable)
                screenshot(id + "-gesture-completed")
                save(app)
                app.terminate()
            }
        }
    }
}
