import SwiftUI

struct TaskResetFields: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private static let weekdayNames = ["日曜日", "月曜日", "火曜日", "水曜日", "木曜日", "金曜日", "土曜日"]

    let game: Game
    let kind: TaskKind
    @Binding var usesCustomReset: Bool
    @Binding var time: ResetTime
    @Binding var weekday: Int
    var isChangingKind = false

    var body: some View {
        Section {
            if dynamicTypeSize.isAccessibilitySize {
                resetModePicker.pickerStyle(.inline)
            } else {
                resetModePicker
            }
            if usesCustomReset {
                if kind == .weekly {
                    Picker("曜日", selection: $weekday) {
                        ForEach(1...7, id: \.self) { day in
                            Text(Self.weekdayNames[day - 1]).tag(day)
                        }
                    }
                    .accessibilityIdentifier("taskResetWeekday")
                }
                ResetTimeInput(time: $time)
            }
        } header: {
            Text("リセット")
        } footer: {
            if isChangingKind {
                Text("種別を変更して保存すると、完了記録が削除され、個別リセット設定も解除されます。")
            }
        }
        .disabled(isChangingKind)
        .onChange(of: usesCustomReset) { _, custom in
            if custom { loadGameDefaults() }
        }
        .onChange(of: kind) { _, _ in
            usesCustomReset = false
            loadGameDefaults()
        }
    }

    private var resetModePicker: some View {
        Picker("リセット設定", selection: $usesCustomReset) {
            Text("ゲームの設定に従う（\(gameResetDescription)）")
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .tag(false)
            Text("個別設定").tag(true)
        }
        .accessibilityIdentifier("taskResetMode")
    }

    private var gameResetDescription: String {
        let resetTime = kind == .daily ? game.resetTime : game.weeklyResetTime
        let formattedTime = String(format: "%02d:%02d", resetTime.hour, resetTime.minute)
        guard kind == .weekly, (1...Self.weekdayNames.count).contains(game.weeklyResetWeekday) else {
            return formattedTime
        }
        return "\(Self.weekdayNames[game.weeklyResetWeekday - 1]) \(formattedTime)"
    }

    private func loadGameDefaults() {
        time = kind == .daily ? game.resetTime : game.weeklyResetTime
        weekday = game.weeklyResetWeekday
    }
}
