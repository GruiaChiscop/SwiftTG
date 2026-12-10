// ChatInfoOtherAdminsInviteLinksSection.swift

import SwiftUI

/// The owner's list of other admins who have invite links; each opens that admin's links.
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
                        detail: String(localized: .inviteLinksAdminLinkCount(admin.linkCount)),
                    )
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text(.inviteLinksOtherAdminsHeader)
        }
    }
}
