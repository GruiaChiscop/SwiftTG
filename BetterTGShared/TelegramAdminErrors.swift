// TelegramAdminErrors.swift

import Foundation
@preconcurrency import TDLibKit

// MARK: - TelegramAdminPrivacyError

/// Raised when someone who isn't in the chat can't be made an admin because their privacy settings
/// don't allow adding them. Telegram offers to send them the invite link instead.
struct TelegramAdminPrivacyError: Swift.Error {
    let failure: FailedToAddMember
}

/// Telegram's text for a refused promotion or change of rights (`channelAdminController`).
func telegramAdminErrorText(_ error: any Swift.Error, isChannel: Bool, name: String) -> String {
    let code = (error as? TDLibKit.Error)?.message ?? ""
    let message: LocalizedStringResource =
        if code.contains("ADMINS_TOO_MUCH") {
            isChannel ? .adminErrorTooManyChannel : .adminErrorTooManyGroup
        } else if code.contains("CHANNELS_TOO_MUCH") {
            .addMemberErrorTheirChatsLimit
        } else if code.contains("USER_PRIVACY_RESTRICTED") {
            isChannel ? .adminErrorPrivacyChannel(name, name) : .adminErrorPrivacyGroup(name, name)
        } else if code.contains("USER_NOT_MUTUAL_CONTACT") {
            isChannel ? .addMemberErrorLeftChannel : .addMemberErrorLeftGroup
        } else if code.contains("USER_KICKED") {
            .adminErrorRemoved
        } else {
            .commonErrorTryLater
        }
    return String(localized: message)
}
