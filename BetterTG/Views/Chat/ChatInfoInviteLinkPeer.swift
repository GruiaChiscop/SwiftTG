// ChatInfoInviteLinkPeer.swift

@preconcurrency import TDLibKit

/// Someone who couldn't be added to a group or channel, for Telegram's invite-link screen
/// (`TelegramForbiddenInvitePeer`).
struct ChatInfoInviteLinkPeer: Identifiable {
    let user: User
    let failure: FailedToAddMember

    var id: Int64 { user.id }
}
