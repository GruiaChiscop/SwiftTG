// ChatInfoInviteLinkRequestsSection.swift

import SwiftUI

/// The people asking to join through an invite link, with Add and Dismiss.
struct ChatInfoInviteLinkRequestsSection: View {
    let store: TelegramJoinRequestsStore
    let isChannel: Bool
    let onOpen: (Int64) -> Void
    let onProcess: (TelegramJoinRequestsStore.Request, Bool) -> Void

    var body: some View {
        Section {
            ForEach(store.requests) { request in
                ChatInfoJoinRequestRow(
                    request: request,
                    isChannel: isChannel,
                    onOpen: { onOpen(request.id) },
                    onApprove: { onProcess(request, true) },
                    onDismiss: { onProcess(request, false) },
                )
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
