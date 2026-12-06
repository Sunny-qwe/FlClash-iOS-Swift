import XCTest
import UIKit

final class UIRepairRenderTests: XCTestCase {
    override func setUp() { continueAfterFailure=false }
    func launch(_ width:Int=390,_ extra:[String]=[]) -> XCUIApplication {
        let app=XCUIApplication()
        app.launchArguments=["--viewport",String(width)]+extra
        app.launch()
        XCTAssertTrue(app.staticTexts["ui-measurements"].waitForExistence(timeout:10))
        let ready=NSPredicate { _,_ in
            guard let frames=self.measurements(app)["frames"] as? [String:[Double]],
                  let viewport=frames["viewport"], viewport[2]>0 else { return false }
            return extra.contains("--mode") ? frames["dns"] != nil : frames["group"] != nil
        }
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:ready,object:nil)],timeout:10),.completed)
        return app
    }
    func measurements(_ app:XCUIApplication) -> [String:Any] {
        guard let text=app.staticTexts["ui-measurements"].value as? String,
              let data=text.data(using:.utf8),let o=try? JSONSerialization.jsonObject(with:data) as? [String:Any] else { return [:] }
        return o
    }
    func rect(_ app:XCUIApplication,_ key:String) throws -> CGRect {
        let f=try XCTUnwrap(measurements(app)["frames"] as? [String:[Double]])
        let r=try XCTUnwrap(f[key]);XCTAssertEqual(r.count,4)
        return CGRect(x:r[0],y:r[1],width:r[2],height:r[3])
    }
    func rgb(_ shot:XCUIScreenshot,_ point:CGPoint,_ app:XCUIApplication) throws -> [Int] {
        let cg=try XCTUnwrap(shot.image.cgImage)
        let scale=CGFloat(cg.width)/app.frame.width
        let one=try XCTUnwrap(cg.cropping(to:CGRect(x:point.x*scale,y:point.y*scale,width:1,height:1)))
        var pixels=[UInt8](repeating:0,count:4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context=try XCTUnwrap(CGContext(data:bytes.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(one,in:CGRect(x:0,y:0,width:1,height:1))
        }
        return Array(pixels.prefix(3)).map(Int.init)
    }
    func capture(_ app:XCUIApplication,_ name:String) {
        let image=XCTAttachment(screenshot:app.screenshot());image.name=name;image.lifetime = .keepAlways;add(image)
        let text=String(data:try! JSONSerialization.data(withJSONObject:measurements(app),options:.prettyPrinted),encoding:.utf8)!
        let stats=XCTAttachment(string:text);stats.name=name+".frames.json";stats.lifetime = .keepAlways;add(stats)
    }
    func waitAction(_ app:XCUIApplication,_ name:String) {
        let predicate=NSPredicate { _,_ in self.measurements(app)["action"] as? String == name }
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:predicate,object:nil)],timeout:5),.completed)
    }
    func testProductionGroupMenuFramesAndNativeActions() throws {
        for width in [320,390,430] {
            let app=launch(width)
            let group=try rect(app,"group"),viewport=try rect(app,"viewport"),trigger=try rect(app,"trigger")
            XCTAssertEqual(group.width,88,accuracy:0.6);XCTAssertEqual(group.height,44,accuracy:0.6)
            XCTAssertEqual(trigger.width,44,accuracy:0.6)
            let shot=app.screenshot()
            let fill=try rgb(shot,CGPoint(x:group.minX+6,y:group.midY),app)
            let page=try rgb(shot,CGPoint(x:viewport.minX+8,y:group.midY),app)
            for (actual,expected) in zip(fill,[252,248,249]) { XCTAssertEqual(Double(actual),Double(expected),accuracy:3) }
            for (actual,expected) in zip(page,[239,237,240]) { XCTAssertEqual(Double(actual),Double(expected),accuracy:3) }
            capture(app,"width\(width)-visible-group")
            app.buttons["trigger"].tap()
            let first=app.buttons["menu.qr"],last=app.buttons["menu.custom"]
            XCTAssertTrue(last.waitForExistence(timeout:5))
            XCTAssertEqual(first.frame.width,169,accuracy:1)
            XCTAssertEqual(first.frame.height,47,accuracy:1)
            XCTAssertEqual(last.frame.midY-first.frame.midY,158,accuracy:2)
            XCTAssertGreaterThanOrEqual(first.frame.minX,viewport.minX+15)
            XCTAssertLessThanOrEqual(last.frame.maxX,viewport.maxX-15)
            capture(app,"width\(width)-open-menu")
            last.tap();waitAction(app,"custom");XCTAssertFalse(last.exists)
            app.buttons["trigger"].tap();XCTAssertTrue(first.waitForExistence(timeout:4))
            app.coordinate(withNormalizedOffset:.zero).withOffset(CGVector(dx:viewport.minX+24,dy:viewport.maxY-90)).tap()
            XCTAssertFalse(first.exists)
            app.buttons["更新"].tap();waitAction(app,"refresh")
            app.buttons["排序"].tap();waitAction(app,"sort")
            app.terminate()
        }
    }
    func testLegacySameColorControl() throws {
        let app=launch(390,["--legacy-color"])
        let group=try rect(app,"group"),viewport=try rect(app,"viewport"),shot=app.screenshot()
        let fill=try rgb(shot,CGPoint(x:group.minX+6,y:group.midY),app)
        let page=try rgb(shot,CGPoint(x:viewport.minX+8,y:group.midY),app)
        for (a,b) in zip(fill,page) { XCTAssertEqual(Double(a),Double(b),accuracy:3) }
        capture(app,"EXPECTED-OLD-SAME-COLOR-CONTROL")
        app.terminate()
    }
    func testBothDnsEmptyStatesAndNativeAdd() throws {
        for mode in ["dnsprofile","dnsglobal"] {
            let app=launch(390,["--mode",mode]);let add=app.buttons["dns-add"]
            XCTAssertTrue(add.waitForExistence(timeout:5));XCTAssertGreaterThanOrEqual(add.frame.height,44)
            XCTAssertTrue(app.staticTexts[mode == "dnsprofile" ? "暂无设置项" : "暂无覆写项"].exists)
            XCTAssertEqual(app.buttons.matching(identifier:"dns-add").count,1)
            capture(app,mode+"-shared-production-empty")
            add.tap();waitAction(app,"dns-add");app.terminate()
        }
    }
    func testDarkAndAccessibilityMenu() throws {
        for extra in [["--dark"],["--large-text"]] {
            let app=launch(390,extra);let viewport=try rect(app,"viewport")
            app.buttons["trigger"].tap();let last=app.buttons["menu.custom"]
            XCTAssertTrue(last.waitForExistence(timeout:5))
            let first=app.buttons["menu.qr"]
            XCTAssertGreaterThanOrEqual(first.frame.minX,viewport.minX+15)
            XCTAssertLessThanOrEqual(last.frame.maxX,viewport.maxX-15)
            XCTAssertGreaterThanOrEqual(first.frame.height,47)
            capture(app,extra[0]+"-production-menu")
            last.tap();waitAction(app,"custom");app.terminate()
        }
    }
}
