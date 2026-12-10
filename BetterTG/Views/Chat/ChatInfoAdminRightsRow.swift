// ChatInfoAdminRightsRow.swift

/// One row of the admin rights list: a single right, or the message or story rights gathered into
/// a disclosure group.
enum ChatInfoAdminRightsRow: Hashable {
    case right(TelegramAdminRight)
    case messages([TelegramAdminRight])
    case stories([TelegramAdminRight])

    // MARK: Internal

    var isMessages: Bool {
        if case .messages = self {
            return true
        }
        return false
    }

    var isStories: Bool {
        if case .stories = self {
            return true
        }
        return false
    }
}
