// TelegramBoostSubject.swift

import Foundation

/// What a group or channel's admin tried to use before reaching its boost level, which Telegram's
/// boost screen names in its title and text.
enum TelegramBoostSubject: Equatable {
    case autoTranslate
    case nameColor
    case nameIcon
    case profileColor
    case profileIcon
    case emojiStatus
    case wallpaper
    case customWallpaper
    case emojiPack

    // MARK: Internal

    /// Telegram's title for the subject.
    var title: String {
        switch self {
        case .autoTranslate: String(localized: .boostSubjectAutoTranslate)
        case .nameColor: String(localized: .boostSubjectNameColour)
        case .nameIcon: String(localized: .boostSubjectNameIcon)
        case .profileColor: String(localized: .boostSubjectProfileColour)
        case .profileIcon: String(localized: .boostSubjectProfileIcon)
        case .emojiStatus: String(localized: .boostSubjectEmojiStatus)
        case .wallpaper: String(localized: .boostSubjectWallpaper)
        case .customWallpaper: String(localized: .boostSubjectCustomWallpaper)
        case .emojiPack: String(localized: .boostSubjectEmojiPack)
        }
    }

    /// Telegram's sentence about the level the subject needs.
    func text(level: Int, isChannel: Bool) -> String {
        switch self {
        case .autoTranslate:
            String(localized: .autoTranslateLevelRequired(level))
        case .nameColor:
            String(localized: .appearanceChannelNameLevel(level))
        case .nameIcon:
            String(localized: .appearanceChannelNameIconLevel(level))
        case .profileColor:
            String(localized: isChannel ? .appearanceChannelProfileLevel(level) : .appearanceGroupProfileLevel(level))
        case .profileIcon:
            String(localized: isChannel
                ? .appearanceChannelProfileIconLevel(level)
                : .appearanceGroupProfileIconLevel(level))
        case .emojiStatus:
            String(localized: isChannel
                ? .appearanceChannelEmojiStatusLevel(level)
                : .appearanceGroupEmojiStatusLevel(level))
        case .wallpaper:
            String(localized: isChannel
                ? .appearanceChannelWallpaperLevel(level)
                : .appearanceGroupWallpaperLevel(level))
        case .customWallpaper:
            String(localized: isChannel
                ? .appearanceChannelCustomWallpaperLevel(level)
                : .appearanceGroupCustomWallpaperLevel(level))
        case .emojiPack:
            String(localized: .appearanceGroupEmojiPackLevel(level))
        }
    }
}
