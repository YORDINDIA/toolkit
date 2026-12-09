import XCTest

final class ToolFlowTests: XCTestCase {
    func testLaunchAndEncode() throws {
        let app = XCUIApplication()
        app.launch()
        let link = app.descendants(matching: .any)["open-base64"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        capture("01-catalog", in: app)
        #if os(macOS)
        link.click()
        #else
        link.tap()
        #endif
        let input = app.textViews["inputText"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        capture("02-editor", in: app)
        #if os(macOS)
        input.click()
        #else
        input.tap()
        #endif
        input.typeText("ToolKit")
        #if os(macOS)
        app.buttons["runTool"].click()
        #else
        if app.keyboards.firstMatch.exists && app.buttons["Done"].exists { app.buttons["Done"].tap() }
        app.buttons["runTool"].tap()
        #endif
        let output = app.staticTexts["toolResult"]
        let matches = NSPredicate(format: "exists == true AND (label == %@ OR value == %@)", "VG9vbEtpdA==", "VG9vbEtpdA==")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: matches, object: output)], timeout: 5), .completed)
        capture("03-result", in: app)
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
