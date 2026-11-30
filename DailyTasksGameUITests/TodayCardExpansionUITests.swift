import XCTest

final class TodayCardExpansionUITests: XCTestCase {
    @MainActor
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
    }

    @MainActor
    func testManualCollapseHidesTaskAndSurvivesRelaunch() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let name = "開閉検証-\(UUID().uuidString.prefix(8))"
        app.buttons["ゲームを追加"].firstMatch.tap()
        let field = app.textFields["ゲーム名（必須）"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        app.buttons["保存"].tap()
        let header = app.staticTexts[name]
        reveal(header, in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        header.tap()
        let add = app.buttons["タスクを追加"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        let taskName = "開閉確認タスク"
        let taskField = app.textFields["タスク名（必須）"]
        XCTAssertTrue(taskField.waitForExistence(timeout: 5))
        taskField.tap()
        taskField.typeText(taskName)
        app.buttons["保存"].tap()
        XCTAssertTrue(app.buttons["戻る"].waitForExistence(timeout: 5))
        app.buttons["戻る"].tap()
        let collapse = app.buttons["\(name)を折りたたむ"]
        reveal(collapse, in: app)
        XCTAssertTrue(collapse.waitForExistence(timeout: 5))
        let frame = collapse.frame
        XCTAssertGreaterThanOrEqual(frame.width, 44)
        // AX座標の1ULPの丸めだけを許容する。必要な縦方向の範囲は44ptのまま。
        XCTAssertGreaterThanOrEqual(frame.maxY.nextUp, frame.minY + 44)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "todayTask-", taskName)).firstMatch
        reveal(row, in: app)
        XCTAssertTrue(row.exists)
        capture("今日カード・展開", app: app)
        collapse.tap()
        XCTAssertFalse(row.exists)
        capture("今日カード・折りたたみ", app: app)
        let open = app.buttons["\(name)を開く"]
        XCTAssertTrue(open.exists)
        app.terminate()
        app.launch()
        reveal(open, in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertFalse(row.exists)
        open.tap()
        reveal(row, in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
    }
}
