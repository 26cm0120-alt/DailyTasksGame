import SwiftData
import SwiftUI
import WidgetKit

private struct RemainingTasksEntry: TimelineEntry {
    let date: Date
    let summary: WidgetTaskSummary?
}

private struct RemainingTasksProvider: TimelineProvider {
    func placeholder(in context: Context) -> RemainingTasksEntry {
        RemainingTasksEntry(date: .now, summary: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (RemainingTasksEntry) -> Void) {
        Task { @MainActor in
            completion(entries(at: .now)[0])
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<RemainingTasksEntry>) -> Void) {
        Task { @MainActor in
            let now = Date.now
            let entries = entries(at: now)
            let policy: TimelineReloadPolicy
            if entries[0].summary == nil {
                // アプリが共有ストアを公開する前や一時的に読めない場合に再試行する。
                policy = .after(now.addingTimeInterval(30 * 60))
            } else {
                policy = entries.count > 1 ? .atEnd : .never
            }
            completion(Timeline(entries: entries, policy: policy))
        }
    }

    @MainActor
    private func entries(at now: Date) -> [RemainingTasksEntry] {
        do {
            let container = try PublishedStore.readOnlyContainer(in: PublishedStore.groupDirectory())
            let games = try container.mainContext.fetch(FetchDescriptor<Game>())
            return WidgetTaskSummary.timeline(games: games, now: now, timeZone: .current)
                .map { RemainingTasksEntry(date: $0.date, summary: $0.summary) }
        } catch {
            return [RemainingTasksEntry(date: now, summary: nil)]
        }
    }
}

private struct RemainingTasksView: View {
    @Environment(\.widgetFamily) private var family
    let entry: RemainingTasksEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let summary = entry.summary {
                switch summary.state {
                case .noGames: Text("ゲームを登録")
                case .noActiveGames: Text("有効なゲームがありません")
                case .noTasks:
                    Text("残り 0 件").font(.headline)
                    Text("対象タスクがありません")
                case .complete: Text("すべて完了").font(.headline)
                case .remaining: Text("残り \(summary.remaining) 件").font(.headline)
                }

                if family == .systemMedium {
                    ForEach(summary.visibleGames) { game in
                        HStack {
                            Text(game.name).lineLimit(1)
                            Spacer()
                            Text("残り \(game.progress.remaining) 件")
                        }
                        .font(.subheadline)
                    }
                    if summary.hiddenGameCount > 0 {
                        Text("ほか \(summary.hiddenGameCount) ゲーム")
                            .font(.caption)
                    }
                }
            } else {
                Text("アプリを開いてください")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color(uiColor: .systemBackground) }
    }
}

@main
struct DailyTasksWidget: Widget {
    static let kind = "DailyTasksWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: RemainingTasksProvider()) { entry in
            RemainingTasksView(entry: entry)
        }
        .configurationDisplayName("今日の残り")
        .description("ゲームの残りタスクを確認できます。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
