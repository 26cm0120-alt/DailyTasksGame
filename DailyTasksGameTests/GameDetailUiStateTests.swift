import Testing
@testable import DailyTasksGame

@MainActor
struct GameDetailUiStateTests {
    private func task() throws -> TaskItem {
        try TaskItem(title: "対象タスク", game: Game(name: "対象ゲーム", sortOrder: 0), sortOrder: 0)
    }

    @Test func settingSheetReplacesPreviousSheetAndSelectedTask() throws {
        let task = try task()
        var state = GameDetailUiState()
        state.stepToEditGame()
        #expect(state.sheet?.id == .editGame)
        state.stepToAddTask()
        #expect(state.sheet?.id == .addTask)
        state.stepToEditTask(task)
        if case let .editTask(selected)? = state.sheet { #expect(selected === task) }
        else { Issue.record("タスク編集へ置き換わっていない") }
        state.stepToEditGame()
        #expect(state.sheet?.id == .editGame)
    }

    @Test func settingAlertReplacesPreviousAlertAndKeepsPayload() throws {
        let task = try task()
        var state = GameDetailUiState()
        state.stepToCompletionError("完了エラー")
        if case let .completionError(message)? = state.alert { #expect(message == "完了エラー") }
        else { Issue.record("完了エラーへ遷移していない") }
        state.stepToReorderError("順序エラー")
        if case let .reorderError(message)? = state.alert { #expect(message == "順序エラー") }
        else { Issue.record("順序エラーへ置き換わっていない") }
        state.stepToDeletionError("削除エラー")
        if case let .deletionError(message)? = state.alert { #expect(message == "削除エラー") }
        else { Issue.record("削除エラーへ置き換わっていない") }
        state.stepToDeletionConfirmation(task)
        if case let .confirmDeletion(selected)? = state.alert { #expect(selected === task) }
        else { Issue.record("削除確認へ置き換わっていない") }
    }

    @Test func dismissReturnsPresentationToEmpty() {
        var state = GameDetailUiState()
        state.stepToAddTask()
        state.stepToCompletionError("エラー")
        state.dismissSheet()
        state.dismissAlert()
        #expect(state.sheet == nil)
        #expect(state.alert == nil)
    }

    @Test func gameEditRefreshSurvivesBindingDismissAndIsConsumedOnce() {
        var state = GameDetailUiState()
        state.stepToEditGame()
        state.dismissSheet()
        let refresh = state.consumeSheetDismissalRefresh()
        let secondRefresh = state.consumeSheetDismissalRefresh()
        #expect(refresh)
        #expect(!secondRefresh)
        #expect(state.sheet == nil)
    }

    @Test func taskEditRefreshSurvivesBindingDismissAndIsConsumedOnce() throws {
        var state = GameDetailUiState()
        state.stepToEditTask(try task())
        state.dismissSheet()
        let refresh = state.consumeSheetDismissalRefresh()
        let secondRefresh = state.consumeSheetDismissalRefresh()
        #expect(refresh)
        #expect(!secondRefresh)
        #expect(state.sheet == nil)
    }

    @Test func addTaskDoesNotRefreshEvenAfterReplacingGameEdit() {
        var state = GameDetailUiState()
        state.stepToEditGame()
        state.stepToAddTask()
        state.dismissSheet()
        let refresh = state.consumeSheetDismissalRefresh()
        #expect(!refresh)
    }

    @Test func galleryCanBeOpenedAndDismissedWithoutChangingOtherAxes() {
        var state = GameDetailUiState()
        state.stepToGallery()
        #expect(state.isShowingGallery)
        #expect(state.sheet == nil)
        #expect(state.alert == nil)
        state.dismissGallery()
        #expect(!state.isShowingGallery)
    }

    @Test func lateDeletionConfirmationDismissDoesNotEraseSaveError() throws {
        var state = GameDetailUiState()
        state.stepToDeletionConfirmation(try task())
        let confirmationID = state.alert?.id
        state.dismissAlert()
        state.stepToDeletionError("保存失敗")
        state.dismissAlert(ifMatching: confirmationID)
        if case let .deletionError(message)? = state.alert { #expect(message == "保存失敗") }
        else { Issue.record("古い確認のdismissで保存エラーが消えた") }
        state.dismissAlert(ifMatching: state.alert?.id)
        #expect(state.alert == nil)
    }
}
