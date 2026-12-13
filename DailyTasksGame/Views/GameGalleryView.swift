import AppCore
import SwiftData
import SwiftUI

struct GameGallerySummary: View {
    let records: [GameImageRecord]

    var body: some View {
        HStack(spacing: 12) {
            RecordThumbnail(name: GameGalleryData.sorted(records).first?.imageFileNames.first)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 6) {
                Text("画像の記録を見る").font(.headline)
                Text("画像 \(records.reduce(0) { $0 + $1.imageFileNames.count })枚 · 記録 \(records.count)件")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .foregroundStyle(.primary)
        .padding(.vertical, 4)
    }
}

struct GameGalleryView: View {
    let game: Game
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    private var imageRecords: [GameImageRecord] { game.imageRecords }
    private var tasks: [TaskItem] { game.tasks }
    private var completions: [CompletionRecord] { tasks.flatMap(\.completionRecords) }
    @State private var isAddingRecord = false
    @State private var selected: GalleryRecordPresentation?
    @State private var errorMessage: String?
    @State private var now = Date.now
    @State private var clockRevision = 0

    var body: some View {
        let records = GameGalleryData.sorted(imageRecords)
        let states = GameGalleryData.states(game: game, imageRecords: records, tasks: tasks,
                                           completions: completions, now: now)
        let boundary = phase == .active ? TaskCompletion.periods(for: game, now: now)?.daily.end : nil
        List {
            let headingLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout())
            headingLayout {
                HStack {
                    Circle().fill(GamePaletteColors.color(at: game.colorPaletteIndex, scheme: scheme))
                        .frame(width: 12, height: 12)
                        .accessibilityHidden(true)
                    Text("\(game.name)の記録").font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !dynamicTypeSize.isAccessibilitySize {
                    Spacer()
                }
                Text("全\(records.count)件").font(.subheadline).foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)
            if records.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("画像の記録はありません")
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "photo.on.rectangle")
                    }
                } description: {
                    Text("このゲームの画像の記録がここに表示されます。")
                }
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("galleryEmptyState")
            } else {
                ForEach(records) { record in
                    Button {
                        selected = GalleryRecordPresentation(record, state: states[record.periodKey] ?? .unavailable)
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(record.periodKey).font(.headline)
                                Spacer()
                                Text((states[record.periodKey] ?? .unavailable).rawValue).font(.caption)
                            }
                            HStack(spacing: 6) {
                                ForEach(Array(record.imageFileNames.enumerated()), id: \.offset) { _, name in
                                    RecordThumbnail(name: name).frame(maxWidth: .infinity).frame(height: 76)
                                }
                            }
                            if let memo = record.memo, !memo.isEmpty { Text(memo).font(.subheadline) }
                        }
                        .foregroundStyle(.primary)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Rectangle().fill(.ultraThinMaterial))
                }
            }
            Button { isAddingRecord = true } label: {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        Text("画像を記録")
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Label("画像を記録", systemImage: "photo.badge.plus")
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .listRowBackground(Color.clear)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(TodayAurora().ignoresSafeArea())
        .tint(GamePaletteColors.color(at: game.colorPaletteIndex, scheme: scheme))
        .navigationTitle("ギャラリー")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button { dismiss() } label: { Label("戻る", systemImage: "chevron.left") }
                    .accessibilityLabel("戻る")
            }
        }
        .onAppear { now = .now }
        .onChange(of: phase) { _, phase in if phase == .active { now = .now } }
        .onDeviceClockChange {
            now = .now
            clockRevision &+= 1
        }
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
                // 画面を離れた場合や境界の更新による待機取消。
            } catch { errorMessage = error.localizedDescription }
        }
        .sheet(isPresented: $isAddingRecord, onDismiss: { now = .now }) {
            GameImageRecordAddView(game: game)
        }
        .sheet(item: $selected) { item in
            GalleryRecordDetail(item: item, delete: { delete(item.id) })
        }
        .alert("画像の記録を削除できませんでした", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) { Button("OK", role: .cancel) { errorMessage = nil } }
        message: { Text(errorMessage ?? "") }
    }

    private func delete(_ id: UUID) -> String? {
        guard let record = imageRecords.first(where: { $0.id == id }) else { selected = nil; return nil }
        do {
            let fileError = try RecordImageStore.deleteRecord(record, context: context)
            selected = nil
            if let fileError { errorMessage = "記録は削除しましたが、画像ファイルを削除できませんでした。\(fileError)" }
            return nil
        } catch { return error.localizedDescription }
    }
}

// 削除後のモデルにアクセスしないよう、拡大画面へは表示値を渡す。
private struct GalleryRecordPresentation: Identifiable {
    let id: UUID
    let date: String
    let memo: String?
    let names: [String]
    let state: GameDetailData.DayState

    init(_ record: GameImageRecord, state: GameDetailData.DayState) {
        id = record.id
        date = record.periodKey
        memo = record.memo
        names = record.imageFileNames
        self.state = state
    }
}

private struct GalleryRecordDetail: View {
    let item: GalleryRecordPresentation
    let delete: () -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDeletion = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(item.state.rawValue).font(.subheadline)
                if item.names.isEmpty {
                    ContentUnavailableView("画像がありません", systemImage: "photo")
                } else {
                    RecordImagePages(names: item.names)
                }
                if let memo = item.memo, !memo.isEmpty {
                    ScrollView { Text(memo).frame(maxWidth: .infinity, alignment: .leading).padding() }
                        .frame(maxHeight: 140)
                }
                Button("記録を削除", role: .destructive) { confirmsDeletion = true }
                    .frame(minHeight: 44).padding(.bottom)
            }
            .navigationTitle(item.date)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } } }
            .alert("記録を削除しますか", isPresented: $confirmsDeletion) {
                Button("削除", role: .destructive) { errorMessage = delete() }
                Button("やめる", role: .cancel) { }
            } message: { Text("この記録と画像ファイルを削除します。") }
            .alert("削除できませんでした", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) { Button("OK", role: .cancel) { errorMessage = nil } }
            message: { Text(errorMessage ?? "") }
        }
    }
}

struct RecordThumbnail: View {
    let name: String?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit() }
            else { Image(systemName: "photo").resizable().scaledToFit().padding(12).foregroundStyle(.secondary) }
        }
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .task(id: name) { image = RecordImageStore().load(name) }
        .accessibilityLabel(image == nil ? "画像なし、または読み込みできません" : "記録の画像")
    }
}

struct RecordImagePages: View {
    let names: [String]

    var body: some View {
        TabView {
            ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                VStack {
                    RecordThumbnail(name: name)
                    Text("\(index + 1) / \(names.count)").font(.caption)
                }
                .padding()
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
    }
}
