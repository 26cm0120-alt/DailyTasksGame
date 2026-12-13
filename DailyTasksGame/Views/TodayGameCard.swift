import AppCore
import SwiftUI
import UIKit

struct TodayTaskData: Identifiable {
    let task: TaskItem
    let periodKey: String?
    let isCompleted: Bool

    var id: UUID { task.id }
}

struct TodayCardData: Identifiable {
    let game: Game
    let tasks: [TodayTaskData]
    let progress: TodayProgress
    let nextReset: (kind: TaskKind, end: Date)?

    var id: UUID { game.id }

    init?(
        game: Game, tasks: [TaskItem], recordsByTask: [UUID: [CompletionRecord]], date: Date,
        timeZone: TimeZone = .autoupdatingCurrent
    ) {
        guard game.isActive else { return nil }
        let resolved = tasks.filter(\.isEnabled).compactMap { task -> (row: TodayTaskData, kind: TaskKind, end: Date)? in
            // 判定できない期間を未完了として数えず、行・進捗・次の境界から同時に除く。
            guard let period = TaskCompletion.period(for: task, now: date, timeZone: timeZone) else { return nil }
            let row = TodayTaskData(
                task: task, periodKey: period.key,
                isCompleted: TaskCompletion.isCompleted(in: recordsByTask[task.id, default: []], periodKey: period.key)
            )
            return (row, task.kind, period.end)
        }
        let rows = resolved.map(\.row)
        let statuses: [TodayProgress.TaskStatus] = rows.map { $0.isCompleted ? .completed : .pending }
        guard let progress = TodayProgress(isActive: game.isActive, tasks: statuses) else { return nil }

        self.game = game
        self.tasks = rows
        self.progress = progress
        nextReset = resolved.min { $0.end < $1.end }.map { ($0.kind, $0.end) }
    }
}

struct TodayHeader: View {
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize = 48
    let date: Date
    let progresses: [TodayProgress]

    private var remaining: Int { TodayProgress.totalRemaining(in: progresses) }
    private var total: Int { progresses.reduce(0) { $0 + $1.total } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 12) {
                    title
                    Spacer(minLength: 8)
                    count
                }
                VStack(alignment: .leading, spacing: 10) {
                    title
                    count
                }
            }
            if total > 0 {
                ProgressView(value: Double(total - remaining), total: Double(total))
                    .tint(colorScheme == .dark ? Color.teal : Color.indigo)
                    .accessibilityLabel("全体の進捗")
                    .accessibilityValue("\(total - remaining)件完了、全\(total)件")
            }
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: TodayDateFormat.header.string(from: date))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("今日のタスク")
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var count: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("全体の残り")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(remaining, format: .number)
                    .font(.system(size: numberSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("件").font(.subheadline.weight(.semibold))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct TodayGameCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .title2) private var numberSize = 32
    let data: TodayCardData
    let date: Date
    let isExpanded: Bool
    let toggleExpansion: () -> Void
    let toggleTask: (TodayTaskData) -> Void
    @State private var thumbnail: UIImage?

    private var accent: Color { GamePaletteColors.color(at: data.game.colorPaletteIndex, scheme: colorScheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                NavigationLink {
                    GameDetailView(game: data.game)
                } label: {
                    HStack(spacing: 9) {
                        Circle().fill(accent).frame(width: 9, height: 9)
                            .accessibilityHidden(true)
                        if let thumbnail {
                            Image(uiImage: thumbnail).resizable().scaledToFit()
                                .frame(width: 40, height: 40).accessibilityHidden(true)
                        }
                        Text(data.game.name).font(.headline)
                        Spacer(minLength: 8)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .navigationLinkIndicatorVisibility(.hidden)
                .buttonStyle(.plain)
                .accessibilityHint("ゲームの詳細を開く")

                Button(action: toggleExpansion) {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(data.game.name)を\(isExpanded ? "折りたたむ" : "開く")")
                .accessibilityValue(isExpanded ? "展開中" : "折りたたみ中")
            }

            resetLabel

            if isExpanded {
                if data.tasks.isEmpty {
                    Text("有効なタスクがありません")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(data.tasks) { row in
                            taskRow(row)
                        }
                    }
                }
            }

            if data.progress.isComplete {
                Button(action: toggleExpansion) {
                    HStack {
                        Label("完了", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("残り0件／全\(data.progress.total)件")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isExpanded ? "展開中" : "折りたたみ中")
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("残り").foregroundStyle(.secondary)
                    Text(data.progress.remaining, format: .number)
                        .font(.system(size: numberSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                    Text(isExpanded ? "件／全\(data.progress.total)件" : "件").foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(14)
        .background {
            let shape = RoundedRectangle(cornerRadius: 23)
            shape.fill(.thinMaterial)
                .overlay {
                    shape.fill(colorScheme == .dark ? Color.white.opacity(0.035) : Color.white.opacity(0.62))
                }
                .overlay {
                    shape.fill(RadialGradient(
                        colors: [accent.opacity(colorScheme == .dark ? 0.20 : 0.13), .clear],
                        center: .topTrailing, startRadius: 0, endRadius: 135
                    ))
                }
                .overlay {
                    shape.strokeBorder(colorScheme == .dark ? .white.opacity(0.14) : .black.opacity(0.12))
                }
                .shadow(color: colorScheme == .dark ? .clear : .black.opacity(0.10), radius: 8, y: 3)
        }
        .task(id: data.game.imageFileName) {
            thumbnail = GameImageStore().load(data.game.imageFileName)
        }
    }

    @ViewBuilder
    private var resetLabel: some View {
        if let reset = data.nextReset {
            let kind = reset.kind == .daily ? "日次" : "週次"
            let formatter = reset.kind == .daily ? TodayDateFormat.dailyReset : TodayDateFormat.weeklyReset
            let label = "\(kind)リセット \(formatter.string(from: reset.end))"
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Text(verbatim: label)
                    Spacer()
                    countdown(to: reset.end)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: label)
                    countdown(to: reset.end)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func countdown(to end: Date) -> some View {
        HStack(spacing: 4) {
            Text("あと")
            Text(timerInterval: date...end, countsDown: true, showsHours: true)
                .monospacedDigit()
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    private func taskRow(_ row: TodayTaskData) -> some View {
        Button {
            toggleTask(row)
        } label: {
            let textLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 6))
            HStack(alignment: dynamicTypeSize.isAccessibilitySize ? .top : .center, spacing: 10) {
                Image(systemName: row.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(row.isCompleted ? accent : Color.secondary)
                    .accessibilityHidden(true)
                textLayout {
                    Text(row.task.title)
                        .font(.subheadline)
                        .strikethrough(row.isCompleted)
                        .foregroundStyle(row.isCompleted ? .secondary : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !dynamicTypeSize.isAccessibilitySize {
                        Spacer(minLength: 6)
                    }
                    Text(row.task.kind == .daily ? "デイリー" : "ウィークリー")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(row.isCompleted ? "完了" : "未完了")
        .accessibilityIdentifier("todayTask-\(row.id)")
    }
}

private enum TodayDateFormat {
    static let header = japaneseFormatter("M月d日（EEE）")
    static let dailyReset = japaneseFormatter("HH:mm")
    static let weeklyReset = japaneseFormatter("EEEE HH:mm")

    private static func japaneseFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = format
        return formatter
    }
}

struct TodayListRow: ViewModifier {
    var insets = EdgeInsets(top: 0, leading: 16, bottom: 10, trailing: 16)

    func body(content: Content) -> some View {
        content
            .listRowInsets(insets)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
