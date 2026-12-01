import PhotosUI
import SwiftUI
import UIKit

struct GameImageFields: View {
    let currentFileName: String?
    @Binding var draft: GameImageDraft
    @Binding var isLoading: Bool
    @State private var selection: PhotosPickerItem?
    @State private var imageError: String?
    @State private var requestID: UUID?

    private var hasImage: Bool {
        switch draft {
        case .unchanged: currentFileName != nil
        case .replace: true
        case .remove: false
        }
    }

    private var image: UIImage? {
        switch draft {
        case .unchanged: GameImageStore().load(currentFileName)
        case let .replace(data): UIImage(data: data)
        case .remove: nil
        }
    }

    var body: some View {
        let configured = hasImage
        Section("ゲーム画像") {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 140)
                    .accessibilityLabel("設定したゲーム画像")
            }
            PhotosPicker(selection: $selection, matching: .images) {
                Text(configured ? "変更する" : "画像を選ぶ")
            }
            if isLoading { ProgressView("画像を読み込み中") }
            if configured {
                Button("削除する", role: .destructive) {
                    selection = nil
                    draft = .remove
                }
            }
        }
        .task(id: selection) {
            guard let selection else {
                requestID = nil
                isLoading = false
                return
            }
            let request = UUID()
            requestID = request
            isLoading = true
            defer {
                // 選び直し前の処理で、次の読み込み状態を解除しない。
                if requestID == request {
                    isLoading = false
                    requestID = nil
                }
            }
            do {
                guard let data = try await selection.loadTransferable(type: Data.self) else {
                    throw GameImageStore.ImageError.invalidImage
                }
                try Task.checkCancellation()
                draft = .replace(try GameImageStore().resizedData(data))
            } catch is CancellationError {
                // 選び直し・削除・キャンセル時は古い選択結果を反映しない。
            } catch {
                if requestID == request { imageError = error.localizedDescription }
            }
        }
        .alert("画像を読み込めませんでした", isPresented: Binding(
            get: { imageError != nil }, set: { if !$0 { imageError = nil } }
        )) {
            Button("OK", role: .cancel) { imageError = nil }
        } message: {
            Text(imageError ?? "")
        }
    }
}
