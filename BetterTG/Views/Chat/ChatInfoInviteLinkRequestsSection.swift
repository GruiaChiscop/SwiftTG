// ChatInfoInviteLinkRequestsSection.swift

import SwiftUI

/// The people asking to join through an invite link, as Telegram lists them on the link's
/// screen: each opens their profile, except your own; approving is on the Member Requests
/// screen.
struct ChatInfoInviteLinkRequestsSection: View {
    let store: TelegramJoinRequestsStore
    let currentUserId: Int64?
    let onOpen: (Int64) -> Void

    var body: some View {
        Section {
            ForEach(store.requests) { request in
                ChatInfoInviteLinkUserButton(action: request.id == currentUserId ? nil : { onOpen(request.id) }) {
                    ChatInfoInviteLinkUserRow(
                        user: request.user,
                        detail: request.date.formatted(date: .long, time: .shortened),
                    )
                }
            }
            if store.hasMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .task { try? await store.loadMore() }
            }
        } header: {
            Text(.inviteLinkPeopleRequested(store.totalCount))
        }
    }
}
