// ChatInfoInviteLinkSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The top of an invite link's screen: the link, its status, and Copy, Share and Revoke.
struct ChatInfoInviteLinkSection: View {
    let link: ChatInviteLink
    let onCopy: () -> Void
    let onQRCode: () -> Void
    let onRevoke: () -> Void

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(link.inviteLink)
                    .textSelection(.enabled)
                Text(telegramInviteLinkStatus(link))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Button(.inviteLinkCopy, action: onCopy)
            ShareLink(item: link.inviteLink) {
                Text(.inviteLinkShare)
            }
            Button(.inviteLinkGetQRCode, action: onQRCode)
            Button(.inviteLinkRevoke, role: .destructive, action: onRevoke)
        } header: {
            Text(verbatim: telegramInviteLinkTitle(link))
        }
    }
}
