import XCTest

final class GameDetailUITests: XCTestCase {
    @MainActor
    func testStreakCalendarNavigationAndJapaneseControls() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let name = "詳細画面検証-\(UUID().uuidString.prefix(8))"
        app.buttons["ゲームを追加"].firstMatch.tap()
        let field = app.textFields["ゲーム名（必須）"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        app.buttons["保存"].tap()
        let header = app.staticTexts[name]
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        header.tap()
        XCTAssertTrue(app.buttons["タスクを追加"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["現在のストリーク 0日"].exists)
        XCTAssertTrue(app.staticTexts["最長ストリーク 0日"].exists)
        XCTAssertTrue(app.buttons["戻る"].exists)
        XCTAssertTrue(app.buttons["編集"].exists)
        for label in ["ゲームを編集", "タスクを追加"] {
            let button = app.buttons[label]
            XCTAssertTrue(button.exists)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        }
        let month = app.staticTexts["detailMonthTitle"]
        XCTAssertTrue(month.exists)
        let original = month.label
        app.buttons["前月"].tap()
        XCTAssertNotEqual(month.label, original)
        app.buttons["次月"].tap()
        XCTAssertEqual(month.label, original)
        app.buttons["編集"].tap()
        XCTAssertTrue(app.buttons["完了"].waitForExistence(timeout: 5))
        app.buttons["完了"].tap()
        app.buttons["戻る"].tap()
        XCTAssertTrue(app.navigationBars["今日"].waitForExistence(timeout: 5))
    }
}
