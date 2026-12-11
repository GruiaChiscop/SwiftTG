// ChatInfoInviteLinkCreatorSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Who created an invite link, and when.
struct ChatInfoInviteLinkCreatorSection: View {
    let creator: User
    let link: ChatInviteLink
    let onOpen: () -> Void

    var body: some View {
        Section {
            Button(action: onOpen) {
                ChatInfoInviteLinkUserRow(
                    user: creator,
                    detail: Foundation.Date(timeIntervalSince1970: TimeInterval(link.date))
                        .formatted(date: .abbreviated, time: .shortened),
                )
            }
            .buttonStyle(.plain)
        } header: {
            Text(.inviteLinkCreatedBy)
        }
    }
}
