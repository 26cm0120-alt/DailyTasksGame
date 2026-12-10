import AppCore
import SwiftData
import SwiftUI

struct GameDetailView: View {
    let game: Game

    var body: some View { GameDetailContent(game: game) }
}

// 遷移元が更新されても、動的なQueryを持つ内容の同一性を保つ。
private struct GameDetailContent: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    let game: Game
    @Query private var tasks: [TaskItem]
    @Query private var records: [CompletionRecord]
    @State private var editMode: EditMode = .inactive
    @State private var displayedMonth: Date?
    @State private var uiState = GameDetailUiState()
    @State private var completionTime = Date.now
    @State private var clockRevision = 0

    init(game: Game) {
        self.game = game
        let gameID = game.id
        _tasks = Query(
            filter: #Predicate<TaskItem> { $0.game.id == gameID },
            sort: \TaskItem.sortOrder
        )
        _records = Query(filter: #Predicate<CompletionRecord> { $0.task.game.id == gameID })
    }

    var body: some View {
        let displayedAlertID = uiState.alert?.id
        let taskBoundary = tasks.compactMap {
            TaskCompletion.period(for: $0, now: completionTime)?.end
        }.min()
        let gameBoundary = TaskCompletion.periods(for: game, now: completionTime)?.daily.end
        let nextBoundary = [taskBoundary, gameBoundary].compactMap { $0 }.min()
        let activeBoundary = scenePhase == .active ? nextBoundary : nil
        let data = GameDetailData.snapshot(game: game, tasks: tasks, records: records,
                                           now: completionTime, month: displayedMonth)
        let accent = GamePaletteColors.color(at: game.colorPaletteIndex, scheme: colorScheme)

        List {
            summary(data, accent: accent)
                .modifier(GameDetailPanel())
                .modifier(TodayListRow())
            let actionLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 12))
                : AnyLayout(HStackLayout(spacing: 12))
            actionLayout {
                detailAction("ゲームを編集", systemImage: "pencil") { uiState.stepToEditGame() }
                detailAction("タスクを追加", systemImage: "plus") { uiState.stepToAddTask() }
            }
            .font(.subheadline)
            .buttonStyle(.bordered)
            .modifier(TodayListRow())
            Section("ギャラリー") {
                Button { uiState.stepToGallery() } label: {
                    GameGallerySummary(records: game.imageRecords)
                }
                .accessibilityIdentifier("detailGalleryLink")
                .listRowBackground(Rectangle().fill(.ultraThinMaterial))
            }
            Section("今日のタスク") {
                if tasks.isEmpty {
                    Text("「タスクを追加」からタスクを登録できます。")
                        .foregroundStyle(.secondary)
                        .listRowBackground(Rectangle().fill(.ultraThinMaterial))
                }
                ForEach(tasks) { task in
                    let periodKey = TaskCompletion.period(for: task, now: completionTime)?.key
                    TaskCompletionRow(
                        task: task,
                        periodKey: periodKey,
                        toggle: { toggleCompletion(task, displayedKey: periodKey) },
                        edit: { uiState.stepToEditTask(task) }
                    )
                    .listRowBackground(Rectangle().fill(.ultraThinMaterial))
                }
                .onMove(perform: moveTasks)
                .onDelete(perform: requestTaskDeletion)
            }
            Section("月カレンダー") {
                if let data {
                    GameDetailCalendar(data: data, accent: accent,
                                       previous: { moveMonth(-1, from: data.month) },
                                       next: { moveMonth(1, from: data.month) })
                        .modifier(GameDetailPanel())
                        .modifier(TodayListRow())
                } else {
                    Text("カレンダーを表示できません").foregroundStyle(.secondary)
                }
            }
        }
        .environment(\.editMode, $editMode)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(TodayAurora().ignoresSafeArea())
        .tint(accent)
        .navigationTitle(game.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .onAppear { updateCompletionTime() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { updateCompletionTime() }
        }
        .onDeviceClockChange {
            updateCompletionTime()
            clockRevision &+= 1
        }
        .task(id: BoundaryWaitID(date: activeBoundary, clockRevision: clockRevision)) {
            guard let activeBoundary else { return }
            await refreshCompletion(at: activeBoundary)
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button { dismiss() } label: {
                    Label("戻る", systemImage: "chevron.left").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("戻る")
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    editMode = editMode.isEditing ? .inactive : .active
                } label: {
                    Text(editMode.isEditing ? "完了" : "編集").frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .navigationDestination(isPresented: Binding(
            get: { uiState.isShowingGallery },
            set: { if $0 { uiState.stepToGallery() } else { uiState.dismissGallery() } }
        )) {
            GameGalleryView(game: game)
        }
        .sheet(item: Binding(
            get: { uiState.sheet },
            set: { if $0 == nil { uiState.dismissSheet() } }
        ), onDismiss: {
            if uiState.consumeSheetDismissalRefresh() { updateCompletionTime() }
        }) { sheet in
            switch sheet {
            case .editGame: GameEditView(game: game)
            case .addTask: TaskAddView(game: game)
            case let .editTask(task): TaskEditView(task: task)
            }
        }
        .alert(item: Binding(
            get: { uiState.alert },
            set: { if $0 == nil { uiState.dismissAlert(ifMatching: displayedAlertID) } }
        )) { alert in
            switch alert {
            case let .completionError(message):
                Alert(title: Text("完了状態を更新できませんでした"), message: Text(message),
                      dismissButton: .cancel(Text("OK")) { uiState.dismissAlert() })
            case let .reorderError(message):
                Alert(title: Text("並び順を保存できませんでした"), message: Text(message),
                      dismissButton: .cancel(Text("OK")) { uiState.dismissAlert() })
            case let .deletionError(message):
                Alert(title: Text("タスクを削除できませんでした"), message: Text(message),
                      dismissButton: .cancel(Text("OK")) { uiState.dismissAlert() })
            case let .confirmDeletion(task):
                Alert(
                    title: Text("タスクを削除しますか"),
                    message: Text("「\(task.title)」を削除します。\n完了記録も削除されます。"),
                    primaryButton: .destructive(Text("削除")) {
                        uiState.dismissAlert()
                        deleteTask(task)
                    },
                    secondaryButton: .cancel(Text("やめる")) { uiState.dismissAlert() }
                )
            }
        }
    }

    private func moveMonth(_ offset: Int, from month: Date) {
        displayedMonth = Calendar(identifier: .gregorian).date(byAdding: .month, value: offset, to: month)
    }

    private func detailAction(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    Text(title)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Label(title, systemImage: systemImage)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    private func summary(_ data: GameDetailData.Snapshot?, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle().fill(accent).frame(width: 14, height: 14)
                Text(game.name).font(.title2.bold())
            }
            Text(String(format: "リセット %02d:%02d", game.resetTime.hour, game.resetTime.minute))
                .font(.subheadline).foregroundStyle(.secondary)
            if let result = data?.result {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 24) {
                        Text("現在のストリーク \(result.currentStreak)日")
                        Text("最長ストリーク \(result.longestStreak)日")
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("現在のストリーク \(result.currentStreak)日")
                        Text("最長ストリーク \(result.longestStreak)日")
                    }
                }
                .font(.headline)
                .accessibilityIdentifier("detailStreaks")
            }
        }
    }

    private func updateCompletionTime(to now: Date = .now) {
        completionTime = now
    }

    private func refreshCompletion(at boundary: Date) async {
        do {
            // 待機中に時計が戻った場合も、実時刻が境界に達するまで待つ。
            var remaining = boundary.timeIntervalSinceNow
            while remaining > 0 {
                try await Task.sleep(for: .seconds(remaining))
                remaining = boundary.timeIntervalSinceNow
            }
            try Task.checkCancellation()
            updateCompletionTime()
        } catch is CancellationError {
            // 画面が閉じるか、待機する境界が変わった。
        } catch {
            uiState.stepToCompletionError(error.localizedDescription)
        }
    }

    private func toggleCompletion(_ task: TaskItem, displayedKey: String?) {
        let now = Date.now
        defer { updateCompletionTime(to: now) }
        do {
            if try TaskCompletion.toggleDisplayedTaskPeriod(displayedKey, for: task, context: modelContext, now: now) {
                TaskDataRefresh.afterSave(context: modelContext)
            }
        } catch {
            uiState.stepToCompletionError(error.localizedDescription)
        }
    }

    private func moveTasks(from source: IndexSet, to destination: Int) {
        // 有効状態・種別を問わず一覧全体を移動し、表示順を連番で保存する。
        var reorderedTasks = tasks
        reorderedTasks.move(fromOffsets: source, toOffset: destination)
        for (index, task) in reorderedTasks.enumerated() {
            task.sortOrder = index
        }

        do {
            try modelContext.save()
            WidgetTimelineRefresh.request()
        } catch {
            modelContext.rollback()
            uiState.stepToReorderError(error.localizedDescription)
        }
    }

    private func requestTaskDeletion(at offsets: IndexSet) {
        guard let index = offsets.first, tasks.indices.contains(index) else { return }
        uiState.stepToDeletionConfirmation(tasks[index])
    }

    private func deleteTask(_ task: TaskItem) {
        let remainingTasks = tasks.filter { $0.id != task.id }

        modelContext.delete(task)
        for (index, remainingTask) in remainingTasks.enumerated() {
            remainingTask.sortOrder = index
        }

        do {
            try modelContext.save()
            TaskDataRefresh.afterSave(context: modelContext)
        } catch {
            modelContext.rollback()
            uiState.stepToDeletionError(error.localizedDescription)
        }
    }
}

