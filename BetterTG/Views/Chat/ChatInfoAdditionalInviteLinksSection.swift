// ChatInfoAdditionalInviteLinksSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The Invite Links screen's additional links: Create a New Link, then each link with Telegram's
/// menu: Copy, then Share and Get QR Code while people can still join, Edit for links that
/// aren't permanent, and Revoke.
struct ChatInfoAdditionalInviteLinksSection: View {
    let links: [ChatInviteLink]
    /// Nil for another admin's links, which only they can add to.
    let onCreate: (() -> Void)?
    /// False for a bot's links, which Telegram doesn't let others change.
    let canEdit: Bool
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
                let isActive = telegramInviteLinkIsActive(link)
                let canEditLink = canEdit && !link.isPrimary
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
                    if canEdit {
                        Button(.inviteLinkRevoke) { onRevoke(link) }
                    }
                    if canEditLink {
                        Button(.inviteLinkEdit) { onEdit(link) }
                    }
                    if isActive {
                        Button(.inviteLinkGetQRCode) { onQRCode(link) }
                    }
                    Button(.inviteLinkCopy) { onCopy(link) }
                }
                .contextMenu {
                    Button(.inviteLinkCopy) { onCopy(link) }
                    if isActive {
                        ShareLink(item: link.inviteLink) { Text(.inviteLinkShare) }
                        Button(.inviteLinkGetQRCode) { onQRCode(link) }
                    }
                    if canEditLink {
                        Button(.inviteLinkEdit) { onEdit(link) }
                    }
                    if canEdit {
                        Button(.inviteLinkRevoke, role: .destructive) { onRevoke(link) }
                    }
                }
            }
        } header: {
            Text(.inviteLinksAdditionalHeader)
        } footer: {
            if onCreate != nil {
                Text(.inviteLinksAdditionalFooter)
            }
        }
    }
}
