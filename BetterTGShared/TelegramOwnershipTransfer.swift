// TelegramOwnershipTransfer.swift

import Foundation
@preconcurrency import TDLibKit

/// Why Telegram won't start an ownership transfer yet, as its Security Check explains.
enum TelegramOwnershipTransferCheck: Equatable {
    case ready
    /// 2-Step Verification is off.
    case passwordNeeded
    /// 2-Step Verification or this login is too recent.
    case tooSoon
}

/// Checks whether the user may hand a group or channel over now.
@MainActor func telegramOwnershipTransferCheck(service: any TelegramService) async throws -> TelegramOwnershipTransferCheck {
    switch try await service.canTransferOwnership() {
    case .canTransferOwnershipResultOk: .ready
    case .canTransferOwnershipResultPasswordNeeded: .passwordNeeded
    case .canTransferOwnershipResultPasswordTooFresh, .canTransferOwnershipResultSessionTooFresh: .tooSoon
    }
}

/// Telegram's explanation for a refused transfer, or nil to show the server's own message.
func telegramOwnershipTransferErrorText(_ error: Swift.Error, isChannel: Bool) -> String? {
    guard let error = error as? TDLibKit.Error else { return nil }
    switch error.message {
    case "ADMINS_TOO_MUCH":
        return String(localized: isChannel ? .ownershipTransferChannelAdminsTooMuch : .ownershipTransferGroupAdminsTooMuch)
    case "CHANNELS_ADMIN_PUBLIC_TOO_MUCH":
        return String(localized: .ownershipTransferPublicTooMuch)
    case "USER_PRIVACY_RESTRICTED", "USER_BLOCKED":
        return String(localized: isChannel ? .ownershipTransferChannelPrivacy : .ownershipTransferGroupPrivacy)
    default:
        return nil
    }
}
