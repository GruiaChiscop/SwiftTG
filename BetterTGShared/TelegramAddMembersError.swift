// TelegramAddMembersError.swift

import Foundation
@preconcurrency import TDLibKit

// MARK: - TelegramAddMembersError

/// Raised when people couldn't be added to a group or channel, so the reason reaches the user.
enum TelegramAddMembersError: LocalizedError {
    /// Their privacy settings don't allow it.
    case privacy(count: Int)

    // MARK: Internal

    var errorDescription: String? {
        switch self {
        case .privacy(let count): String(localized: .addMembersPrivacyMessage(count))
        }
    }
}

// MARK: - TelegramAddMemberFailure

/// Why adding people failed, as Telegram's member list says it (`ChannelMembersController`'s
/// `AddChannelMemberError` alerts). A bot must be made an admin instead, so that case carries it.
enum TelegramAddMemberFailure: Equatable {
    case message(String)
    case botNeedsAdmin(TelegramChatInfoMember)
}

/// Telegram's alert for a failed add, from the server's error. A bot can only be offered as an
/// admin in a supergroup or channel; elsewhere Telegram shows its generic error.
func telegramAddMemberFailure(
    _ error: any Swift.Error,
    isChannel: Bool,
    isSupergroup: Bool,
    bot: TelegramChatInfoMember?,
) -> TelegramAddMemberFailure {
    let code = (error as? TDLibKit.Error)?.message ?? ""
    let message: LocalizedStringResource
    if code.contains("USER_CHANNELS_TOO_MUCH") || code.contains("CHANNELS_TOO_MUCH") {
        message = .addMemberErrorTheirChatsLimit
    } else if code.contains("USERS_TOO_MUCH") {
        message = .addMemberErrorTooMany
    } else if code.contains("USER_PRIVACY_RESTRICTED") {
        message = .addMemberErrorBlocked
    } else if code.contains("USER_NOT_MUTUAL_CONTACT") {
        message = isChannel ? .addMemberErrorLeftChannel : .addMemberErrorLeftGroup
    } else if code.contains("BOT_GROUPS_BLOCKED") {
        message = .addMemberErrorBotNoGroups
    } else if code.contains("BOTS_TOO_MUCH") {
        message = .addMemberErrorTooManyBots
    } else if code.contains("USER_KICKED") {
        message = .addMemberErrorRemoved
    } else if code.contains("USER_BOT"), isSupergroup {
        if let bot {
            return .botNeedsAdmin(bot)
        }
        message = .addMemberErrorBotAdmin
    } else {
        message = .commonErrorTryLater
    }
    return .message(String(localized: message))
}
