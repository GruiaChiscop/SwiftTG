// ChatInfoInviteLinkMembersSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The people who joined through an invite link, with how many places are left in the header
/// when it has a limit, like Telegram. Hidden while nobody has joined.
struct ChatInfoInviteLinkMembersSection: View {
    let link: ChatInviteLink
    let store: TelegramInviteLinkMembersStore
    let onOpen: (Int64) -> Void

    var body: some View {
        if !store.members.isEmpty {
            Section {
                ForEach(store.members) { member in
                    Button {
                        onOpen(member.id)
                    } label: {
                        ChatInfoInviteLinkMemberRow(member: member)
                    }
                    .buttonStyle(.plain)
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
