// ChatInfoColorGrid.swift

import SwiftUI

/// A grid of colour choices; tapping one picks it.
struct ChatInfoColorGrid: View {
    let options: [TelegramChatAppearance.Option]
    @Binding var selection: Int

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 8) {
            ForEach(options) { option in
                Button {
                    selection = option.id
                } label: {
                    ChatInfoColorSwatch(option: option, isSelected: option.id == selection)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }
}
