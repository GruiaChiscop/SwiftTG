// ChatInfoPrimaryInviteLinkSection.swift

import SwiftUI
@preconcurrency import TDLibKit

/// The Invite Links screen's main link, with Copy, Share and Revoke. Like Telegram, tapping the
/// address copies it, and the status opens the link only once someone has joined.
struct ChatInfoPrimaryInviteLinkSection: View {
    let link: ChatInviteLink
    let isChannel: Bool
    /// Set when these are another admin's links, with the chat's name for the footer.
    let adminName: String?
    var chatTitle = ""
    /// False for a bot's link, which Telegram doesn't let others revoke.
    var canRevoke = true
    /// Replaces the Invite Links screen's footer, as on the group or channel type screen.
    var footer: LocalizedStringResource?
    let onOpen: () -> Void
    let onCopy: () -> Void
    let onShare: () -> Void
    let onQRCode: () -> Void
    let onRevoke: () -> Void

    var body: some View {
        Section {
            Button(action: onCopy) {
                Text(verbatim: link.inviteLink.replacing("https://", with: ""))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            if link.memberCount > 0 {
                Button(action: onOpen) {
                    Text(telegramInviteLinkStatus(link))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
            } else {
                Text(telegramInviteLinkStatus(link))
            }
            Button(.inviteLinkCopy, action: onCopy)
            Button(.inviteLinkShare, action: onShare)
            Button(.inviteLinkGetQRCode, action: onQRCode)
            if canRevoke {
                Button(.inviteLinkRevoke, role: .destructive, action: onRevoke)
            }
        } header: {
            Text(.inviteLinkPrimaryHeader)
        } footer: {
            if let footer {
                Text(footer)
            } else if let adminName {
                Text(.inviteLinkOtherAdminPrimaryFooter(adminName, chatTitle))
            } else {
                Text(isChannel ? .inviteLinkPrimaryChannelFooter : .inviteLinkPrimaryGroupFooter)
            }
        }
    }
}