// 表示するシート・アラートは各1件だけにし、変更を名前付きの遷移に限定する。
// 単体テストから検証できるようinternalとし、状態の書き込みはこの型の中に閉じる。
struct GameDetailUiState {
    enum Sheet: Identifiable {
        case editGame
        case addTask
        case editTask(TaskItem)

        enum ID: Hashable {
            case editGame, addTask, editTask(UUID)
        }

        var id: ID {
            switch self {
            case .editGame: .editGame
            case .addTask: .addTask
            case let .editTask(task): .editTask(task.id)
            }
        }
    }

    enum PresentedAlert: Identifiable {
        case completionError(String)
        case reorderError(String)
        case deletionError(String)
        case confirmDeletion(TaskItem)

        enum ID: Hashable {
            case completionError, reorderError, deletionError, confirmDeletion(UUID)
        }

        var id: ID {
            switch self {
            case .completionError: .completionError
            case .reorderError: .reorderError
            case .deletionError: .deletionError
            case let .confirmDeletion(task): .confirmDeletion(task.id)
            }
        }
    }

    private(set) var sheet: Sheet?
    private(set) var alert: PresentedAlert?
    private(set) var isShowingGallery = false
    private var refreshAfterSheetDismissal = false

    mutating func stepToEditGame() {
        sheet = .editGame
        refreshAfterSheetDismissal = true
    }

