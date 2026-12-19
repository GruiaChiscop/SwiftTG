// ChatInfoInviteLinkRow.swift

import SwiftUI
@preconcurrency import TDLibKit

/// An invite link in the Invite Links lists: its name or address, and its status. Like Telegram,
/// the status refreshes every second while the link counts down to its expiry.
struct ChatInfoInviteLinkRow: View {
    // MARK: Internal

    let link: ChatInviteLink

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(telegramInviteLinkTitle(link))
                .lineLimit(1)
            if telegramInviteLinkIsCountingDown(link) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    status(now: context.date)
                }
            } else {
                status(now: .now)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    // MARK: Private

    private func status(now: Foundation.Date) -> some View {
        Text(telegramInviteLinkStatus(link, now: now))
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
}
