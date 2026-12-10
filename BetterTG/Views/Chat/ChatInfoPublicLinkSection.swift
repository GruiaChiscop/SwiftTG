// ChatInfoPublicLinkSection.swift

import SwiftUI

/// A public group's or channel's t.me link, which Telegram shows in place of the main private
/// link, with Copy and Share.
struct ChatInfoPublicLinkSection: View {
    let username: String
    let isChannel: Bool
    let onCopy: () -> Void
    let onQRCode: () -> Void

    var body: some View {
        let link = telegramPublicLink(username: username)
        Section {
            Text(verbatim: link)
                .textSelection(.enabled)
            Button(.inviteLinkCopy, action: onCopy)
            ShareLink(item: link) {
                Text(.inviteLinkShare)
            }
            Button(.inviteLinkGetQRCode, action: onQRCode)
        } header: {
            Text(.inviteLinkPublicHeader)
        } footer: {
            Text(isChannel ? .inviteLinkPrimaryChannelFooter : .inviteLinkPrimaryGroupFooter)
        }
    }
}
