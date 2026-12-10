// ChatInfoInviteLinkEditing.swift

@preconcurrency import TDLibKit

/// Which invite link the edit sheet works on: a new one, or an existing one.
enum ChatInfoInviteLinkEditing: Identifiable {
    case new
    case existing(ChatInviteLink)

    // MARK: Internal

    var id: String {
        switch self {
        case .new: ""
        case .existing(let link): link.inviteLink
        }
    }

    var link: ChatInviteLink? {
        if case .existing(let link) = self {
            return link
        }
        return nil
    }
}
