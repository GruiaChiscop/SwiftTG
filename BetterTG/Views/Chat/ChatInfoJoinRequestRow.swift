// ChatInfoJoinRequestRow.swift

import SwiftUI

/// A request to join, like Telegram's: photo, name, bio and when it was sent, with Add and
/// Dismiss buttons below.
struct ChatInfoJoinRequestRow: View {
    let request: TelegramJoinRequestsStore.Request
    let isChannel: Bool
    let onOpen: () -> Void
    let onApprove: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let name = telegramUserDisplayName(request.user)
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    ProfileImageView(
                        photo: request.user.profilePhoto?.small,
                        minithumbnail: request.user.profilePhoto?.minithumbnail,
                        title: name,
                        userId: request.user.id,
                        fontSize: 16,
                    )
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name)
                        if !request.bio.isEmpty {
                            Text(request.bio)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Text(.joinRequestSent(request.date.formatted(.relative(presentation: .named))))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            HStack {
                Button(isChannel ? .joinRequestAddToChannel : .joinRequestAddToGroup, action: onApprove)
                    .buttonStyle(.borderedProminent)
                Button(.joinRequestDismiss, action: onDismiss)
                    .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }
}
