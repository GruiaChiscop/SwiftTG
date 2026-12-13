// TelegramChatEventEntry.swift

import Foundation

/// One action on the Recent Actions screen, already put into words, with what it mentions so the
/// screen can open it, like the links in Telegram's entries.
struct TelegramChatEventEntry: Identifiable, Equatable, Sendable {
    let id: Int64
    let date: Date
    /// Who did what, such as "Anna pinned message:".
    var summary = ""
    /// The message, description or link it's about.
    var detail: String?
    /// What it was before, such as the original message.
    var previous: String?
    /// Who acted: a user, or a chat such as the channel itself.
    var actorUserId: Int64?
    var actorChatId: Int64?
    var actorName = ""
    /// Someone the action was about, such as a promoted member.
    var memberUserId: Int64?
    var memberName: String?
    /// A link it mentions, such as an invite link.
    var url: URL?
    /// A sticker set or emoji pack it mentions.
    var stickerSetId: Int64?
    /// The message it's about, for Copy, Restrict and Ban.
    var messageId: Int64?
    var messageText: String?
    var messageSenderUserId: Int64?
    var messageSenderName: String?
    var isDeletion = false
    /// Deleted by Telegram's anti-spam, which admins can report as a mistake.
    var isAntiSpam = false
}
