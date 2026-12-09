// TelegramReactionChip.swift

import SwiftUI
import TDLibKit

// MARK: - TelegramReactionChip

/// One of Telegram's reaction chips: the emoji and, above one, the count. Your own reaction is
/// filled.
struct TelegramReactionChip: View {
    // MARK: Internal

    let reaction: MessageReaction
    let isOutgoing: Bool

    var body: some View {
        HStack(spacing: 2) {
            Text(telegramReactionSymbol(reaction.type))
                .font(.body)
            if reaction.totalCount > 1 {
                Text(reaction.totalCount, format: .number)
                    .font(.caption.weight(.medium).monospacedDigit())
            }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 9)
        .frame(minWidth: 42, minHeight: TelegramMessageReactionsView.chipHeight)
        .background(background, in: .capsule)
    }

    // MARK: Private

    private var background: Color {
        if isOutgoing {
            return reaction.isChosen ? .white : .white.opacity(0.2)
        }
        return reaction.isChosen ? .accentColor : .accentColor.opacity(0.12)
    }

    private var foreground: Color {
        if isOutgoing {
            return reaction.isChosen ? .accentColor : .white
        }
        return reaction.isChosen ? .white : .accentColor
    }
}
