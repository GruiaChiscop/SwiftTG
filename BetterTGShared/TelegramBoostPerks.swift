// TelegramBoostPerks.swift

import Foundation
@preconcurrency import TDLibKit

/// What a boost level unlocks, in Telegram's order, as its boost screen lists it.
func telegramBoostPerks(_ features: ChatBoostLevelFeatures, isChannel: Bool) -> [String] {
    var perks = [String]()
    if isChannel, features.canDisableSponsoredMessages {
        perks.append(String(localized: .boostPerkNoAds))
    }
    if features.canSetCustomBackground {
        perks.append(String(localized: isChannel ? .boostPerkCustomChannelBackground : .boostPerkCustomGroupBackground))
    }
    if features.chatThemeBackgroundCount > 0 {
        let count = features.chatThemeBackgroundCount
        perks.append(String(localized: isChannel
                ? .boostPerkChannelBackgrounds(count)
                : .boostPerkGroupBackgrounds(count)))
    }
    if features.canSetEmojiStatus {
        perks.append(String(localized: .boostPerkEmojiStatuses))
    }
    if isChannel {
        if features.canSetBackgroundCustomEmoji {
            perks.append(String(localized: .boostPerkLinkLogo))
        }
        if features.accentColorCount > 0 {
            perks.append(String(localized: .boostPerkLinkStyles(features.accentColorCount)))
        }
    } else if features.canRecognizeSpeech {
        perks.append(String(localized: .boostPerkVoiceToText))
    }
    if features.canSetProfileBackgroundCustomEmoji {
        perks.append(String(localized: isChannel ? .boostPerkChannelCoverLogo : .boostPerkGroupCoverLogo))
    }
    if !isChannel, features.canSetCustomEmojiStickerSet {
        perks.append(String(localized: .boostPerkEmojiPack))
    }
    if features.profileAccentColorCount > 0 {
        let count = features.profileAccentColorCount
        perks.append(String(localized: isChannel
                ? .boostPerkChannelCoverColours(count)
                : .boostPerkGroupCoverColours(count)))
    }
    if isChannel {
        if features.titleColorCount > 0 {
            perks.append(String(localized: .boostPerkNameColours(features.titleColorCount)))
        }
        if features.customEmojiReactionCount > 0 {
            perks.append(String(localized: .boostPerkCustomReactions(features.customEmojiReactionCount)))
        }
    }
    if features.storyPerDayCount > 0 {
        perks.append(String(localized: .boostPerkStories(features.storyPerDayCount)))
    }
    if isChannel, features.canEnableAutomaticTranslation {
        perks.append(String(localized: .boostPerkAutoTranslate))
    }
    return perks
}
