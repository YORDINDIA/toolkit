import XCTest

final class ToolFlowTests: XCTestCase {
    func testSearchRunAndResult() throws {
        let app = XCUIApplication()
        app.launch()
        #if os(macOS)
        app.activate()
        #endif

        let search = app.textFields["toolSearch"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "No toolSearch field. Tree:\n\(app.debugDescription)")
        search.tap()
        search.typeText("base64")

        let link = app.descendants(matching: .any)["open-base64"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        capture("01-search", in: app)

        link.tap()

        let input = app.textViews["inputText"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("ToolKit")
        if app.keyboards.firstMatch.exists && app.buttons["Done"].exists {
            app.buttons["Done"].tap()
        }
        capture("02-workspace", in: app)

        app.buttons["runTool"].tap()

        let output = app.descendants(matching: .any)["toolResult"].firstMatch
        XCTAssertTrue(output.waitForExistence(timeout: 8))
        let matches = NSPredicate(format: "exists == true AND (label == %@ OR value == %@)", "VG9vbEtpdA==", "VG9vbEtpdA==")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: matches, object: output)], timeout: 8), .completed)
        capture("03-result", in: app)
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
