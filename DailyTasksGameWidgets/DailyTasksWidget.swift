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
    @Environment(\.colorScheme) private var colorScheme
    let entry: RemainingTasksEntry

    private var isSmall: Bool { family == .systemSmall }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let summary = entry.summary {
                headline(for: summary)
                if !isSmall {
                    ForEach(summary.visibleGames) { game in
                        gameRow(game)
                    }
                    if summary.hiddenGameCount > 0 {
                        Text("ほか \(summary.hiddenGameCount) ゲーム")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("アプリを開いてください").font(.headline)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { TodayAurora() }
    }

    @ViewBuilder
    private func headline(for summary: WidgetTaskSummary) -> some View {
        switch summary.state {
        case .noGames:
            Text("ゲームを登録").font(.headline)
        case .noActiveGames:
            Text("有効なゲームがありません").font(.headline)
        case .noTasks:
            remainingCount(0)
            Text("対象タスクがありません").font(.caption)
        case .complete:
            Text("すべて完了").font(.headline)
        case .remaining:
            remainingCount(summary.remaining)
        }
    }

    private func remainingCount(_ count: Int) -> some View {
        let number = Text(count, format: .number)
            .font(.system(size: isSmall ? 42 : 25, weight: .bold, design: .rounded))
            .monospacedDigit()
        return Text("残り \(number) 件")
            .font(.subheadline.weight(.semibold))
    }

    private func gameRow(_ game: WidgetTaskSummary.GameRow) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(GamePaletteColors.color(at: game.colorPaletteIndex, scheme: colorScheme))
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(game.name)
            Spacer(minLength: 4)
            Text("残り \(game.progress.remaining) 件")
                .monospacedDigit()
                .layoutPriority(1)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

@main
struct DailyTasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetTimelineRefresh.kind, provider: RemainingTasksProvider()) { entry in
            RemainingTasksView(entry: entry)
        }
        .configurationDisplayName("今日の残り")
        .description("ゲームの残りタスクを確認できます。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
