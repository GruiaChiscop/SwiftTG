// ChatInfoSharedInviteLink.swift

/// An invite link being shared into chats, for presenting the share sheet.
struct ChatInfoSharedInviteLink: Identifiable {
    let link: String

    var id: String { link }
}
