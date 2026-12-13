// ChatInfoInviteLinkSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The top of an invite link's screen, like Telegram's: the link and its status, then Copy and
/// Share, or Reactivate Link once it's expired or full. A revoked link only offers Copy and
/// Delete; a working one Get QR Code and Revoke.
struct ChatInfoInviteLinkSection: View {
    let link: ChatInviteLink
    let onCopy: () -> Void
    let onQRCode: () -> Void
    let onReactivate: () -> Void
    let onRevoke: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let isActive = telegramInviteLinkIsActive(link)
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(link.inviteLink)
                    .textSelection(.enabled)
                Text(telegramInviteLinkStatus(link))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Button(.inviteLinkCopy, action: onCopy)
            if link.isRevoked {
                Button(.inviteLinkDelete, role: .destructive, action: onDelete)
            } else {
                if isActive {
                    ShareLink(item: link.inviteLink) {
                        Text(.inviteLinkShare)
                    }
                    Button(.inviteLinkGetQRCode, action: onQRCode)
                } else {
                    Button(.inviteLinkReactivate, action: onReactivate)
                }
                Button(.inviteLinkRevoke, role: .destructive, action: onRevoke)
            }
        } header: {
            Text(verbatim: telegramInviteLinkTitle(link))
        }
    }
}
