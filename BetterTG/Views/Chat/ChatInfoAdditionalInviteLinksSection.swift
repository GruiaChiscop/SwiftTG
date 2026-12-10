// ChatInfoAdditionalInviteLinksSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The Invite Links screen's additional links: Create a New Link, then each link with Copy,
/// Share, Edit and Revoke.
struct ChatInfoAdditionalInviteLinksSection: View {
    let links: [ChatInviteLink]
    /// Nil for another admin's links, which only they can add to.
    let onCreate: (() -> Void)?
    let onOpen: (ChatInviteLink) -> Void
    let onEdit: (ChatInviteLink) -> Void
    let onCopy: (ChatInviteLink) -> Void
    let onQRCode: (ChatInviteLink) -> Void
    let onRevoke: (ChatInviteLink) -> Void

    var body: some View {
        Section {
            if let onCreate {
                Button(.inviteLinksCreate, systemImage: "plus", action: onCreate)
            }
            ForEach(links, id: \.inviteLink) { link in
                Button {
                    onOpen(link)
                } label: {
                    ChatInfoInviteLinkRow(link: link)
                }
                .buttonStyle(.plain)
                // SwiftUI presents accessibility actions in reverse declaration order, so declare
                // them from last to first. Share needs the share sheet, so it's only in the
                // context menu.
                .accessibilityActions {
                    Button(.inviteLinkRevoke) { onRevoke(link) }
                    Button(.inviteLinkEdit) { onEdit(link) }
                    Button(.inviteLinkGetQRCode) { onQRCode(link) }
                    Button(.inviteLinkCopy) { onCopy(link) }
                }
                .contextMenu {
                    Button(.inviteLinkCopy) { onCopy(link) }
                    ShareLink(item: link.inviteLink) { Text(.inviteLinkShare) }
                    Button(.inviteLinkGetQRCode) { onQRCode(link) }
                    Button(.inviteLinkEdit) { onEdit(link) }
                    Button(.inviteLinkRevoke, role: .destructive) { onRevoke(link) }
                }
            }
        } header: {
            Text(.inviteLinksAdditionalHeader)
        } footer: {
            Text(.inviteLinksAdditionalFooter)
        }
    }
}
