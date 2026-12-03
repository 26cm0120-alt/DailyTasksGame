import AppCore
import SwiftUI

struct GameColorPicker: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: Int

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))]) {
            ForEach(0..<GameColorPalette.count, id: \.self) { index in
                Button {
                    selection = index
                } label: {
                    Circle()
                        .fill(GamePaletteColors.color(at: index, scheme: colorScheme))
                        .frame(width: 28, height: 28)
                        .padding(3)
                        .overlay {
                            if selection == index {
                                Circle().strokeBorder(Color.primary, lineWidth: 2)
                            }
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(GamePaletteColors.name(at: index))
                .accessibilityAddTraits(selection == index ? .isSelected : [])
            }
        }
    }
}
