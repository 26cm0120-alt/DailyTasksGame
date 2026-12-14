import XCTest

final class TodayManagementUITests: XCTestCase {
    @MainActor
    func testGameNotificationSwitchStaysOffAfterSavingAndReopening() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let gameName = "個別通知検証-\(UUID().uuidString.prefix(8))"

        app.navigationBars["今日"].buttons["ゲームを追加"].tap()
        let nameField = app.textFields["ゲーム名（必須）"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText(gameName)
        app.buttons["保存"].tap()

        let game = app.buttons[gameName]
        XCTAssertTrue(game.waitForExistence(timeout: 5))
        reveal(game, in: app)
        game.tap()

        let editGame = app.buttons["ゲームを編集"]
        XCTAssertTrue(editGame.waitForExistence(timeout: 5))
        editGame.tap()
        let editBar = app.navigationBars["ゲームを編集"]
        XCTAssertTrue(editBar.waitForExistence(timeout: 5))

        let notificationSwitch = app.switches["通知"]
        reveal(notificationSwitch, in: app)
        XCTAssertEqual(notificationSwitch.value as? String, "1")
        // 行の右側にあるスイッチ本体をタップする。
        notificationSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
        XCTAssertEqual(notificationSwitch.value as? String, "0")
        editBar.buttons["保存"].tap()

        XCTAssertTrue(editGame.waitForExistence(timeout: 5))
        editGame.tap()
        XCTAssertTrue(editBar.waitForExistence(timeout: 5))
        reveal(notificationSwitch, in: app)
        XCTAssertEqual(notificationSwitch.value as? String, "0")
    }

    @MainActor
    func testManagementRowsOpenDetailsAndAllowResumingPausedGame() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let gameName = "管理リスト検証-\(UUID().uuidString.prefix(8))"

        app.navigationBars["今日"].buttons["ゲームを追加"].tap()
        let nameField = app.textFields["ゲーム名（必須）"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText(gameName)
        app.buttons["保存"].tap()

        let edit = app.navigationBars["今日"].buttons["編集"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()

        let row = app.staticTexts[gameName]
        reveal(row, in: app)
        row.tap()
        setPaused(true, in: app)
        app.buttons["戻る"].tap()

        reveal(row, in: app)
        XCTAssertTrue(app.staticTexts["休止中"].exists)
        row.tap()
        setPaused(false, in: app)
        app.buttons["戻る"].tap()

        let done = app.navigationBars["今日"].buttons["完了"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        reveal(app.staticTexts[gameName], in: app)
    }

    @MainActor
    private func setPaused(_ paused: Bool, in app: XCUIApplication) {
        let editGame = app.buttons["ゲームを編集"]
        XCTAssertTrue(editGame.waitForExistence(timeout: 5))
        editGame.tap()
        XCTAssertTrue(app.navigationBars["ゲームを編集"].waitForExistence(timeout: 5))

        let pauseSwitch = app.switches["休止"]
        reveal(pauseSwitch, in: app)
        XCTAssertEqual(pauseSwitch.value as? String, paused ? "0" : "1")
        // XCTest が返すスイッチのフレームは行全体なので、右側のコントロール本体をタップする。
        pauseSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
        XCTAssertEqual(pauseSwitch.value as? String, paused ? "1" : "0")
        app.buttons["保存"].tap()
        XCTAssertTrue(editGame.waitForExistence(timeout: 5))
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }
}
