// TelegramAddMembersError.swift

import Foundation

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
