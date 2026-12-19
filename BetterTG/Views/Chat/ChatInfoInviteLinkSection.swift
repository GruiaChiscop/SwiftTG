// ChatInfoInviteLinkSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The top of an invite link's screen, like Telegram's: the link and its status, then Copy and
/// Share, or Reactivate Link once it's expired or full. A revoked link only offers Copy and
/// Delete; a working one Get QR Code and Revoke, unless a bot made it.
struct ChatInfoInviteLinkSection: View {
    let link: ChatInviteLink
    /// The time the status is worked out for, so it can count down.
    let now: Foundation.Date
    let canRevoke: Bool
    let onCopy: () -> Void
    let onShare: () -> Void
    let onQRCode: () -> Void
    let onReactivate: () -> Void
    let onRevoke: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let isActive = telegramInviteLinkIsActive(link, now: now)
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(link.inviteLink)
                    .textSelection(.enabled)
                Text(telegramInviteLinkStatus(link, now: now))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Button(.inviteLinkCopy, action: onCopy)
            if link.isRevoked {
                Button(.inviteLinkDelete, role: .destructive, action: onDelete)
            } else {
                if isActive {
                    Button(.inviteLinkShare, action: onShare)
                    Button(.inviteLinkGetQRCode, action: onQRCode)
                } else {
                    Button(.inviteLinkReactivate, action: onReactivate)
                }
                if canRevoke {
                    Button(.inviteLinkRevoke, role: .destructive, action: onRevoke)
                }
            }
        } header: {
            Text(verbatim: telegramInviteLinkTitle(link))
        }
    }
}
