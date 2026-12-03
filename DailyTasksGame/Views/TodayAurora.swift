import SwiftUI

struct TodayAurora: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        ZStack {
            isDark ? Color(red: 0.065, green: 0.07, blue: 0.12) : Color(red: 0.96, green: 0.96, blue: 0.94)
            RadialGradient(colors: [.purple.opacity(isDark ? 0.42 : 0.19), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 340)
            RadialGradient(colors: [.cyan.opacity(isDark ? 0.24 : 0.18), .clear],
                           center: UnitPoint(x: 1, y: 0.28), startRadius: 0, endRadius: 275)
            RadialGradient(colors: [.mint.opacity(isDark ? 0.20 : 0.22), .clear],
                           center: .bottom, startRadius: 0, endRadius: 310)
        }
        .accessibilityHidden(true)
    }
}
