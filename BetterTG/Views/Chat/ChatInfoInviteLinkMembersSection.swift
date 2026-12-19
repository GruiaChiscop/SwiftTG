// ChatInfoInviteLinkMembersSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The people who joined through an invite link, with how many places are left in the header
/// when it has a limit, like Telegram. Hidden while nobody has joined. Your own row doesn't open.
struct ChatInfoInviteLinkMembersSection: View {
    let link: ChatInviteLink
    let store: TelegramInviteLinkMembersStore
    let currentUserId: Int64?
    let onOpen: (Int64) -> Void

    var body: some View {
        if !store.members.isEmpty {
            Section {
                ForEach(store.members) { member in
                    ChatInfoInviteLinkUserButton(action: member.id == currentUserId ? nil : { onOpen(member.id) }) {
                        ChatInfoInviteLinkMemberRow(member: member)
                    }
                }
                if store.hasMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .task { try? await store.loadMore() }
                }
            } header: {
                HStack {
                    Text(.inviteLinkPeopleJoined(store.totalCount))
                    if link.memberLimit > 0 {
                        Spacer()
                        Text(.inviteLinkPeopleRemaining(max(0, link.memberLimit - store.totalCount)))
                    }
                }
            }
        }
    }
}
