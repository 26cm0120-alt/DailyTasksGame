import SwiftUI

struct GameDetailCalendar: View {
    let data: GameDetailData.Snapshot
    let accent: Color
    let previous: () -> Void
    let next: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button(action: previous) {
                    Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("前月")
                Spacer()
                Text(data.title).font(.headline).accessibilityIdentifier("detailMonthTitle")
                Spacer()
                Button(action: next) {
                    Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("次月")
            }
            .buttonStyle(.plain)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 6) {
                ForEach(["日", "月", "火", "水", "木", "金", "土"], id: \.self) { name in
                    Text(name).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(0..<data.leadingEmptyCount, id: \.self) { _ in
                    Color.clear.frame(height: 44).accessibilityHidden(true)
                }
                ForEach(data.days) { day in
                    VStack(spacing: 4) {
                        Text("\(day.number)")
                            .font(.callout.monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        mark(day.state).frame(width: 18, height: 18)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.key) \(day.state.rawValue)")
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { legend }
                VStack(alignment: .leading, spacing: 8) { legend }
            }
            .font(.caption)
        }
        .tint(accent)
    }

    private var legend: some View {
        Group {
            Label { Text("達成") } icon: { mark(.achieved).frame(width: 14, height: 14) }
            Label { Text("一部完了") } icon: { mark(.partial).frame(width: 14, height: 14) }
            Label { Text("未達成") } icon: { mark(.unachieved).frame(width: 14, height: 14) }
        }
    }

    @ViewBuilder
    private func mark(_ state: GameDetailData.DayState) -> some View {
        switch state {
        case .achieved:
            Circle().fill(accent).overlay {
                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
            }
        case .partial:
            Circle().strokeBorder(accent, lineWidth: 1).overlay {
                HStack(spacing: 0) { accent; Color.clear }.clipShape(Circle())
            }
        case .unachieved:
            Circle().strokeBorder(accent.opacity(0.65), lineWidth: 1)
        case .future:
            Color.clear
        case .unavailable:
            Image(systemName: "questionmark").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct GameDetailPanel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.1), lineWidth: 1) }
    }
}
