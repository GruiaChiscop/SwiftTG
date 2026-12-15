// TelegramOwnershipTransfer.swift

import Foundation
@preconcurrency import TDLibKit

// MARK: - TelegramOwnershipTransferCheck

/// Why Telegram won't start an ownership transfer yet, as its Security Check explains.
enum TelegramOwnershipTransferCheck: Equatable {
    case ready
    /// 2-Step Verification is off.
    case passwordNeeded
    /// 2-Step Verification or this login is too recent.
    case tooSoon
}

/// Checks whether the user may hand a group or channel over now.
@MainActor func telegramOwnershipTransferCheck(service: any TelegramService) async throws
-> TelegramOwnershipTransferCheck {
    switch try await service.canTransferOwnership() {
    case .canTransferOwnershipResultOk: .ready
    case .canTransferOwnershipResultPasswordNeeded: .passwordNeeded
    case .canTransferOwnershipResultPasswordTooFresh, .canTransferOwnershipResultSessionTooFresh: .tooSoon
    }
}

/// Whether the 2-Step Verification password was wrong; Telegram asks for it again.
func telegramOwnershipTransferIsWrongPassword(_ error: Swift.Error) -> Bool {
    (error as? TDLibKit.Error)?.message == "PASSWORD_HASH_INVALID"
}

/// Telegram's text for a refused transfer: its own explanation, or that an error occurred.
func telegramOwnershipTransferErrorText(_ error: Swift.Error, isChannel: Bool) -> String {
    guard let error = error as? TDLibKit.Error else { return String(localized: .commonErrorTryLater) }
    if error.message.hasPrefix("FLOOD_WAIT") {
        return String(localized: .ownershipTransferFlood)
    }
    switch error.message {
    case "ADMINS_TOO_MUCH":
        return String(localized: isChannel
            ? .ownershipTransferChannelAdminsTooMuch
            : .ownershipTransferGroupAdminsTooMuch)
    case "CHANNELS_ADMIN_PUBLIC_TOO_MUCH":
        return String(localized: .ownershipTransferPublicTooMuch)
    case "CHANNELS_ADMIN_LOCATED_TOO_MUCH":
        return String(localized: .ownershipTransferLocatedTooMuch)
    case "USER_BLOCKED", "USER_PRIVACY_RESTRICTED":
        return String(localized: isChannel ? .ownershipTransferChannelPrivacy : .ownershipTransferGroupPrivacy)
    default:
        return String(localized: .commonErrorTryLater)
    }
}
