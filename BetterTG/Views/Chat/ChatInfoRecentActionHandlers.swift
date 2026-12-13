// ChatInfoRecentActionHandlers.swift

import Foundation

/// What a Recent Actions entry can do, like the links and menu of Telegram's entries.
struct ChatInfoRecentActionHandlers {
    /// Whether Restrict and Ban show for a message's sender.
    let canBan: (TelegramChatEventEntry) -> Bool
    let openActor: (TelegramChatEventEntry) -> Void
    let openMember: (TelegramChatEventEntry) -> Void
    let openLink: (URL) -> Void
    let viewStickerSet: (Int64) -> Void
    let copy: (String) -> Void
    let restrict: (TelegramChatEventEntry) -> Void
    let ban: (TelegramChatEventEntry) -> Void
    let reportFalsePositive: (TelegramChatEventEntry) -> Void
}
