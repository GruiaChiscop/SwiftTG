// TelegramStickerSetLookup.swift

import Foundation

/// What typing a sticker set's name found, like Telegram's group sticker set screen.
enum TelegramStickerSetLookup: Equatable {
    case none
    case searching
    case notFound
    case found(id: Int64, title: String, count: Int)
}
