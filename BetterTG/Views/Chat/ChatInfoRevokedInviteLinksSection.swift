// ChatInfoRevokedInviteLinksSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The Invite Links screen's revoked links: each opens its screen and can be copied or deleted,
/// and the user's own can all be deleted at once, like Telegram.
struct ChatInfoRevokedInviteLinksSection: View {
    let links: [ChatInviteLink]
    let onOpen: (ChatInviteLink) -> Void
    let onCopy: (ChatInviteLink) -> Void
    let onDelete: (ChatInviteLink) -> Void
    /// Nil for another admin's links.
    let onDeleteAll: (() -> Void)?

    var body: some View {
        Section {
            if let onDeleteAll {
                Button(.inviteLinksDeleteAllRevoked, role: .destructive, action: onDeleteAll)
            }
            ForEach(links, id: \.inviteLink) { link in
                Button {
                    onOpen(link)
                } label: {
                    ChatInfoInviteLinkRow(link: link)
                }
                .buttonStyle(.plain)
                // Declared last to first; see `ChatInfoAdditionalInviteLinksSection`.
                .accessibilityActions {
                    Button(.inviteLinkDelete) { onDelete(link) }
                    Button(.inviteLinkCopy) { onCopy(link) }
                }
                .contextMenu {
                    Button(.inviteLinkCopy) { onCopy(link) }
                    Button(.inviteLinkDelete, role: .destructive) { onDelete(link) }
                }
            }
        } header: {
            Text(.inviteLinksRevokedHeader)
        }
    }
}
