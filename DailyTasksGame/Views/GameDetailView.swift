import AppCore
import SwiftData
import SwiftUI

struct GameDetailView: View {
    let game: Game

    var body: some View { GameDetailContent(game: game) }
}

// 遷移元が更新されても、動的なQueryを持つ内容の同一性を保つ。
private struct GameDetailContent: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    let game: Game
    @Query private var tasks: [TaskItem]
    @Query private var records: [CompletionRecord]
    @State private var editMode: EditMode = .inactive
    @State private var displayedMonth: Date?
    @State private var isShowingGallery = false
    @State private var isAddingTask = false
    @State private var isEditingGame = false
    @State private var reorderError: String?
    @State private var deletionTarget: TaskItem?
    @State private var deletionError: String?
    @State private var completionError: String?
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
            HStack(spacing: 12) {
                Button { isEditingGame = true } label: {
                    Label("ゲームを編集", systemImage: "pencil")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                Button { isAddingTask = true } label: {
                    Label("タスクを追加", systemImage: "plus")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .font(.subheadline)
            .buttonStyle(.bordered)
            .modifier(TodayListRow())
            Section("ギャラリー") {
                Button { isShowingGallery = true } label: {
                    GameGallerySummary(records: game.imageRecords)
                }
                .accessibilityIdentifier("detailGalleryLink")
                .listRowBackground(Rectangle().fill(.ultraThinMaterial))
            }
            Section("今日のタスク") {
            ForEach(tasks) { task in
                let periodKey = TaskCompletion.period(for: task, now: completionTime)?.key
                TaskCompletionRow(
                    task: task,
                    periodKey: periodKey,
                    toggle: { toggleCompletion(task, displayedKey: periodKey) },
                    edit: { selectedTask = task }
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
        .navigationDestination(isPresented: $isShowingGallery) {
            GameGalleryView(game: game)
        }
        .sheet(isPresented: $isEditingGame, onDismiss: { updateCompletionTime() }) {
            GameEditView(game: game)
        }
        .sheet(isPresented: $isAddingTask) {
            TaskAddView(game: game)
        }
        .sheet(item: $selectedTask, onDismiss: { updateCompletionTime() }) { task in
            TaskEditView(task: task)
        }
        .alert("完了状態を更新できませんでした", isPresented: Binding(
            get: { completionError != nil },
            set: { if !$0 { completionError = nil } }
        )) {
            Button("OK", role: .cancel) { completionError = nil }
        } message: {
            Text(completionError ?? "")
        }
        .alert("並び順を保存できませんでした", isPresented: Binding(
            get: { reorderError != nil },
            set: { if !$0 { reorderError = nil } }
        )) {
            Button("OK", role: .cancel) { reorderError = nil }
        } message: {
            Text(reorderError ?? "")
        }
        .alert(item: $deletionTarget) { task in
            Alert(
                title: Text("タスクを削除しますか"),
                message: Text("「\(task.title)」を削除します。\n完了記録も削除されます。"),
                primaryButton: .destructive(Text("削除")) {
                    deleteTask(task)
                },
                secondaryButton: .cancel(Text("やめる"))
            )
        }
        .alert("タスクを削除できませんでした", isPresented: Binding(
            get: { deletionError != nil },
            set: { if !$0 { deletionError = nil } }
        )) {
            Button("OK", role: .cancel) { deletionError = nil }
        } message: {
            Text(deletionError ?? "")
        }
    }

    @State private var selectedTask: TaskItem?

    private func moveMonth(_ offset: Int, from month: Date) {
        displayedMonth = Calendar(identifier: .gregorian).date(byAdding: .month, value: offset, to: month)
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
            completionError = error.localizedDescription
        }
    }

    private func toggleCompletion(_ task: TaskItem, displayedKey: String?) {
        let now = Date.now
        defer { updateCompletionTime(to: now) }
        do {
            try TaskCompletion.toggleDisplayedTaskPeriod(displayedKey, for: task, context: modelContext, now: now)
        } catch {
            completionError = error.localizedDescription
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
        } catch {
            modelContext.rollback()
            reorderError = error.localizedDescription
        }
    }

    private func requestTaskDeletion(at offsets: IndexSet) {
        guard let index = offsets.first, tasks.indices.contains(index) else { return }
        deletionTarget = tasks[index]
    }

    private func deleteTask(_ task: TaskItem) {
        let remainingTasks = tasks.filter { $0.id != task.id }

        modelContext.delete(task)
        for (index, remainingTask) in remainingTasks.enumerated() {
            remainingTask.sortOrder = index
        }

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            deletionError = error.localizedDescription
        }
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
