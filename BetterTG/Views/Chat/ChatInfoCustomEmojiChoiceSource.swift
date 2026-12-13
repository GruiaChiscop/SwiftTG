// ChatInfoCustomEmojiChoiceSource.swift

import Foundation
@preconcurrency import TDLibKit

/// Where a custom emoji picker's first emoji come from, like Telegram: the default logos, or the
/// default statuses for chats.
enum ChatInfoCustomEmojiChoiceSource {
    case logos
    case statuses

    // MARK: Internal

    func defaults(service: any TelegramService) async throws -> [Sticker] {
        switch self {
        case .logos:
            return try await service.getDefaultBackgroundCustomEmojiStickers().stickers
        case .statuses:
            let ids = try await service.getDefaultChatEmojiStatuses().customEmojiIds
            guard !ids.isEmpty else { return [] }
            return try await service.getCustomEmojiStickers(customEmojiIds: ids).stickers
        }
    }
}
