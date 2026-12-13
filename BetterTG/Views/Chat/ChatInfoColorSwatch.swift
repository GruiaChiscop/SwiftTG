// ChatInfoColorSwatch.swift

import SwiftUI

/// One colour choice drawn like Telegram's: the main colour, a second one in the lower corner and
/// a third as a small diamond, ringed when picked. It has no VoiceOver label yet.
struct ChatInfoColorSwatch: View {
    // MARK: Internal

    let option: TelegramChatAppearance.Option
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle().fill(color(at: 0))
            if colors.count > 1 {
                ChatInfoSwatchTriangle()
                    .fill(color(at: 1))
                    .clipShape(.circle)
            }
            if colors.count > 2 {
                Rectangle()
                    .fill(color(at: 2))
                    .frame(width: 12, height: 12)
                    .clipShape(.rect(cornerRadius: 2))
                    .rotationEffect(.degrees(45))
            }
        }
        .frame(width: 36, height: 36)
        .padding(4)
        .overlay {
            if isSelected {
                Circle().strokeBorder(color(at: 0), lineWidth: 2)
            }
        }
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme

    private var colors: [Int] { colorScheme == .dark ? option.darkColors : option.lightColors }

    private func color(at index: Int) -> Color {
        guard colors.indices.contains(index) else { return .clear }
        let value = colors[index]
        return Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
        )
    }
}
