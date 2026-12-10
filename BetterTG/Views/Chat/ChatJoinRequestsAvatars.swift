// ChatJoinRequestsAvatars.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Overlapping photos of the people asking to join, like Telegram's Requests to Join bar.
/// Hidden from VoiceOver: the bar's text already says how many are asking.
struct ChatJoinRequestsAvatars: View {
    // MARK: Internal

    let users: [User]

    var body: some View {
        HStack(spacing: -10) {
            ForEach(users, id: \.id) { user in
                ProfileImageView(
                    photo: user.profilePhoto?.small,
                    minithumbnail: user.profilePhoto?.minithumbnail,
                    title: telegramUserDisplayName(user),
                    userId: user.id,
                    fontSize: 12,
                )
                .frame(width: size, height: size)
                .overlay {
                    Circle().stroke(.background, lineWidth: 2)
                }
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Private

    @ScaledMetric(relativeTo: .subheadline) private var size = 28
}
