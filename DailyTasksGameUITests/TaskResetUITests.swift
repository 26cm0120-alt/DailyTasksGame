import XCTest

final class TaskResetUITests: XCTestCase {
    @MainActor
    func testCustomWeeklyResetAndKindChangeConfirmation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let gameName = "個別リセット検証-\(UUID().uuidString.prefix(8))"
        app.buttons["ゲームを追加"].firstMatch.tap()
        let gameField = app.textFields["ゲーム名（必須）"]
        XCTAssertTrue(gameField.waitForExistence(timeout: 5))
        gameField.tap()
        gameField.typeText(gameName)
        app.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts[gameName].waitForExistence(timeout: 5), app.debugDescription)
        app.staticTexts[gameName].tap()
        XCTAssertTrue(app.buttons["タスクを追加"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["タスクを追加"].tap()
        let taskField = app.textFields["タスク名（必須）"]
        XCTAssertTrue(taskField.waitForExistence(timeout: 5))
        taskField.tap()
        taskField.typeText("個別週次タスク")
        let mode = app.buttons["taskResetMode"]
        XCTAssertTrue(mode.label.contains("ゲームの設定に従う"))
        mode.tap()
        app.buttons["個別設定"].tap()
        XCTAssertFalse(app.buttons["taskResetWeekday"].exists)
        app.buttons["taskKind"].tap()
        app.buttons["ウィークリー"].tap()
        // 種別を変えたらゲーム設定へ戻り、再選択すると週次の曜日欄が現れる。
        XCTAssertTrue(mode.label.contains("ゲームの設定に従う"))
        mode.tap()
        app.buttons["個別設定"].tap()
        XCTAssertTrue(app.buttons["taskResetWeekday"].exists)
        app.buttons["保存"].tap()
        let edit = app.buttons["「個別週次タスク」を編集"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        XCTAssertTrue(mode.label.contains("個別設定"))
        XCTAssertTrue(app.buttons["taskResetWeekday"].exists)
        app.buttons["taskKind"].tap()
        app.buttons["デイリー"].tap()
        app.buttons["保存"].tap()
        let alert = app.alerts["種別を変更しますか？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts["種別を変更すると、このタスクの完了記録が削除され、個別リセット設定も解除されます"].exists)
        alert.buttons["変更して保存"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        XCTAssertTrue(mode.label.contains("ゲームの設定に従う"))
        XCTAssertFalse(app.buttons["taskResetWeekday"].exists)
    }
}
