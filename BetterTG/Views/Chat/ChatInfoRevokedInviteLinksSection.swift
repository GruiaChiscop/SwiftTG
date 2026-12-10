// ChatInfoRevokedInviteLinksSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The Invite Links screen's revoked links, each one deletable, with Delete All Revoked Links.
struct ChatInfoRevokedInviteLinksSection: View {
    let links: [ChatInviteLink]
    let onDelete: (ChatInviteLink) -> Void
    let onDeleteAll: () -> Void

    var body: some View {
        Section {
            Button(.inviteLinksDeleteAllRevoked, role: .destructive, action: onDeleteAll)
            ForEach(links, id: \.inviteLink) { link in
                ChatInfoInviteLinkRow(link: link)
                    .accessibilityElement(children: .combine)
                    .accessibilityActions {
                        Button(.inviteLinkDelete) { onDelete(link) }
                    }
                    .contextMenu {
                        Button(.inviteLinkDelete, role: .destructive) { onDelete(link) }
                    }
            }
        } header: {
            Text(.inviteLinksRevokedHeader)
        }
    }
}
