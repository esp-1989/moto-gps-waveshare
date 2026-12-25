import XCTest

final class GatewaySettingsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testSaveAMapKeyPersistsAcrossLaunches() {
        let app = XCUIApplication()
        app.launchArguments = ["--moto-ui-offline", "--moto-reset-amap-key"]
        app.launch()
        let setup = app.buttons["gateway-setup-button"]
        XCTAssertTrue(setup.waitForExistence(timeout: 10))
        setup.tap()
        let field = app.textFields["gateway-address-field"].exists
            ? app.textFields["gateway-address-field"] : app.textViews["gateway-address-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("demo-amap-web-key-0001")
        keepScreenshot(app, "AMap Key entry")
        app.buttons["gateway-save-button"].tap()
        XCTAssertTrue(app.textFields["destination-search-field"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["gateway-setup-button"].exists)
        app.terminate()
        app.launchArguments = ["--moto-ui-offline"]
        app.launch()
        let settings = app.buttons["settings-button"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let gatewayRow = app.buttons["gateway-settings-button"]
        XCTAssertTrue(gatewayRow.waitForExistence(timeout: 5))
        gatewayRow.tap()
        let saved = app.descendants(matching: .any).matching(identifier: "gateway-address-field").firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, "demo-amap-web-key-0001")
        keepScreenshot(app, "Saved AMap Key settings")
    }

    func testEmptyKeyStaysInSettingsAndExplainsError() {
        let app = XCUIApplication()
        app.launchArguments = ["--moto-ui-offline", "--moto-reset-amap-key"]
        app.launch()
        let setup = app.buttons["gateway-setup-button"]
        XCTAssertTrue(setup.waitForExistence(timeout: 10))
        setup.tap()
        let field = app.descendants(matching: .any).matching(identifier: "gateway-address-field").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("   ")
        app.buttons["gateway-save-button"].tap()
        let error = app.staticTexts["gateway-status-message"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(error.label.contains("高德"))
        keepScreenshot(app, "Empty AMap Key")
    }

    private func keepScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
