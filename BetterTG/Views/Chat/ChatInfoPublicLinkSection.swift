// ChatInfoPublicLinkSection.swift

import SwiftUI

/// A public group's or channel's t.me link, which Telegram shows in place of the main private
/// link, with Copy and Share.
struct ChatInfoPublicLinkSection: View {
    let username: String
    let isChannel: Bool
    let onCopy: () -> Void
    let onShare: () -> Void
    let onQRCode: () -> Void

    var body: some View {
        let link = telegramPublicLink(username: username)
        Section {
            // Like Telegram, tapping the address copies it.
            Button(action: onCopy) {
                Text(verbatim: link.replacing("https://", with: ""))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            Button(.inviteLinkCopy, action: onCopy)
            Button(.inviteLinkShare, action: onShare)
            Button(.inviteLinkGetQRCode, action: onQRCode)
        } header: {
            Text(.inviteLinkPublicHeader)
        } footer: {
            Text(isChannel ? .inviteLinkPrimaryChannelFooter : .inviteLinkPrimaryGroupFooter)
        }
    }
}
