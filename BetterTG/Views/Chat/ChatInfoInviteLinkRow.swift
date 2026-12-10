// ChatInfoInviteLinkRow.swift

import SwiftUI
@preconcurrency import TDLibKit

/// An invite link in the Invite Links lists: its name or address, and its status.
struct ChatInfoInviteLinkRow: View {
    let link: ChatInviteLink

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(telegramInviteLinkTitle(link))
                .lineLimit(1)
            Text(telegramInviteLinkStatus(link))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}
