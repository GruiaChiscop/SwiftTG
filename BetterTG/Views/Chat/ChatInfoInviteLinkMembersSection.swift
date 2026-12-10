// ChatInfoInviteLinkMembersSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The people who joined through an invite link, with how many places are left when it has a
/// limit.
struct ChatInfoInviteLinkMembersSection: View {
    let link: ChatInviteLink
    let store: TelegramInviteLinkMembersStore

    var body: some View {
        Section {
            if store.members.isEmpty {
                Text(.inviteLinkNoOneJoined)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.members) { member in
                    ChatInfoInviteLinkMemberRow(member: member)
                }
            }
        } header: {
            Text(.inviteLinkPeopleJoined(store.totalCount))
        } footer: {
            if link.memberLimit > 0 {
                Text(.inviteLinkPeopleRemaining(max(0, link.memberLimit - store.totalCount)))
            }
        }
    }
}
