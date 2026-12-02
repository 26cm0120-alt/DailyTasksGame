import SwiftData
import SwiftUI

struct TaskEditView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    private let task: TaskItem
    @State private var name: String
    @State private var kind: TaskKind
    @State private var isEnabled: Bool
    @State private var usesCustomReset: Bool
    @State private var resetTime: ResetTime
    @State private var resetWeekday: Int
    @State private var saveError: String?
    @State private var isConfirmingKindChange = false

    init(task: TaskItem) {
        self.task = task
        _name = State(initialValue: task.title)
        _kind = State(initialValue: task.kind)
        _isEnabled = State(initialValue: task.isEnabled)
        _usesCustomReset = State(initialValue: task.customResetTime != nil)
        _resetTime = State(initialValue: task.customResetTime
            ?? (task.kind == .daily ? task.game.resetTime : task.game.weeklyResetTime))
        _resetWeekday = State(initialValue: task.customResetWeekday ?? task.game.weeklyResetWeekday)
    }

    private var isNameValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isKindChanged: Bool {
        kind != task.kind
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("名前") {
                    TextField("タスク名（必須）", text: $name)
                }
                Section("種別") {
                    Picker("種別", selection: $kind) {
                        Text("デイリー").tag(TaskKind.daily)
                        Text("ウィークリー").tag(TaskKind.weekly)
                    }
                    .accessibilityIdentifier("taskKind")
                }
                Section {
                    Toggle("有効", isOn: $isEnabled)
                }
                TaskResetFields(game: task.game, kind: kind, usesCustomReset: $usesCustomReset,
                                time: $resetTime, weekday: $resetWeekday, isChangingKind: isKindChanged)
            }
            .navigationTitle("タスクを編集")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: requestSave)
                        .disabled(!isNameValid)
                }
            }
            .alert("種別を変更しますか？", isPresented: $isConfirmingKindChange) {
                Button("変更して保存", role: .destructive) {
                    save()
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("種別を変更すると、このタスクの完了記録が削除され、個別リセット設定も解除されます")
            }
            .alert("保存できませんでした", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
        }
    }

    private func requestSave() {
        guard isNameValid else { return }
        if isKindChanged {
            isConfirmingKindChange = true
        } else {
            save()
        }
    }

    private func save() {
        guard isNameValid else { return }

        task.title = name
        task.isEnabled = isEnabled
        if isKindChanged {
            task.changeKind(to: kind, context: modelContext)
        } else {
            task.setCustomReset(time: usesCustomReset ? resetTime : nil, weekday: resetWeekday)
        }

        do {
            try modelContext.save()
            NotificationRefreshCoordinator.shared.requestRefresh(context: modelContext)
            dismiss()
        } catch {
            modelContext.rollback()
            saveError = error.localizedDescription
        }
    }
}
