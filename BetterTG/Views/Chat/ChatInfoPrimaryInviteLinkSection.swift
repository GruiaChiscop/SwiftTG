// ChatInfoPrimaryInviteLinkSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The Invite Links screen's main link, with Copy, Share and Revoke.
struct ChatInfoPrimaryInviteLinkSection: View {
    let link: ChatInviteLink
    let isChannel: Bool
    /// Set when these are another admin's links.
    let adminName: String?
    /// Replaces the Invite Links screen's footer, as on the group or channel type screen.
    var footer: LocalizedStringResource?
    let onOpen: () -> Void
    let onCopy: () -> Void
    let onQRCode: () -> Void
    let onRevoke: () -> Void

    var body: some View {
        Section {
            Text(link.inviteLink)
                .textSelection(.enabled)
            Button(action: onOpen) {
                Text(telegramInviteLinkStatus(link))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            Button(.inviteLinkCopy, action: onCopy)
            ShareLink(item: link.inviteLink) {
                Text(.inviteLinkShare)
            }
            Button(.inviteLinkGetQRCode, action: onQRCode)
            Button(.inviteLinkRevoke, role: .destructive, action: onRevoke)
        } header: {
            Text(.inviteLinkPrimaryHeader)
        } footer: {
            if let footer {
                Text(footer)
            } else if let adminName {
                Text(.inviteLinkOtherAdminPrimaryFooter(adminName))
            } else {
                Text(isChannel ? .inviteLinkPrimaryChannelFooter : .inviteLinkPrimaryGroupFooter)
            }
        }
    }
}
