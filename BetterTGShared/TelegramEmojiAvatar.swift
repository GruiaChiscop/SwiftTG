// TelegramEmojiAvatar.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

// MARK: - TelegramEmojiAvatar

/// Telegram's Use an Emoji: a custom emoji or a sticker on a gradient, set as a group or channel
/// photo. Like Telegram, the first default emoji and background start picked, and without Premium
/// only the first 7 backgrounds and no stickers can be used.
@MainActor @Observable final class TelegramEmojiAvatar {
    // MARK: Lifecycle

    init(service: any TelegramService) {
        self.service = service
    }

    // MARK: Internal

    struct Background: Identifiable, Equatable {
        let id: Int
        let topColor: Int
        let bottomColor: Int

        /// Like Telegram, all but the first 7 need Premium.
        var isPremium: Bool { id >= 7 }
    }

    enum PremiumNeeded {
        case background
        case sticker
    }

    /// Telegram-iOS's AvatarBackground.defaultBackgrounds, without the one it lists twice.
    static let backgrounds: [Background] = [
        (0x5BD1CA, 0x538EDB), (0x61DBA8, 0x52ABD6), (0xBDCB57, 0x4ABE6E), (0xD971BF, 0x986CE9),
        (0xEE8C56, 0xEC628F), (0xF2994F, 0xE76667), (0xF0B948, 0xEF7E4B),
        (0x94A3B0, 0x6C7B87), (0x949487, 0x707062), (0xB09F99, 0x8F7E72), (0xEBA15B, 0xA16730),
        (0xE8B948, 0xB87C30), (0x5E6F91, 0x415275), (0x565D61, 0x3B4347), (0x8F6655, 0x68443F),
        (0x1B1B1B, 0x000000), (0xAE72E3, 0x8854B5), (0xC269BE, 0x8B4384), (0x469CD3, 0x2E78A8),
        (0x5BCEC5, 0x36928E), (0x5FD66F, 0x319F76), (0x66B27A, 0x33786D), (0x6C9CF4, 0x5C6AEC),
        (0xDA76A8, 0xAE5891), (0xE66473, 0xA74559), (0xAF75BC, 0x895196), (0x438CB9, 0x2D6283),
        (0x81B6B2, 0x4B9A96), (0xCAB560, 0x8C803C), (0xADB070, 0x6B7D54), (0xBC7051, 0x975547),
        (0xC7835E, 0x9E6345), (0xE68A3C, 0xD45393), (0x6BE2F2, 0x6675F7), (0xC56DF4, 0x6073F4),
        (0xEBC92F, 0x54B848),
    ]
        .enumerated()
        .map { Background(id: $0.offset, topColor: $0.element.0, bottomColor: $0.element.1) }

    var selected: Sticker?
    var background = TelegramEmojiAvatar.backgrounds[0]

    /// Telegram's default emoji for chat photos, nil until loaded.
    private(set) var defaultEmoji: [Sticker]?
    private(set) var emojiPacks = [StickerSetInfo]()
    private(set) var favouriteStickers = [Sticker]()
    private(set) var recentStickers = [Sticker]()
    private(set) var stickerPacks = [StickerSetInfo]()
    private(set) var packStickers = [TdInt64: [Sticker]]()
    private(set) var isPremium = false

    var premiumNeeded: PremiumNeeded? {
        guard !isPremium else { return nil }
        if background.isPremium {
            return .background
        }
        if let selected, !Self.isCustomEmoji(selected) {
            return .sticker
        }
        return nil
    }

    /// The photo to set, as TDLib takes it.
    var photo: InputChatPhoto? {
        guard let selected else { return nil }
        let type: ChatPhotoStickerType =
            if case .stickerFullTypeCustomEmoji(let value) = selected.fullType {
                .chatPhotoStickerTypeCustomEmoji(ChatPhotoStickerTypeCustomEmoji(customEmojiId: value.customEmojiId))
            } else {
                .chatPhotoStickerTypeRegularOrMask(ChatPhotoStickerTypeRegularOrMask(
                    stickerId: selected.id,
                    stickerSetId: selected.setId,
                ))
            }
        return .inputChatPhotoSticker(InputChatPhotoSticker(sticker: ChatPhotoSticker(
            backgroundFill: .backgroundFillGradient(BackgroundFillGradient(
                bottomColor: background.bottomColor,
                rotationAngle: 0,
                topColor: background.topColor,
            )),
            type: type,
        )))
    }

    static func isCustomEmoji(_ sticker: Sticker) -> Bool {
        if case .stickerFullTypeCustomEmoji = sticker.fullType {
            true
        } else {
            false
        }
    }

    func load() async {
        guard defaultEmoji == nil else { return }
        async let premium = try? service.getMe().isPremium
        async let defaults = try? service.getDefaultChatPhotoCustomEmojiStickers().stickers
        async let emoji = try? service.getInstalledStickerSets(stickerType: .stickerTypeCustomEmoji).sets
        async let stickers = try? service.getInstalledStickerSets(stickerType: .stickerTypeRegular).sets
        async let favourites = try? service.getFavoriteStickers().stickers
        async let recents = try? service.getRecentStickers(isAttached: false).stickers
        isPremium = await premium ?? false
        let loadedDefaults = await defaults ?? []
        emojiPacks = await emoji ?? []
        stickerPacks = await stickers ?? []
        favouriteStickers = await favourites ?? []
        recentStickers = await recents ?? []
        defaultEmoji = loadedDefaults
        if selected == nil {
            selected = loadedDefaults.first
        }
    }

    func loadPack(_ id: TdInt64) async {
        guard packStickers[id] == nil,
              let set = try? await service.getStickerSet(setId: id) else { return }
        packStickers[id] = set.stickers
    }

    // MARK: Private

    private let service: any TelegramService
}
