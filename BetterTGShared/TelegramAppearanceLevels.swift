// TelegramAppearanceLevels.swift

import Foundation
@preconcurrency import TDLibKit

/// The boost levels a group or channel needs for each Appearance feature, from Telegram's app
/// config, with Telegram's defaults when it doesn't say.
struct TelegramAppearanceLevels: Equatable {
    // MARK: Lifecycle

    init(isChannel: Bool, config: JsonValue?) {
        var values = [String: Int]()
        if case .jsonValueObject(let object) = config {
            for member in object.members {
                if case .jsonValueNumber(let number) = member.value {
                    values[member.key] = Int(number.value)
                }
            }
        }
        func level(_ channelKey: String, _ channelDefault: Int, _ groupKey: String, _ groupDefault: Int) -> Int {
            isChannel ? values[channelKey] ?? channelDefault : values[groupKey] ?? groupDefault
        }
        self.nameIcon = values["channel_bg_icon_level_min"] ?? 4
        self.channelProfileColor = values["channel_profile_color_level_min"] ?? 5
        self.profileIcon = level("channel_profile_bg_icon_level_min", 7, "group_profile_bg_icon_level_min", 7)
        self.emojiStatus = level("channel_emoji_status_level_min", 8, "group_emoji_status_level_min", 8)
        self.wallpaper = level("channel_wallpaper_level_min", 9, "group_wallpaper_level_min", 9)
        self.customWallpaper = level("channel_custom_wallpaper_level_min", 10, "group_custom_wallpaper_level_min", 9)
        self.emojiPack = values["group_emoji_stickers_level_min"] ?? 9
    }

    // MARK: Internal

    let nameIcon: Int
    let channelProfileColor: Int
    let profileIcon: Int
    let emojiStatus: Int
    let wallpaper: Int
    let customWallpaper: Int
    let emojiPack: Int
}
