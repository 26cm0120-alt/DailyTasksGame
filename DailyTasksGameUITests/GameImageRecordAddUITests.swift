import XCTest

final class GameImageRecordAddUITests: XCTestCase {
    @MainActor
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testRecordSheetShowsTargetAndCancelKeepsZeroRecords() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let name = "記録追加検証-\(UUID().uuidString.prefix(6))"
        app.buttons["ゲームを追加"].firstMatch.tap()
        let field = app.textFields["ゲーム名（必須）"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        app.buttons["保存"].tap()
        XCTAssertTrue(app.navigationBars["今日"].waitForExistence(timeout: 5))
        let header = app.staticTexts[name]
        for _ in 0..<10 {
            if header.exists && header.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        header.tap()
        let link = app.buttons["detailGalleryLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()
        let add = app.buttons["画像を記録"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        capture("ギャラリー・画像を記録ボタン", app: app)
        add.tap()
        XCTAssertTrue(app.navigationBars["画像を記録"].waitForExistence(timeout: 5))
        let gameTarget = app.descendants(matching: .any).matching(identifier: "recordTargetGame").firstMatch
        XCTAssertTrue(gameTarget.exists, app.debugDescription)
        let gameText = gameTarget.label + " " + (gameTarget.value as? String ?? "")
        XCTAssertTrue(gameText.contains(name), gameText)
        let date = app.descendants(matching: .any).matching(identifier: "recordTargetDay").firstMatch
        XCTAssertTrue(date.exists, app.debugDescription)
        let dateText = date.label + " " + (date.value as? String ?? "")
        XCTAssertNotNil(dateText.range(of: "[0-9]{4}-[0-9]{2}-[0-9]{2}", options: .regularExpression), dateText)
        XCTAssertTrue(app.staticTexts["選択済み 0/4"].exists)
        XCTAssertFalse(app.buttons["保存"].isEnabled)
        let memo = app.textViews["メモ（任意）"]
        XCTAssertTrue(memo.exists)
        capture("画像追加シート・対象日と0枚", app: app)
        memo.tap()
        memo.typeText("キャンセルで残らないメモ")
        app.buttons["キャンセル"].tap()
        XCTAssertTrue(app.staticTexts["画像の記録はありません"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["全0件"].exists)
        app.buttons["戻る"].tap()
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["画像 0枚 · 記録 0件"].exists)
    }
}
