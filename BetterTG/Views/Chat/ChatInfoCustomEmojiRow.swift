// ChatInfoCustomEmojiRow.swift

import SwiftUI
import TDLibKit

/// A custom emoji as a row: its picture, then the emoji it stands for.
struct ChatInfoCustomEmojiRow: View {
    let sticker: Sticker
    let service: any TelegramService

    var body: some View {
        HStack {
            TelegramStickerView(sticker: sticker, service: service, maxSide: 28, playsAnimation: false)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            Text(verbatim: sticker.emoji)
        }
    }
}
