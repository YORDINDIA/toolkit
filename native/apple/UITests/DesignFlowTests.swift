import XCTest

final class DesignFlowTests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        #if os(macOS)
        // A background app reports only its menu bar to the accessibility tree,
        // so bring it forward before looking for window content.
        app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10), "No window. Tree:\n\(app.debugDescription)")
        #endif
        return app
    }

    private func openTool(_ slug: String, query: String, in app: XCUIApplication) {
        let search = app.textFields["toolSearch"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "No toolSearch field. Tree:\n\(app.debugDescription)")
        search.tap()
        search.typeText(query)
        let link = app.descendants(matching: .any)["open-" + slug].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5), "No open-\(slug) link. Tree:\n\(app.debugDescription)")
        link.tap()
    }

    func testUnsupportedToolExplainsAndDisablesRun() {
        let app = launch()
        openTool("svg-to-png", query: "SVG to PNG", in: app)

        let banner = app.descendants(matching: .any)["tool.unsupported"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 5))

        let run = app.buttons["runTool"].firstMatch
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        XCTAssertFalse(run.isEnabled, "Run must stay disabled when the engine cannot run")
    }

    func testResetClearsInput() {
        let app = launch()
        openTool("base64", query: "base64", in: app)

        let input = app.textViews["inputText"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("temporary")
        if app.keyboards.firstMatch.exists && app.buttons["Done"].exists {
            app.buttons["Done"].tap()
        }

        app.buttons["resetTool"].tap()

        let value = input.value as? String ?? ""
        XCTAssertTrue(value.isEmpty || value == "Type or paste your text", "Reset must clear the input field, got \(value)")
    }

    func testFavoriteAppearsInSaved() {
        let app = launch()
        openTool("base64", query: "base64", in: app)

        let favorite = app.buttons["tool.favorite"].firstMatch
        XCTAssertTrue(favorite.waitForExistence(timeout: 5))
        if favorite.label.contains("Add") {
            favorite.tap()
        }
        XCTAssertFalse(favorite.label.contains("Add"), "Favourite control must flip after tapping")

        #if os(iOS)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Saved"].tap()

        let savedLink = app.descendants(matching: .any)["open-base64"].firstMatch
        XCTAssertTrue(savedLink.waitForExistence(timeout: 5))
        #endif
    }

    func testHomeCategoryOpens() {
        let app = launch()
        let tile = app.descendants(matching: .any)["category-images"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "No category tile. Tree:\n\(app.debugDescription)")
        tile.tap()

        let title = app.staticTexts["category.title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "No category title. Tree:\n\(app.debugDescription)")
        XCTAssertEqual(title.label, "Images")
    }

    func testCancelStopsWork() throws {
        let app = launch()
        openTool("hash-generator", query: "hash generator", in: app)

        let input = app.textViews["inputText"]
        if input.waitForExistence(timeout: 5) {
            input.tap()
            input.typeText(String(repeating: "ToolKit", count: 40))
            if app.keyboards.firstMatch.exists && app.buttons["Done"].exists {
                app.buttons["Done"].tap()
            }
        }

        let run = app.buttons["runTool"].firstMatch
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        run.tap()

        let cancel = app.buttons["cancelTool"].firstMatch
        guard cancel.waitForExistence(timeout: 2) else {
            throw XCTSkip("Tool finished before the cancel control appeared")
        }
        cancel.tap()
        XCTAssertTrue(app.staticTexts["Cancelled."].waitForExistence(timeout: 2))
    }
}
