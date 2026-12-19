// ChatInfoOtherAdminsInviteLinksSection.swift

import SwiftUI

/// The owner's list of other admins who have invite links; each opens that admin's links. Like
/// Telegram, the number of links shows only when there's more than one.
struct ChatInfoOtherAdminsInviteLinksSection: View {
    let admins: [TelegramInviteLinksStore.OtherAdmin]
    let onOpen: (TelegramInviteLinksStore.OtherAdmin) -> Void

    var body: some View {
        Section {
            ForEach(admins) { admin in
                Button {
                    onOpen(admin)
                } label: {
                    ChatInfoInviteLinkUserRow(
                        user: admin.user,
                        detail: nil,
                        trailing: admin.linkCount > 1 ? admin.linkCount.formatted() : nil,
                    )
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text(.inviteLinksOtherAdminsHeader)
        }
    }
}
