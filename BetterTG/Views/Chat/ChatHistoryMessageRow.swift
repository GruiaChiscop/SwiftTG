// ChatHistoryMessageRow.swift

import SwiftUI

// MARK: - ChatHistoryMessageRow

/// Keeps observation local to one hosted table-view cell, so metadata changes do not rebuild
/// the entire history surface.
struct ChatHistoryMessageRow: View {
    let customMessage: CustomMessage
    let previousMessage: CustomMessage?
    let nextMessage: CustomMessage?
    let shouldShowProfileImage: Bool
    let messageAccessibilityFocused: AccessibilityFocusState<Int64?>.Binding

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if customMessage.serviceMessageText != nil || customMessage.message.isOutgoing {
                Spacer(minLength: 0)
            } else if let user = customMessage.senderUser, showsAvatarColumn {
                if nextMessage?.senderUser?.id != user.id {
                    ProfileImageView(
                        photo: user.profilePhoto?.big,
                        minithumbnail: user.profilePhoto?.minithumbnail,
                        title: user.firstName,
                        userId: user.id,
                    )
                    .frame(width: MessageLayoutMetrics.avatarSize, height: MessageLayoutMetrics.avatarSize)
                    .accessibilityHidden(true)
                } else {
                    Spacer().frame(width: MessageLayoutMetrics.avatarSize, height: MessageLayoutMetrics.avatarSize)
                }
                Spacer().frame(width: MessageLayoutMetrics.avatarToBubbleSpacing)
            }

            MessageView(
                customMessage: customMessage,
                previousMessage: previousMessage,
                nextMessage: nextMessage,
                messageAccessibilityFocused: messageAccessibilityFocused,
            )
            .frame(
                maxWidth: Utils.maxMessageContentWidth
                    - (showsAvatarColumn ? MessageLayoutMetrics.avatarColumnInset : 0),
                alignment: customMessage.serviceMessageText != nil
                    ? .center
                    : (customMessage.message.isOutgoing ? .trailing : .leading),
            )

            if customMessage.serviceMessageText != nil || !customMessage.message.isOutgoing {
                Spacer(minLength: 0)
            }
        }
        .padding(
            customMessage.serviceMessageText != nil
                ? .horizontal
                : (customMessage.message.isOutgoing ? .trailing : .leading),
            showsAvatarColumn ? MessageLayoutMetrics.avatarRowEdgePadding : MessageLayoutMetrics.rowHorizontalEdgePadding,
        )
        .accessibilityFocused(messageAccessibilityFocused, equals: customMessage.id)
    }

    private var showsAvatarColumn: Bool {
        customMessage.serviceMessageText == nil && !customMessage.message.isOutgoing
            && customMessage.senderUser != nil && shouldShowProfileImage
    }
}
