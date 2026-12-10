// TelegramJoinRequestsDismissals.swift

import Foundation

/// Remembers who was asking to join when the chat's Requests to Join bar was dismissed, so the
/// bar stays hidden until someone else asks, like Telegram.
enum TelegramJoinRequestsDismissals {
    // MARK: Internal

    static func isDismissed(chatId: Int64, userIds: [Int64]) -> Bool {
        guard let dismissed = dismissedUserIds[String(chatId)] else { return false }
        return Set(userIds).isSubset(of: Set(dismissed))
    }

    static func dismiss(chatId: Int64, userIds: [Int64]) {
        var all = dismissedUserIds
        all[String(chatId)] = userIds
        dismissedUserIds = all
    }

    // MARK: Private

    private static let key = "TelegramJoinRequestsDismissals.dismissedUserIds"

    private static var dismissedUserIds: [String: [Int64]] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: [Int64]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}
