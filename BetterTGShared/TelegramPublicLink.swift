// TelegramPublicLink.swift

import TDLibKit

/// One of a group or channel's public links, as Telegram's Links Order list shows them: the
/// editable username, or a collectible one bought on Fragment.
struct TelegramPublicLink: Identifiable, Equatable {
    let username: String
    let isActive: Bool
    let isEditable: Bool

    var id: String { username }

    /// Like Telegram: the active links in their order, then the inactive ones.
    static func links(_ usernames: Usernames?) -> [TelegramPublicLink] {
        guard let usernames else { return [] }
        let active = usernames.activeUsernames.map {
            TelegramPublicLink(username: $0, isActive: true, isEditable: $0 == usernames.editableUsername)
        }
        let inactive = usernames.disabledUsernames.map {
            TelegramPublicLink(username: $0, isActive: false, isEditable: $0 == usernames.editableUsername)
        }
        return active + inactive
    }
}
