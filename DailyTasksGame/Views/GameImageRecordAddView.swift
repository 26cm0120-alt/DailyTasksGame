import AppCore
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct GameImageRecordAddView: View {
    let game: Game
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var selection: [PhotosPickerItem] = []
    @State private var images: [SelectedImage] = []
    @State private var memo = ""
    @State private var isLoading = false
    @State private var requestID: UUID?
    @State private var imageError: String?
    @State private var saveError: String?
    @State private var now = Date.now
    @State private var clockRevision = 0

    private struct SelectedImage: Identifiable {
        let id = UUID()
        let item: PhotosPickerItem
        let data: Data
    }

    private var canSave: Bool {
        !images.isEmpty && !isLoading && images.map(\.item) == selection
    }

    var body: some View {
        let period = TaskCompletion.periods(for: game, now: now)?.daily
        let boundary = phase == .active ? period?.end : nil
        NavigationStack {
            Form {
                Section("記録の対象") {
                    LabeledContent("ゲーム", value: game.name)
                        .accessibilityIdentifier("recordTargetGame")
                    LabeledContent("対象日", value: period?.key ?? "判定できません")
                        .accessibilityIdentifier("recordTargetDay")
                    Text("対象日は保存時点のゲーム日です。リセットをまたぐと切り替わります。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("画像") {
                    PhotosPicker(selection: $selection, maxSelectionCount: 4,
                                 selectionBehavior: .ordered, matching: .images) {
                        Label("写真を選ぶ", systemImage: "photo.on.rectangle")
                    }
                    .disabled(isLoading)
                    Text("選択済み \(selection.count)/4")
                        .accessibilityIdentifier("recordImageCount")
                    if isLoading { ProgressView("画像を読み込み中") }
                    if !images.isEmpty {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                            ForEach(images) { image in
                                VStack {
                                    if let uiImage = UIImage(data: image.data) {
                                        Image(uiImage: uiImage).resizable().scaledToFit().frame(height: 110)
                                    }
                                    Button("取り消す", role: .destructive) {
                                        selection.removeAll { $0 == image.item }
                                        images.removeAll { $0.id == image.id }
                                    }
                                    .frame(minHeight: 44)
                                    .disabled(isLoading)
                                }
                            }
                        }
                    }
                }
                Section("メモ（任意）") {
                    TextEditor(text: $memo).frame(minHeight: 100)
                        .accessibilityLabel("メモ（任意）")
                }
            }
            .navigationTitle("画像を記録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(!canSave || period == nil)
                }
            }
            .alert("画像を読み込めませんでした", isPresented: Binding(
                get: { imageError != nil }, set: { if !$0 { imageError = nil } }
            )) { Button("OK", role: .cancel) { imageError = nil } }
            message: { Text(imageError ?? "") }
            .alert("保存できませんでした", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } }
            )) { Button("OK", role: .cancel) { saveError = nil } }
            message: { Text(saveError ?? "") }
        }
        .onAppear { now = .now }
        .onChange(of: phase) { _, phase in if phase == .active { now = .now } }
        .onDeviceClockChange { now = .now; clockRevision &+= 1 }
        .task(id: BoundaryWaitID(date: boundary, clockRevision: clockRevision)) {
            guard let boundary else { return }
            do {
                var remaining = boundary.timeIntervalSinceNow
                while remaining > 0 {
                    try await Task.sleep(for: .seconds(remaining))
                    remaining = boundary.timeIntervalSinceNow
                }
                try Task.checkCancellation()
                now = .now
            } catch is CancellationError {
                // 閉じた場合・時計変更・境界更新による取消。
            } catch { saveError = error.localizedDescription }
        }
        .task(id: selection) {
            let request = UUID()
            requestID = request
            isLoading = !selection.isEmpty
            defer {
                if requestID == request { isLoading = false; requestID = nil }
            }
            do {
                var loaded: [SelectedImage] = []
                for item in selection {
                    if let cached = images.first(where: { $0.item == item }) { loaded.append(cached); continue }
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw GameImageStore.ImageError.invalidImage
                    }
                    try Task.checkCancellation()
                    loaded.append(SelectedImage(item: item, data: try RecordImageStore().preparedData(data)))
                }
                try Task.checkCancellation()
                if requestID == request { images = loaded }
            } catch is CancellationError {
                // シートを閉じたときの選択結果は反映しない。ファイルはまだ作っていない。
            } catch {
                if requestID == request {
                    imageError = error.localizedDescription
                    selection = images.map(\.item)
                }
            }
        }
    }

    private func save() {
        guard canSave else { return }
        do {
            // 表示に使った時刻は流用せず、保存を押した瞬間に対象日を取り直す。
            _ = try GameImageRecordCreation.create(game: game, images: images.map(\.data), memo: memo,
                                                   context: context, now: .now)
            dismiss()
        } catch {
            // 画像とメモはStateに保持したまま、同じシートで再試行できる。
            now = .now
            saveError = error.localizedDescription
        }
    }
}
