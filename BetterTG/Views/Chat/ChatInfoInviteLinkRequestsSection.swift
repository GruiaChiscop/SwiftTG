// ChatInfoInviteLinkRequestsSection.swift

import SwiftUI

/// The people asking to join through an invite link, as Telegram lists them on the link's
/// screen: each opens their profile; approving is on the Member Requests screen.
struct ChatInfoInviteLinkRequestsSection: View {
    let store: TelegramJoinRequestsStore
    let onOpen: (Int64) -> Void

    var body: some View {
        Section {
            ForEach(store.requests) { request in
                Button {
                    onOpen(request.id)
                } label: {
                    ChatInfoInviteLinkUserRow(
                        user: request.user,
                        detail: request.date.formatted(date: .long, time: .shortened),
                    )
                }
                .buttonStyle(.plain)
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
