// ChatInfoInviteLinkCreatorSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Who created an invite link, and when.
struct ChatInfoInviteLinkCreatorSection: View {
    let creator: User
    let link: ChatInviteLink

    var body: some View {
        Section {
            ChatInfoInviteLinkUserRow(
                user: creator,
                detail: Foundation.Date(timeIntervalSince1970: TimeInterval(link.date))
                    .formatted(date: .abbreviated, time: .shortened),
            )
        } header: {
            Text(.inviteLinkCreatedBy)
        }
    }
}
