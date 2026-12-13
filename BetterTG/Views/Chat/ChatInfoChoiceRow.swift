// ChatInfoChoiceRow.swift

import SwiftUI

/// A row in a ticked list: its content, then a tick when it's the one picked.
struct ChatInfoChoiceRow<Content: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: action) {
            HStack {
                content
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
            .foregroundStyle(.primary)
            .contentShape(.rect)
        }
    }
}
