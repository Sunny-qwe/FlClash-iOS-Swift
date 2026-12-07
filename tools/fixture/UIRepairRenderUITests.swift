import XCTest
import UIKit

final class UIRepairRenderTests: XCTestCase {
    private var overlayFailureDiagnostics: (() -> Void)?
    override func record(_ issue: XCTIssue) {
        let diagnostic=overlayFailureDiagnostics
        overlayFailureDiagnostics=nil // do not recurse if evidence collection fails
        diagnostic?()
        super.record(issue)
    }
    private func captureOverlayFailure(_ app:XCUIApplication,_ name:String,_ samples:[String]) {
        let image=XCTAttachment(screenshot:app.screenshot())
        image.name=name;image.lifetime = .keepAlways;add(image)
        let trace=XCTAttachment(string:samples.joined(separator:"\n"))
        trace.name=name+".frame-samples";trace.lifetime = .keepAlways;add(trace)
        let ax=XCTAttachment(string:app.debugDescription)
        ax.name=name+".AX";ax.lifetime = .keepAlways;add(ax)
        // Same current screenshot/readback evidence as capture(), but diagnostic
        // AX reads must not select a duplicate or crash JSON encoding on NaN/Inf.
        var evidence=measurements(app)
        evidence["accessibility"]=["render.menu","provider.proxy","provider.rule"].map { id -> [String:Any] in
            let query=id == "render.menu" ? app.descendants(matching:.any).matching(identifier:id) : app.buttons.matching(identifier:id)
            let count=query.count
            guard count == 1 else { return ["id":id,"count":count] }
            let element=query.element,frame=element.frame
            let values=[frame.origin.x,frame.origin.y,frame.size.width,frame.size.height]
            let safe:[Any]=values.map { $0.isFinite ? Double($0) as Any : String(describing:$0) as Any }
            return ["id":id,"count":count,"label":element.label,"hittable":element.isHittable,"frame":safe]
        }
        let text=(try? JSONSerialization.data(withJSONObject:evidence,options:.prettyPrinted))
            .flatMap { String(data:$0,encoding:.utf8) } ?? String(describing:evidence)
        let stats=XCTAttachment(string:text)
        stats.name=name+".frames.json";stats.lifetime = .keepAlways;add(stats)
    }
    override func setUp() { continueAfterFailure=false }
    func launch(_ width:Int=390,_ extra:[String]=[]) -> XCUIApplication {
        let app=XCUIApplication()
        app.launchArguments=["--viewport",String(width)]+extra
        app.launch()
        XCTAssertTrue(app.staticTexts["ui-measurements"].waitForExistence(timeout:10))
        let ready=NSPredicate { _,_ in
            guard let frames=self.measurements(app)["frames"] as? [String:[Double]],
                  let viewport=frames["viewport"], viewport[2]>0 else { return false }
            if extra.contains("providers") { return frames["providerMenu"] != nil }
            if extra.contains("providers-overlay") { return frames["group"] != nil }
            if extra.contains("back-native") || extra.contains("back-page") { return frames["back"] != nil }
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
        var evidence=measurements(app)
        let mode=evidence["mode"] as? String ?? ""
        let ids=mode.hasPrefix("back-") ? ["back-control"] : (mode == "providers-overlay" ? ["render.menu","provider.proxy","provider.rule"] : (mode.hasPrefix("providers") ? ["provider.proxy","provider.rule"] : []))
        evidence["accessibility"]=ids.compactMap { id -> [String:Any]? in
            let query=id == "render.menu" ? app.descendants(matching:.any).matching(identifier:id) : app.buttons.matching(identifier:id)
            guard query.count == 1 else { return ["id":id,"count":query.count] }
            let element=query.element
            let frame=element.frame
            return ["id":id,"label":element.label,"hittable":element.isHittable,
                    "frame":[Double(frame.minX),Double(frame.minY),Double(frame.width),Double(frame.height)]]
        }
        let text=String(data:try! JSONSerialization.data(withJSONObject:evidence,options:.prettyPrinted),encoding:.utf8)!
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
    // Geometry comes from the actual production menu's enclosing probe or AX
    // container, never from a copied row-height/layout formula.
    func assertContained(_ inner:CGRect,in outer:CGRect,file:StaticString=#filePath,line:UInt=#line) {
        XCTAssertGreaterThanOrEqual(inner.minX,outer.minX-1,file:file,line:line)
        XCTAssertGreaterThanOrEqual(inner.minY,outer.minY-1,file:file,line:line)
        XCTAssertLessThanOrEqual(inner.maxX,outer.maxX+1,file:file,line:line)
        XCTAssertLessThanOrEqual(inner.maxY,outer.maxY+1,file:file,line:line)
    }
    func testProductionTwoLineProviderMenusAtBothWidths() throws {
        for width in [320,390,430] {
            for menuWidth in [168,169] {
                for large in [false,true] {
                    let app=launch(width,["--mode","providers","--menu-width",String(menuWidth)]+(large ? ["--large-text"] : []))
                    let first=app.buttons["provider.proxy"],last=app.buttons["provider.rule"]
                    XCTAssertTrue(last.waitForExistence(timeout:5))
                    let measured=NSPredicate { _,_ in
                        (self.measurements(app)["menuContentHeight"] as? Double ?? 0)>0
                    }
                    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:measured,object:nil)],timeout:5),.completed)
                    let menu=try rect(app,"providerMenu"),viewport=try rect(app,"viewport")
                    let intrinsic=try XCTUnwrap(measurements(app)["menuContentHeight"] as? Double)
                    XCTAssertEqual(menu.width,CGFloat(menuWidth),accuracy:0.6)
                    XCTAssertEqual(menu.height,CGFloat(intrinsic),accuracy:1)
                    XCTAssertEqual(first.label,"添加代理提供方");XCTAssertEqual(last.label,"添加规则提供方")
                    // Both seven-character labels MUST wrap at 168/169pt; the
                    // old 2*47+16 viewport must not hide the second row.
                    XCTAssertGreaterThan(first.frame.height,47)
                    XCTAssertGreaterThan(last.frame.height,47)
                    assertContained(menu,in:viewport)
                    assertContained(first.frame,in:menu);assertContained(last.frame,in:menu)
                    XCTAssertGreaterThanOrEqual(menu.maxY-last.frame.maxY,7)
                    XCTAssertTrue(first.isHittable);XCTAssertTrue(last.isHittable)
                    capture(app,"providers-\(width)-menu\(menuWidth)-\(large ? "AX3" : "normal")")
                    last.tap();waitAction(app,"rule-provider")
                    XCTAssertEqual(measurements(app)["count"] as? Int,1)
                    app.terminate()
                }
            }
        }
    }
    // This is the production card's live GeometryReader rect, NOT AX union,
    // a row-height formula, an expanded viewport or a fallback to menuAX.frame.
    private func overlayGeometry(_ app:XCUIApplication) -> CGRect? {
        guard let values=(measurements(app)["frames"] as? [String:[Double]])?["overlayMenu"],
              values.count == 4 else { return nil }
        return CGRect(x:values[0],y:values[1],width:values[2],height:values[3])
    }
    func testProductionProviderOverlayBoundsAndLastAction() throws {
        for width in [320,390,430] {
            for large in [false,true] {
                let app=launch(width,["--mode","providers-overlay"]+(large ? ["--large-text"] : []))
                var previous:[CGRect]?
                var samples=[String]()
                let started=ProcessInfo.processInfo.systemUptime
                defer { overlayFailureDiagnostics=nil }
                overlayFailureDiagnostics = {
                    samples.append("failure uptime=\(ProcessInfo.processInfo.systemUptime)")
                    self.captureOverlayFailure(app,"FAIL-providers-overlay-\(width)-\(large ? "AX3" : "normal")",samples)
                }
                let viewport=try rect(app,"viewport")
                app.buttons["trigger"].tap()
                let firstQuery=app.buttons.matching(identifier:"provider.proxy")
                let lastQuery=app.buttons.matching(identifier:"provider.rule")
                let menuQuery=app.descendants(matching:.any).matching(identifier:"render.menu")
                let first=firstQuery.element,last=lastQuery.element
                XCTAssertTrue(last.waitForExistence(timeout:5))
                let menuAX=menuQuery.element
                XCTAssertTrue(menuAX.waitForExistence(timeout:5))
                let fits=NSPredicate { _,_ in
                    let now=ProcessInfo.processInfo.systemUptime
                    let stamp="uptime=\(now) elapsed=\(now-started)"
                    let counts=[menuQuery.count,firstQuery.count,lastQuery.count]
                    guard counts == [1,1,1] else {
                        samples.append("\(stamp) counts=\(counts)")
                        previous=nil
                        if counts.contains(where: { $0 > 1 }) { XCTFail("Duplicate overlay AX identifiers: \(counts)") }
                        return false
                    }
                    guard let bounds=self.overlayGeometry(app) else {
                        samples.append("\(stamp) missing live card geometry")
                        previous=nil;return false
                    }
                    let firstFrame=first.frame,lastFrame=last.frame
                    let current=[bounds,menuAX.frame,firstFrame,lastFrame]
                    samples.append("\(stamp) counts=\(counts) frames=\(current.map { NSCoder.string(for:$0) })")
                    let valid=current.allSatisfy { frame in
                        !frame.isNull && !frame.isInfinite && !frame.isEmpty &&
                        frame.size.width>0 && frame.size.height>0 &&
                        [frame.origin.x,frame.origin.y,frame.size.width,frame.size.height,
                         frame.minX,frame.minY,frame.maxX,frame.maxY].allSatisfy { $0.isFinite }
                    }
                    guard valid else { previous=nil;return false }
                    let stable=previous == current
                    previous=current
                    return stable && firstFrame.minY>=bounds.minY && lastFrame.maxY<=bounds.maxY-7
                }
                XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:fits,object:nil)],timeout:5),.completed)
                let menuFrame=try XCTUnwrap(overlayGeometry(app))
                // Same strict visual checks, now against measured card geometry.
                // The AX ScrollView may extend into the safe area; rows must not.
                XCTAssertEqual(menuFrame.width,large ? 280 : 169,accuracy:1)
                assertContained(menuFrame,in:viewport)
                assertContained(first.frame,in:menuFrame);assertContained(last.frame,in:menuFrame)
                XCTAssertGreaterThanOrEqual(menuFrame.maxY-last.frame.maxY,7)
                assertContained(first.frame,in:viewport);assertContained(last.frame,in:viewport)
                // Independent AX contract remains strict: unique, finite, stable,
                // bounded by the physical app, and enclosing both native actions.
                assertContained(menuAX.frame,in:app.frame)
                assertContained(menuFrame,in:menuAX.frame)
                assertContained(first.frame,in:menuAX.frame);assertContained(last.frame,in:menuAX.frame)
                XCTAssertEqual(menuAX.frame.width,menuFrame.width,accuracy:1)
                XCTAssertEqual(first.label,"添加代理提供方");XCTAssertEqual(last.label,"添加规则提供方")
                XCTAssertTrue(last.isHittable)
                capture(app,"providers-overlay-\(width)-\(large ? "AX3" : "normal")")
                last.tap();waitAction(app,"rule-provider")
                XCTAssertEqual(measurements(app)["count"] as? Int,1)
                XCTAssertFalse(last.exists);app.terminate()
            }
        }
    }
    func testProductionProviderMenuActuallyScrollsWhenCapped() throws {
        for menuWidth in [168,169] {
            let app=launch(320,["--mode","providers","--menu-width",String(menuWidth),"--large-text","--scroll-menu"])
            let last=app.buttons["provider.rule"]
            XCTAssertTrue(last.waitForExistence(timeout:5))
            let overflow=NSPredicate { _,_ in
                (self.measurements(app)["menuContentHeight"] as? Double ?? 0)>240
            }
            XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:overflow,object:nil)],timeout:5),.completed)
            let menu=try rect(app,"providerMenu")
            XCTAssertEqual(menu.height,240,accuracy:1)
            XCTAssertGreaterThan(last.frame.maxY,menu.maxY)
            capture(app,"providers-capped-\(menuWidth)-before-scroll")
            let scroll=app.scrollViews.firstMatch
            XCTAssertTrue(scroll.exists)
            for _ in 0..<4 {
                if last.frame.minY>=menu.minY && last.frame.maxY<=menu.maxY-7 { break }
                scroll.swipeUp()
            }
            assertContained(last.frame,in:menu)
            XCTAssertGreaterThanOrEqual(menu.maxY-last.frame.maxY,7)
            XCTAssertTrue(last.isHittable)
            capture(app,"providers-capped-\(menuWidth)-after-scroll")
            last.tap();waitAction(app,"rule-provider")
            XCTAssertEqual(measurements(app)["count"] as? Int,1);app.terminate()
        }
    }
    func testProductionBackCircleInNativeAndPageOwnedHosts() throws {
        for width in [320,390,430] {
            for mode in ["back-native","back-page"] {
                let app=launch(width,["--mode",mode]),back=app.buttons["back-control"]
                XCTAssertTrue(back.waitForExistence(timeout:5));XCTAssertTrue(back.isHittable)
                let label=try rect(app,"back"),frame=back.frame
                XCTAssertEqual(label.width,44,accuracy:0.6);XCTAssertEqual(label.height,44,accuracy:0.6)
                XCTAssertEqual(frame.width,44,accuracy:0.6);XCTAssertEqual(frame.height,44,accuracy:0.6)
                let shot=app.screenshot()
                // Circle-only paint: raised fill away from the arrow glyph;
                // all four label corners must remain the page surface.
                for point in [CGPoint(x:frame.minX+6,y:frame.midY),CGPoint(x:frame.midX,y:frame.minY+4)] {
                    for (actual,expected) in zip(try rgb(shot,point,app),[252,248,249]) {
                        XCTAssertEqual(Double(actual),Double(expected),accuracy:3)
                    }
                }
                for x in [frame.minX+1,frame.maxX-2] {
                    for y in [frame.minY+1,frame.maxY-2] {
                        for (actual,expected) in zip(try rgb(shot,CGPoint(x:x,y:y),app),[239,237,240]) {
                            XCTAssertEqual(Double(actual),Double(expected),accuracy:3)
                        }
                    }
                }
                capture(app,"\(mode)-\(width)-production-circle")
                XCTAssertEqual(measurements(app)["count"] as? Int,0)
                back.tap();waitAction(app,"back-custom")
                XCTAssertEqual(measurements(app)["count"] as? Int,1)
                // A dirty-check/custom callback must NOT be replaced by dismiss.
                XCTAssertTrue(app.staticTexts["back-detail"].exists)
                XCTAssertTrue(back.exists);app.terminate()
            }
        }
    }
    func testProductionBackDefaultDismissStillPopsBothHosts() throws {
        for mode in ["back-native","back-page"] {
            let app=launch(390,["--mode",mode,"--back-default"]),back=app.buttons["back-control"]
            XCTAssertTrue(back.isHittable)
            capture(app,"\(mode)-default-dismiss-before-tap")
            back.tap()
            XCTAssertTrue(app.staticTexts["back-root"].waitForExistence(timeout:5))
            XCTAssertFalse(back.exists)
            XCTAssertEqual(measurements(app)["action"] as? String,"none")
            XCTAssertEqual(measurements(app)["count"] as? Int,0)
            app.terminate()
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
