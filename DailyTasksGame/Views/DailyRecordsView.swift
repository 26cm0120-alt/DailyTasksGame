import SwiftUI

struct DailyRecordsView: View {
    let games: [Game]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var now: Date
    @State private var date: Date
    @State private var selectedRecord: ImagePresentation?

    init(games: [Game]) {
        self.games = games
        let openedAt = Date.now
        _now = State(initialValue: openedAt)
        _date = State(initialValue: Calendar.autoupdatingCurrent.startOfDay(for: openedAt))
    }

    var body: some View {
        let calendar = localCalendar
        let today = calendar.startOfDay(for: now)
        let boundary = scenePhase == .active
            ? StatisticsData.nextRefresh(games: games, now: now, timeZone: calendar.timeZone) : nil

        Group {
            if games.isEmpty {
                ContentUnavailableView(
                    "ゲームを登録してください", systemImage: "gamecontroller",
                    description: Text("「今日」タブからゲームを追加できます。")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        dateSelector(today: today, calendar: calendar)
                        ForEach(games, id: \.id) { game in
                            let entry = DailyRecordsData.entry(game: game, date: date, now: now, calendar: calendar)
                            gameCard(game, entry: entry)
                        }
                    }
                    .padding()
                }
            }
        }
        .background(TodayAurora().ignoresSafeArea())
        .navigationTitle("その日の記録")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshDate() }
        }
        .onDeviceClockChange { refreshDate() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            refreshDate()
        }
        .task(id: boundary) {
            guard let boundary else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, boundary.timeIntervalSinceNow)))
                refreshDate()
            } catch {
                return
            }
        }
        .sheet(item: $selectedRecord) { item in
            NavigationStack {
                RecordImagePages(names: item.names)
                    .navigationTitle(item.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("閉じる") { selectedRecord = nil }
                        }
                    }
            }
        }
    }

    private var localCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }

    private func dateSelector(today: Date, calendar: Calendar) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    Text("対象日").accessibilityHidden(true)
                    datePicker(today: today, calendar: calendar)
                        .labelsHidden()
                    HStack {
                        dateButton("前の日", icon: "chevron.left", offset: -1, calendar: calendar)
                        Spacer()
                        nextDayButton(today: today, calendar: calendar)
                    }
                }
                .padding(.vertical, 8)
            } else {
                HStack {
                    dateButton("前の日", icon: "chevron.left", offset: -1, calendar: calendar)
                    datePicker(today: today, calendar: calendar)
                    nextDayButton(today: today, calendar: calendar)
                }
            }
        }
        .padding(.horizontal, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func datePicker(today: Date, calendar: Calendar) -> some View {
        DatePicker("対象日", selection: $date, in: ...today, displayedComponents: .date)
            .datePickerStyle(.compact)
            .environment(\.calendar, calendar)
            .environment(\.locale, Locale(identifier: "ja_JP"))
            .accessibilityIdentifier("dailyRecordsDate")
    }

    private func nextDayButton(today: Date, calendar: Calendar) -> some View {
        dateButton("次の日", icon: "chevron.right", offset: 1, calendar: calendar)
            .disabled(calendar.isDate(date, inSameDayAs: today))
    }

    private func dateButton(_ title: String, icon: String, offset: Int, calendar: Calendar) -> some View {
        Button {
            if let next = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)) {
                date = next
            }
        } label: {
            Image(systemName: icon).frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func gameCard(_ game: Game, entry: DailyRecordsData.Entry) -> some View {
        let headerLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return VStack(alignment: .leading, spacing: 10) {
            headerLayout {
                Label {
                    Text(game.name).font(.headline)
                } icon: {
                    Image(systemName: "circle.fill").font(.caption2)
                        .foregroundStyle(GamePaletteColors.color(at: game.colorPaletteIndex, scheme: colorScheme))
                }
                if !dynamicTypeSize.isAccessibilitySize {
                    Spacer(minLength: 8)
                }
                Text(entry.state.rawValue).font(.subheadline)
            }
            if let key = entry.periodKey {
                Text("ゲーム日 \(key)").font(.caption).foregroundStyle(.secondary)
            }
            if entry.records.isEmpty {
                Text("画像の記録なし").font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(entry.records, id: \.id) { record in
                    recordRow(record, title: game.name)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private func recordRow(_ record: GameImageRecord, title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !record.imageFileNames.isEmpty {
                Button {
                    selectedRecord = ImagePresentation(id: record.id, title: title, names: record.imageFileNames)
                } label: {
                    HStack(spacing: 6) {
                        ForEach(Array(record.imageFileNames.enumerated()), id: \.offset) { _, name in
                            RecordThumbnail(name: name).frame(maxWidth: .infinity).frame(height: 76)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("画像を拡大")
                .accessibilityValue("\(record.imageFileNames.count) 枚")
            }
            if let memo = record.memo, !memo.isEmpty {
                Text(memo).font(.subheadline)
            }
        }
    }

    private func refreshDate() {
        let calendar = localCalendar
        let updated = Date.now
        let newToday = calendar.startOfDay(for: updated)
        if calendar.isDate(date, inSameDayAs: now) || date > newToday {
            date = newToday
        }
        now = updated
    }

    private struct ImagePresentation: Identifiable {
        let id: UUID
        let title: String
        let names: [String]
    }
}
