// TelegramCustomEmojiReactions.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

// MARK: - TelegramCustomEmojiReactions

/// The custom emoji a channel can add as reactions: the user's emoji packs, the picked emoji, and
/// the channel's boost level, which caps how many can be picked, as in Telegram.
@MainActor @Observable final class TelegramCustomEmojiReactions {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
    }

    // MARK: Internal

    /// Nil until Telegram says; a channel at level 0 can't add custom emoji.
    private(set) var boostLevel: Int?
    /// The installed emoji packs, nil until loaded.
    private(set) var packs: [StickerSetInfo]?
    private(set) var packStickers = [TdInt64: [Sticker]]()
    /// The picked custom emoji, by id, to show them.
    private(set) var pickedStickers = [TdInt64: Sticker]()

    static func customEmojiId(_ sticker: Sticker) -> TdInt64? {
        if case .stickerFullTypeCustomEmoji(let value) = sticker.fullType {
            value.customEmojiId
        } else {
            nil
        }
    }

    func loadBoostLevel() async {
        boostLevel = try? await service.getChatBoostStatus(chatId: chatId).level
    }

    func loadPacks() async {
        guard packs == nil else { return }
        packs = await (try? service.getInstalledStickerSets(stickerType: .stickerTypeCustomEmoji))?.sets ?? []
    }

    func loadPack(_ id: TdInt64) async {
        guard packStickers[id] == nil,
              let set = try? await service.getStickerSet(setId: id) else { return }
        packStickers[id] = set.stickers
        for sticker in set.stickers {
            if let id = Self.customEmojiId(sticker) {
                pickedStickers[id] = pickedStickers[id] ?? sticker
            }
        }
    }

    /// Fetches the picked emoji that aren't known yet.
    func loadPicked(_ ids: [TdInt64]) async {
        let missing = ids.filter { pickedStickers[$0] == nil }
        guard !missing.isEmpty,
              let stickers = try? await service.getCustomEmojiStickers(customEmojiIds: missing) else { return }
        for sticker in stickers.stickers {
            if let id = Self.customEmojiId(sticker) {
                pickedStickers[id] = sticker
            }
        }
    }

    // MARK: Private

    private let chatId: Int64
    private let service: any TelegramService
}
