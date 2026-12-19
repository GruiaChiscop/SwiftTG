// TelegramJoinRequestsDismissals.swift

import Foundation

/// Remembers who was asking to join when the chat's Requests to Join bar was dismissed, so the
/// bar stays hidden while the same people are asking, like Telegram. Kept for each account, as
/// Telegram does.
enum TelegramJoinRequestsDismissals {
    // MARK: Internal

    static func isDismissed(chatId: Int64, userIds: [Int64]) -> Bool {
        guard let dismissed = dismissedUserIds[storageKey(chatId: chatId)] else { return false }
        // Like Telegram, the bar returns whenever the people asking differ from those dismissed.
        return Set(userIds) == Set(dismissed)
    }

    static func dismiss(chatId: Int64, userIds: [Int64]) {
        var all = dismissedUserIds
        all[storageKey(chatId: chatId)] = userIds
        dismissedUserIds = all
    }

    // MARK: Private

    private static let key = "TelegramJoinRequestsDismissals.dismissedUserIds"

    private static var dismissedUserIds: [String: [Int64]] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: [Int64]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    private static func storageKey(chatId: Int64) -> String {
        "\(TelegramAccountRegistry.load().activeAccountId.uuidString)/\(chatId)"
    }
}
