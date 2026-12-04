import XCTest

final class StoreLaunchErrorUITests: XCTestCase {
    @MainActor
    func testStoreOpenFailureShowsTitleAndDescription() {
        let app = XCUIApplication()
        app.launchArguments.append("--ui-test-store-open-error")
        app.launch()

        let title = app.staticTexts["データを開けませんでした"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let description = app.staticTexts["共有データのファイルが見つかりませんでした。"]
        XCTAssertTrue(description.waitForExistence(timeout: 5))

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "起動エラー画面"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
