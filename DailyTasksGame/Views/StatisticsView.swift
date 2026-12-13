import AppCore
import Charts
import SwiftData
import SwiftUI

struct StatisticsView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Game.sortOrder) private var games: [Game]
    @Query private var tasks: [TaskItem]
    @Query private var records: [CompletionRecord]
    @State private var gameID: UUID?
    @State private var now = Date.now

    var body: some View {
        let timeZone = TimeZone.autoupdatingCurrent
        let nextRefresh = scenePhase == .active
            ? StatisticsData.nextRefresh(games: games, now: now, timeZone: timeZone) : nil

        NavigationStack {
            Group {
                if games.isEmpty {
                    ContentUnavailableView(
                        "ゲームを登録してください", systemImage: "gamecontroller",
                        description: Text("「今日」タブからゲームを追加できます。")
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            NavigationLink {
                                DailyRecordsView(games: games)
                            } label: {
                                HStack {
                                    Label("その日の記録", systemImage: "photo.on.rectangle")
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                }
                                .padding(14)
                                .foregroundStyle(.primary)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                            gamePicker
                            if let weeks = StatisticsData.weeks(
                                games: games, tasks: tasks, records: records,
                                gameID: gameID, now: now, timeZone: timeZone
                            ) {
                                WeeklyAchievementChart(weeks: weeks, timeZone: timeZone)
                            } else {
                                Text("集計できません")
                            }
                        }
                        .padding()
                    }
                }
            }
            .background(TodayAurora().ignoresSafeArea())
            .navigationTitle("統計")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { now = .now }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = .now }
        }
        .onChange(of: games.map(\.id)) { _, ids in
            if let gameID, !ids.contains(gameID) { self.gameID = nil }
        }
        .onDeviceClockChange { now = .now }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            now = .now
        }
        .task(id: nextRefresh) {
            guard let nextRefresh else { return }
            do {
                // 暦日またはゲーム日の境界で、開いたままの表示を更新する。
                try await Task.sleep(for: .seconds(max(0, nextRefresh.timeIntervalSinceNow)))
                now = .now
            } catch is CancellationError {
                return
            } catch {
                return
            }
        }
    }

    private var gamePicker: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout())
        return layout {
            Text("対象ゲーム").font(.subheadline)
            if !dynamicTypeSize.isAccessibilitySize {
                Spacer()
            }
            Picker("対象ゲーム", selection: $gameID) {
                Text("全ゲーム").tag(nil as UUID?)
                ForEach(games, id: \.id) { game in
                    Text(game.name).tag(Optional(game.id))
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("statisticsGameFilter")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 8 : 0)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct WeeklyAchievementChart: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let weeks: [WeeklyAchievementCalculator.Week]
    let timeZone: TimeZone

    private var dayFormat: Date.FormatStyle {
        Date.FormatStyle(
            locale: Locale(identifier: "ja_JP"), calendar: Calendar(identifier: .gregorian),
            timeZone: timeZone
        )
        .month(.defaultDigits).day()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("週ごとの達成率").font(.headline)
            chart
            VStack(alignment: .leading, spacing: 10) {
                ForEach(weeks, id: \.startDate) { week in
                    Divider()
                    weekRow(week)
                }
            }
            .font(.subheadline)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private var chart: some View {
        let startLabels = weeks.map { $0.startDate.formatted(dayFormat) }
        let axisLabels = dynamicTypeSize.isAccessibilitySize
            ? Array(startLabels.prefix(1)) + Array(startLabels.dropFirst().suffix(1))
            : startLabels
        return Chart(weeks, id: \.startDate) { week in
            if let rate = week.achievementRate {
                BarMark(
                    x: .value("週の開始日", week.startDate.formatted(dayFormat)),
                    y: .value("達成率", rate)
                )
                .foregroundStyle(Color.accentColor)
                .cornerRadius(4)
            }
        }
        .chartXScale(domain: startLabels)
        .chartYScale(domain: 0.0...1.0)
        .chartXAxis {
            AxisMarks(values: axisLabels) { value in
                if dynamicTypeSize.isAccessibilitySize, let label = value.as(String.self) {
                    // 横軸は最初と最後の週を示し、各週の日付は下の一覧で読めるようにする。
                    AxisValueLabel {
                        Text(label)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                } else {
                    AxisValueLabel().foregroundStyle(.primary)
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0.0, 0.25, 0.5, 0.75, 1.0]) { value in
                AxisGridLine()
                if let rate = value.as(Double.self) {
                    AxisValueLabel {
                        Text(rate, format: .percent).foregroundStyle(.primary)
                    }
                }
            }
        }
        .frame(height: 190)
        // 軸の文字がプロット領域を圧迫しないよう、グラフ内だけに上限を設ける。
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityHidden(true)
    }

    private func weekRow(_ week: WeeklyAchievementCalculator.Week) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                weekPeriod(week)
                Spacer(minLength: 12)
                weekCounts(week)
            }
            VStack(alignment: .leading, spacing: 4) {
                weekPeriod(week)
                weekCounts(week)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func weekPeriod(_ week: WeeklyAchievementCalculator.Week) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { weekPeriodLabels(week) }
            VStack(alignment: .leading, spacing: 2) { weekPeriodLabels(week) }
        }
    }

    @ViewBuilder
    private func weekPeriodLabels(_ week: WeeklyAchievementCalculator.Week) -> some View {
        Text("\(week.startDate.formatted(dayFormat))〜\(week.endDate.formatted(dayFormat))")
            .fixedSize(horizontal: false, vertical: true)
        if week.isCurrentWeek {
            Text("途中").foregroundStyle(.secondary)
        }
    }

    private func weekCounts(_ week: WeeklyAchievementCalculator.Week) -> some View {
        HStack(spacing: 8) {
            Text("\(week.completedTaskCount)/\(week.requiredTaskCount) 件")
                .foregroundStyle(.secondary)
                .accessibilityLabel("完了 \(week.completedTaskCount) 件、対象 \(week.requiredTaskCount) 件")
            if let rate = week.achievementRate {
                Text(rate, format: .percent.precision(.fractionLength(0...1)))
                    .fontWeight(.semibold)
            } else {
                Text("対象なし")
            }
        }
        .monospacedDigit()
        .fixedSize(horizontal: true, vertical: false)
    }
}
