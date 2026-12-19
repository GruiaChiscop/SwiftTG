// ChatInfoInviteLinkCreatorSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Who created an invite link, and when. Nil `onOpen` when it's you.
struct ChatInfoInviteLinkCreatorSection: View {
    let creator: User
    let link: ChatInviteLink
    let onOpen: (() -> Void)?

    var body: some View {
        Section {
            ChatInfoInviteLinkUserButton(action: onOpen) {
                ChatInfoInviteLinkUserRow(
                    user: creator,
                    detail: Foundation.Date(timeIntervalSince1970: TimeInterval(link.date))
                        .formatted(date: .long, time: .shortened),
                )
            }
        } header: {
            Text(.inviteLinkCreatedBy)
        }
    }
}