    mutating func stepToAddTask() {
        sheet = .addTask
        refreshAfterSheetDismissal = false
    }

    mutating func stepToEditTask(_ task: TaskItem) {
        sheet = .editTask(task)
        refreshAfterSheetDismissal = true
    }

    mutating func stepToGallery() { isShowingGallery = true }
    mutating func dismissGallery() { isShowingGallery = false }
    mutating func stepToCompletionError(_ message: String) { alert = .completionError(message) }
    mutating func stepToReorderError(_ message: String) { alert = .reorderError(message) }
    mutating func stepToDeletionError(_ message: String) { alert = .deletionError(message) }
    mutating func stepToDeletionConfirmation(_ task: TaskItem) { alert = .confirmDeletion(task) }
    mutating func dismissAlert() { alert = nil }

    // 削除確認の後に保存エラーへ進んだ場合、古い確認のdismissで新しいエラーを消さない。
    mutating func dismissAlert(ifMatching id: PresentedAlert.ID?) {
        guard alert?.id == id else { return }
        dismissAlert()
    }

    // SwiftUIが先にBindingをnilにしても、onDismissで閉じた種類を判定できるよう残す。
    mutating func dismissSheet() { sheet = nil }

    mutating func consumeSheetDismissalRefresh() -> Bool {
        let refresh = refreshAfterSheetDismissal
        sheet = nil
        refreshAfterSheetDismissal = false
        return refresh
    }
}

private struct TaskCompletionRow: View {
    let task: TaskItem
    let periodKey: String?
    let toggle: () -> Void
    let edit: () -> Void
    @Query private var records: [CompletionRecord]

    init(task: TaskItem, periodKey: String?, toggle: @escaping () -> Void, edit: @escaping () -> Void) {
        self.task = task
        self.periodKey = periodKey
        self.toggle = toggle
        self.edit = edit
        let taskID = task.id
        _records = Query(filter: #Predicate<CompletionRecord> { $0.task.id == taskID })
    }

    var body: some View {
        let completed = TaskCompletion.isCompleted(in: records, periodKey: periodKey)
        let reset = GameDetailData.resetLabel(for: task) ?? "リセットを判定できません"

        HStack {
            Button(action: toggle) {
                HStack {
                    Image(systemName: completed ? "checkmark.circle.fill" : "circle")
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(task.title)
                        Text(reset).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !task.isEnabled { Text("無効").foregroundStyle(.secondary) }
                }
                .foregroundStyle(task.isEnabled ? .primary : .secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(completed ? "完了" : "未完了")

            Button(action: edit) {
                Image(systemName: "pencil")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("「\(task.title)」を編集")
        }
    }
}
