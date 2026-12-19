// ChatInfoJoinRequestRow.swift

import SwiftUI

/// A request to join, like Telegram's: photo, name, bio and when it was sent, with Add and
/// Dismiss buttons below. Tapping opens the profile; holding it, or VoiceOver's actions, offer
/// Add, Send Message and Dismiss.
struct ChatInfoJoinRequestRow: View {
    let request: TelegramJoinRequestsStore.Request
    let isChannel: Bool
    let onOpen: () -> Void
    let onApprove: () -> Void
    let onMessage: () -> Void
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
                        HStack(alignment: .firstTextBaseline) {
                            Text(name)
                            Spacer()
                            // Like Telegram, VoiceOver reads only the name and bio.
                            Text(telegramShortRelativeDate(request.date))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        if !request.bio.isEmpty {
                            Text(request.bio)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // SwiftUI presents accessibility actions in reverse declaration order.
            .accessibilityActions {
                Button(.joinRequestDismiss, action: onDismiss)
                Button(.joinRequestSendMessage, action: onMessage)
                Button(isChannel ? .joinRequestAddToChannel : .joinRequestAddToGroup, action: onApprove)
            }
            .contextMenu {
                Button(isChannel ? .joinRequestAddToChannel : .joinRequestAddToGroup, action: onApprove)
                Button(.joinRequestSendMessage, action: onMessage)
                Button(.joinRequestDismiss, role: .destructive, action: onDismiss)
            }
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
