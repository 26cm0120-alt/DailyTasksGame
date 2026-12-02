import XCTest

final class NotificationSettingsUITests: XCTestCase {
    @MainActor
    func testNotificationControlsAndLeadTimeOptionsAreVisible() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let settings = app.tabBars.buttons["設定"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()

        let toggle = app.switches["notificationsEnabled"]
        let leadTime = app.buttons["notificationLeadTime"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["通知"].exists)
        XCTAssertTrue(leadTime.exists)
        capture("通知設定", app: app)

        leadTime.tap()
        for minutes in [0, 15, 30, 60, 120, 180] {
            XCTAssertTrue(app.buttons["リセットの\(minutes)分前"].waitForExistence(timeout: 5))
        }
        capture("通知タイミングの選択肢", app: app)
    }

    @MainActor
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
