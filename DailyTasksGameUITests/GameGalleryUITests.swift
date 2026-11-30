import XCTest

final class GameGalleryUITests: XCTestCase {
    @MainActor
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testGalleryLinkEmptyStateAndReturn() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let name = "ギャラリー検証-\(UUID().uuidString.prefix(6))"
        app.buttons["ゲームを追加"].firstMatch.tap()
        let field = app.textFields["ゲーム名（必須）"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        app.buttons["保存"].tap()
        let header = app.staticTexts[name]
        XCTAssertTrue(app.navigationBars["今日"].waitForExistence(timeout: 5))
        for _ in 0..<10 {
            if header.exists && header.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        header.tap()
        let link = app.buttons["detailGalleryLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["画像 0枚 · 記録 0件"].exists)
        capture("詳細・ギャラリー導線と0件表示", app: app)
        link.tap()
        XCTAssertTrue(app.staticTexts["画像の記録はありません"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["画像を記録"].exists)
        capture("ギャラリー・空状態", app: app)
        let back = app.buttons["戻る"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["タスクを追加"].exists)
    }
}
