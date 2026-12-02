import XCTest

final class AppearanceSettingsUITests: XCTestCase {
    @MainActor
    func testAppearanceOptionsAndAppVersionAreVisible() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let settings = app.tabBars.buttons["設定"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()

        let automatic = app.buttons["自動"]
        let light = app.buttons["ライト"]
        let dark = app.buttons["ダーク"]
        XCTAssertTrue(automatic.waitForExistence(timeout: 5))
        XCTAssertTrue(light.exists)
        XCTAssertTrue(dark.exists)
        XCTAssertTrue(app.staticTexts["アプリ情報"].exists)
        let version = app.descendants(matching: .any)["appVersion"].firstMatch
        XCTAssertTrue(version.exists)
        XCTAssertTrue(version.label.contains("バージョン"))

        dark.tap()
        XCTAssertTrue(dark.isSelected)
        capture("設定・ダーク固定", app: app)
        light.tap()
        XCTAssertTrue(light.isSelected)
        capture("設定・ライト固定", app: app)
        automatic.tap()
    }

    @MainActor
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
