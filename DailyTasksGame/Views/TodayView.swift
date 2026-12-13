import AppCore
import Combine
import SwiftData
import SwiftUI
import UIKit

struct TodayView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Game.sortOrder) private var games: [Game]
    @Query(sort: \TaskItem.sortOrder) private var tasks: [TaskItem]
    @Query private var records: [CompletionRecord]
    @State private var editMode: EditMode = .inactive
    @State private var managedGame: Game?
    @State private var completionTime = Date.now
    @State private var clockRevision = 0
    @State private var expandedCompletedGames: Set<UUID> = []
    @State private var expansionRevision = 0
    private let expansionStore = GameCardExpansionStore()
    @State private var completionError: String?
    @State private var isAddingGame = false
    @State private var reorderError: String?
    @State private var deletionTarget: Game?
    @State private var deletionError: String?

    var body: some View {
        let cards = makeCards()
        let nextReset = cards.compactMap { $0.nextReset?.end }.min()
        let nextMidnight = Calendar.autoupdatingCurrent.dateInterval(of: .day, for: completionTime)?.end
        let nextRefresh = [nextReset, nextMidnight].compactMap { $0 }.min()
        let activeRefresh = scenePhase == .active ? nextRefresh : nil

        NavigationStack {
            Group {
                if editMode.isEditing {
                    managementList
                } else {
                    todayList(cards)
                }
            }
            .navigationDestination(item: $managedGame) { game in
                GameDetailView(game: game)
            }
            .environment(\.editMode, $editMode)
            .navigationTitle("今日")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if !games.isEmpty || editMode.isEditing {
                        Button(editMode.isEditing ? "完了" : "編集") {
                            editMode = editMode.isEditing ? .inactive : .active
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("ゲームを追加", systemImage: "plus") {
                        isAddingGame = true
                    }
                }
            }
            .sheet(isPresented: $isAddingGame) {
                GameAddView(existingGameCount: games.count)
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
            .alert(item: $deletionTarget) { game in
                Alert(
                    title: Text("ゲームを削除しますか"),
                    message: Text("「\(game.name)」を削除します。\nタスク・完了記録・画像の記録と画像ファイルもすべて削除されます。"),
                    primaryButton: .destructive(Text("削除")) {
                        deleteGame(game)
                    },
                    secondaryButton: .cancel(Text("やめる"))
                )
            }
            .alert("ゲームを削除できませんでした", isPresented: Binding(
                get: { deletionError != nil },
                set: { if !$0 { deletionError = nil } }
            )) {
                Button("OK", role: .cancel) { deletionError = nil }
            } message: {
                Text(deletionError ?? "")
            }
        }
        .onAppear { updateCompletionTime() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { updateCompletionTime() }
        }
        .onDeviceClockChange {
            updateCompletionTime()
            clockRevision &+= 1
        }
        .task(id: BoundaryWaitID(date: activeRefresh, clockRevision: clockRevision)) {
            guard let activeRefresh else { return }
            await refresh(at: activeRefresh)
        }
    }

    private var managementList: some View {
        let rowLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 9))
        return List {
            ForEach(games) { game in
                Button {
                    managedGame = game
                } label: {
                    HStack(spacing: 9) {
                        Circle()
                            .fill(GamePaletteColors.color(at: game.colorPaletteIndex, scheme: colorScheme))
                            .frame(width: 9, height: 9)
                            .accessibilityHidden(true)
                        rowLayout {
                            Text(game.name)
                                .fixedSize(horizontal: false, vertical: true)
                            if !dynamicTypeSize.isAccessibilitySize {
                                Spacer(minLength: 0)
                            }
                            if !game.isActive {
                                Text("休止中")
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("ゲームの詳細を開く")
                .listRowBackground(Rectangle().fill(.regularMaterial))
            }
            .onMove(perform: moveGames)
            .onDelete(perform: requestGameDeletion)
        }
        .scrollContentBackground(.hidden)
        .background(TodayAurora().ignoresSafeArea())
    }

    private func todayList(_ cards: [TodayCardData]) -> some View {
        List {
            TodayHeader(date: completionTime, progresses: cards.map(\.progress))
                .modifier(TodayListRow(insets: EdgeInsets(top: 10, leading: 16, bottom: 14, trailing: 16)))

            if cards.isEmpty {
                if games.isEmpty {
                    ContentUnavailableView {
                        Label("ゲームを登録", systemImage: "gamecontroller")
                    } description: {
                        Text("ゲームを追加すると、今日のタスクをここで確認できます。")
                    } actions: {
                        Button("ゲームを追加") { isAddingGame = true }
                            .buttonStyle(.borderedProminent)
                    }
                    .modifier(TodayListRow())
                } else {
                    ContentUnavailableView {
                        Label("有効なゲームがありません", systemImage: "gamecontroller")
                    } description: {
                        Text("ゲームを追加するか、「編集」から休止中のゲームを開けます。")
                    }
                    .modifier(TodayListRow())
                }
            }

            ForEach(cards) { card in
                TodayGameCard(
                    data: card,
                    date: completionTime,
                    isExpanded: isExpanded(card),
                    toggleExpansion: { toggleExpansion(for: card) },
                    toggleTask: { toggleCompletion($0) }
                )
                .modifier(TodayListRow())
                .swipeActions(allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        deletionTarget = card.game
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(TodayAurora().ignoresSafeArea())
        .onChange(of: cards.filter { $0.progress.isComplete }.map(\.id)) { _, completeIDs in
            expandedCompletedGames.formIntersection(completeIDs)
        }
    }

    private func makeCards() -> [TodayCardData] {
        let tasksByGame = Dictionary(grouping: tasks, by: { $0.game.id })
        let recordsByTask = Dictionary(grouping: records, by: { $0.task.id })
        let cards = games.compactMap { game in
            TodayCardData(
                game: game,
                tasks: tasksByGame[game.id, default: []],
                recordsByTask: recordsByTask,
                date: completionTime
            )
        }
        return cards.filter { !$0.progress.isComplete } + cards.filter { $0.progress.isComplete }
    }

    private func isExpanded(_ card: TodayCardData) -> Bool {
        // UserDefaultsの変更後も、このカードの表示を更新する。
        _ = expansionRevision
        return expansionStore.isExpanded(gameID: card.id, isComplete: card.progress.isComplete,
                                         completedExpanded: expandedCompletedGames.contains(card.id), now: completionTime)
    }

    private func toggleExpansion(for card: TodayCardData) {
        if card.progress.isComplete {
            if expandedCompletedGames.remove(card.id) == nil {
                expandedCompletedGames.insert(card.id)
            }
        } else {
            if expansionStore.isExpanded(gameID: card.id, now: completionTime) {
                expansionStore.collapse(gameID: card.id, nextBoundary: card.nextReset?.end)
            } else {
                expansionStore.open(gameID: card.id)
            }
            expansionRevision &+= 1
        }
    }

    private func updateCompletionTime(to now: Date = .now) {
        completionTime = now
    }

    private func refresh(at boundary: Date) async {
        do {
            // 画面を離れるか次の境界が変わると、待機が取り消される。
            var remaining = boundary.timeIntervalSinceNow
            while remaining > 0 {
                try await Task.sleep(for: .seconds(remaining))
                remaining = boundary.timeIntervalSinceNow
            }
            try Task.checkCancellation()
            updateCompletionTime()
        } catch is CancellationError {
            return
        } catch {
            completionError = error.localizedDescription
        }
    }

    private func toggleCompletion(_ row: TodayTaskData) {
        let now = Date.now
        defer { updateCompletionTime(to: now) }
        guard row.task.isEnabled, row.task.game.isActive else { return }
        do {
            if try TaskCompletion.toggleDisplayedTaskPeriod(row.periodKey, for: row.task, context: modelContext, now: now) {
                TaskDataRefresh.afterSave(context: modelContext)
            }
        } catch {
            completionError = error.localizedDescription
        }
    }

    private func moveGames(from source: IndexSet, to destination: Int) {
        // 休止中も含む一覧全体を移動し、表示順を連番で保存する。
        var reorderedGames = games
        reorderedGames.move(fromOffsets: source, toOffset: destination)
        for (index, game) in reorderedGames.enumerated() {
            game.sortOrder = index
        }

        do {
            try modelContext.save()
            WidgetTimelineRefresh.request()
        } catch {
            modelContext.rollback()
            reorderError = error.localizedDescription
        }
    }

    private func requestGameDeletion(at offsets: IndexSet) {
        guard let index = offsets.first, games.indices.contains(index) else { return }
        deletionTarget = games[index]
    }

    private func deleteGame(_ game: Game) {
        let gameID = game.id
        let imageFileName = game.imageFileName
        let recordImageFileNames = RecordImageStore.fileNames(for: game)
        let remainingGames = games.filter { $0.id != game.id }

        modelContext.delete(game)
        for (index, remainingGame) in remainingGames.enumerated() {
            remainingGame.sortOrder = index
        }

        do {
            try modelContext.save()
            TaskDataRefresh.afterSave(context: modelContext)
        } catch {
            modelContext.rollback()
            deletionError = error.localizedDescription
            return
        }
        // 保存失敗時はファイルと開閉状態を残す。削除済みモデルの値は参照しない。
        expansionStore.open(gameID: gameID)
        expandedCompletedGames.remove(gameID)
        expansionRevision &+= 1
        var fileError: Error?
        do { try GameImageStore().delete(imageFileName) } catch { fileError = error }
        do { try RecordImageStore().delete(recordImageFileNames) } catch { fileError = fileError ?? error }
        if let fileError {
            deletionError = "ゲームは削除しましたが、画像ファイルを削除できませんでした。\(fileError.localizedDescription)"
        }
    }
}


// 時計が跳んだら、境界が同じでも実時刻に合わせて残りの待機時間を計算し直す。
struct BoundaryWaitID: Equatable {
    let date: Date?
    let clockRevision: Int
}

extension View {
    func onDeviceClockChange(perform action: @escaping () -> Void) -> some View {
        let center = NotificationCenter.default
        let changes = center.publisher(for: .NSSystemClockDidChange)
            .merge(with: center.publisher(for: UIApplication.significantTimeChangeNotification))
            .receive(on: DispatchQueue.main)
        return onReceive(changes) { _ in action() }
    }
}
