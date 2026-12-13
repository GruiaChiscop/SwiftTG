// TelegramChatAppearanceDraft.swift

import Foundation
@preconcurrency import TDLibKit

/// Everything the Appearance screen changes, applied together with Apply Changes. Custom emoji
/// ids and sticker set ids are 0 for none; a profile colour of -1 is none.
struct TelegramChatAppearanceDraft: Equatable {
    var nameColorId = 0
    var nameIconId = TdInt64(0)
    var profileColorId = -1
    var profileIconId = TdInt64(0)
    var emojiStatusId = TdInt64(0)
    var emojiPackId = TdInt64(0)
    var wallpaper = TelegramCommunityWallpaper.none
}
