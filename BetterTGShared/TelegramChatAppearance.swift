// TelegramChatAppearance.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// A group or channel's Appearance, like Telegram's screen: colours, logos, emoji status, the
/// group's emoji pack and the wallpaper, picked freely, then applied together with Apply Changes
/// once the chat's boost level allows all of them.
@MainActor @Observable final class TelegramChatAppearance {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
    }

    // MARK: Internal

    /// One colour choice: its id, the colours to draw it with, and the boost level it needs in a
    /// channel and in a group.
    struct Option: Identifiable, Equatable {
        let id: Int
        let lightColors: [Int]
        let darkColors: [Int]
        let channelLevel: Int
        let groupLevel: Int
    }

    /// Telegram's seven built-in name colours, which TDLib doesn't list.
    static let builtInNameColors: [Int: Int] = [
        0: 0xCC5049, 1: 0xD67722, 2: 0x955CDB, 3: 0x40A920, 4: 0x309EBA, 5: 0x368AD1, 6: 0xC7508B,
    ]

    let chatId: Int64

    private(set) var isLoaded = false
    private(set) var isChannel = false
    private(set) var isApplying = false
    private(set) var supergroupId: Int64 = 0
    private(set) var boostLevel = 0
    private(set) var levels = TelegramAppearanceLevels(isChannel: false, config: nil)
    private(set) var nameColorOptions = [Option]()
    private(set) var profileColorOptions = [Option]()
    /// The chat themes' emoji, which can be the wallpaper.
    private(set) var themeNames = [String]()
    /// The group's sticker set, which applies on its own, and whether it can be changed.
    private(set) var stickerSetId = TdInt64(0)
    private(set) var canSetStickerSet = false

    var draft = TelegramChatAppearanceDraft()

    var hasChanges: Bool { draft != original }

    /// Like Telegram's Apply Changes: the picked feature that needs the highest level, and that
    /// level, or nil when the chat's level allows them all.
    var missingLevel: (subject: TelegramBoostSubject, level: Int)? {
        var needs = [(subject: TelegramBoostSubject, level: Int)]()
        if isChannel {
            let level = nameColorOptions.first { $0.id == draft.nameColorId }?.channelLevel ?? 1
            needs.append((.nameColor, level))
            if draft.nameIconId != 0 {
                needs.append((.nameIcon, levels.nameIcon))
            }
        }
        if draft.profileColorId != -1 {
            let option = profileColorOptions.first { $0.id == draft.profileColorId }
            needs.append((.profileColor, isChannel ? levels.channelProfileColor : option?.groupLevel ?? 1))
        }
        if draft.profileIconId != 0 {
            needs.append((.profileIcon, levels.profileIcon))
        }
        if draft.emojiStatusId != 0 {
            needs.append((.emojiStatus, levels.emojiStatus))
        }
        if draft.emojiPackId != 0 {
            needs.append((.emojiPack, levels.emojiPack))
        }
        switch draft.wallpaper {
        case .none:
            break
        case .theme:
            needs.append((.wallpaper, levels.wallpaper))
        case .current, .photo:
            needs.append((.customWallpaper, levels.customWallpaper))
        }
        guard let highest = needs.max(by: { $0.level < $1.level }), highest.level > boostLevel else { return nil }
        return highest
    }

    /// The level a feature needs, to show on its row like Telegram, or nil when the chat has it.
    func missingLevel(_ level: Int) -> Int? {
        level > boostLevel ? level : nil
    }

    func load() async throws {
        let chat = try await service.getChat(chatId: chatId)
        guard case .chatTypeSupergroup(let type) = chat.type else { return }
        let group = try await service.getSupergroup(supergroupId: type.supergroupId)
        let info = try await service.getSupergroupFullInfo(supergroupId: type.supergroupId)
        let config = try? await service.getApplicationConfig()
        supergroupId = type.supergroupId
        isChannel = group.isChannel
        boostLevel = group.boostLevel
        levels = TelegramAppearanceLevels(isChannel: group.isChannel, config: config)
        stickerSetId = info.stickerSetId
        canSetStickerSet = info.canSetStickerSet
        original = TelegramChatAppearanceDraft(
            nameColorId: chat.accentColorId,
            nameIconId: chat.backgroundCustomEmojiId,
            profileColorId: chat.profileAccentColorId,
            profileIconId: chat.profileBackgroundCustomEmojiId,
            emojiStatusId: Self.customEmojiId(chat.emojiStatus),
            emojiPackId: info.customEmojiStickerSetId,
            wallpaper: Self.wallpaper(chat.background),
        )
        draft = original
        isLoaded = true
    }

    /// Like Telegram, after boosting from the boost screen the new level counts at once.
    func refreshBoostLevel() async {
        guard supergroupId != 0,
              let group = try? await service.getSupergroup(supergroupId: supergroupId) else { return }
        boostLevel = group.boostLevel
    }

    func receive(_ update: UpdateAccentColors?) {
        guard let update else { return }
        let listed = Dictionary(update.colors.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        nameColorOptions = update.availableAccentColorIds.compactMap { id in
            if let color = listed[id] {
                return Option(
                    id: id,
                    lightColors: color.lightThemeColors,
                    darkColors: color.darkThemeColors,
                    channelLevel: color.minChannelChatBoostLevel,
                    groupLevel: 0,
                )
            }
            guard let color = Self.builtInNameColors[id] else { return nil }
            return Option(id: id, lightColors: [color], darkColors: [color], channelLevel: 1, groupLevel: 0)
        }
    }

    func receive(_ update: UpdateProfileAccentColors?) {
        guard let update else { return }
        let listed = Dictionary(update.colors.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        profileColorOptions = update.availableAccentColorIds.compactMap { id in
            guard let color = listed[id] else { return nil }
            return Option(
                id: id,
                lightColors: color.lightThemeColors.paletteColors,
                darkColors: color.darkThemeColors.paletteColors,
                channelLevel: color.minChannelChatBoostLevel,
                groupLevel: color.minSupergroupChatBoostLevel,
            )
        }
    }

    func receive(_ themes: [EmojiChatTheme]) {
        themeNames = themes.map(\.name)
    }

    /// Like Telegram, a group's sticker set applies as soon as it's picked.
    func setStickerSet(_ id: TdInt64) async throws {
        _ = try await service.setSupergroupStickerSet(stickerSetId: id, supergroupId: supergroupId)
        stickerSetId = id
    }

    /// Sends what changed, each part once it's done so a failure keeps the rest to retry.
    func apply() async throws {
        isApplying = true
        defer { isApplying = false }
        if draft.nameColorId != original.nameColorId || draft.nameIconId != original.nameIconId {
            _ = try await service.setChatAccentColor(
                accentColorId: draft.nameColorId,
                backgroundCustomEmojiId: draft.nameIconId,
                chatId: chatId,
            )
            original.nameColorId = draft.nameColorId
            original.nameIconId = draft.nameIconId
        }
        if draft.profileColorId != original.profileColorId || draft.profileIconId != original.profileIconId {
            _ = try await service.setChatProfileAccentColor(
                chatId: chatId,
                profileAccentColorId: draft.profileColorId,
                profileBackgroundCustomEmojiId: draft.profileColorId == -1 ? TdInt64(0) : draft.profileIconId,
            )
            original.profileColorId = draft.profileColorId
            original.profileIconId = draft.profileIconId
        }
        if draft.emojiStatusId != original.emojiStatusId {
            let status = draft.emojiStatusId == 0
                ? nil
                : EmojiStatus(
                    expirationDate: 0,
                    type: .emojiStatusTypeCustomEmoji(EmojiStatusTypeCustomEmoji(customEmojiId: draft.emojiStatusId)),
                )
            _ = try await service.setChatEmojiStatus(chatId: chatId, emojiStatus: status)
            original.emojiStatusId = draft.emojiStatusId
        }
        if draft.emojiPackId != original.emojiPackId {
            _ = try await service.setSupergroupCustomEmojiStickerSet(
                customEmojiStickerSetId: draft.emojiPackId,
                supergroupId: supergroupId,
            )
            original.emojiPackId = draft.emojiPackId
        }
        if draft.wallpaper != original.wallpaper {
            try await applyWallpaper()
            original.wallpaper = draft.wallpaper
        }
    }

    func discard() {
        draft = original
    }

    /// Keeps a photo picked for the wallpaper until Apply Changes sends it.
    func pickWallpaperPhoto(_ data: Data) {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jpeg")
        guard (try? data.write(to: url)) != nil else { return }
        draft.wallpaper = .photo(url)
    }

    // MARK: Private

    private let service: any TelegramService
    private var original = TelegramChatAppearanceDraft()

    private static func customEmojiId(_ status: EmojiStatus?) -> TdInt64 {
        if case .emojiStatusTypeCustomEmoji(let value) = status?.type {
            value.customEmojiId
        } else {
            TdInt64(0)
        }
    }

    private static func wallpaper(_ background: ChatBackground?) -> TelegramCommunityWallpaper {
        guard let background else { return .none }
        if case .backgroundTypeChatTheme(let theme) = background.background.type {
            return .theme(theme.themeName)
        }
        return .current
    }

    private func applyWallpaper() async throws {
        switch draft.wallpaper {
        case .none:
            _ = try await service.deleteChatBackground(chatId: chatId, restorePrevious: false)
        case .theme(let name):
            _ = try await service.setChatBackground(
                background: nil,
                chatId: chatId,
                darkThemeDimming: 0,
                onlyForSelf: false,
                type: .backgroundTypeChatTheme(BackgroundTypeChatTheme(themeName: name)),
            )
        case .photo(let url):
            defer { try? FileManager.default.removeItem(at: url) }
            _ = try await service.setChatBackground(
                background: .inputBackgroundLocal(InputBackgroundLocal(
                    background: .inputFileLocal(InputFileLocal(path: url.path(percentEncoded: false))),
                )),
                chatId: chatId,
                darkThemeDimming: 0,
                onlyForSelf: false,
                type: .backgroundTypeWallpaper(BackgroundTypeWallpaper(isBlurred: false, isMoving: false)),
            )
        case .current:
            break
        }
    }
}
