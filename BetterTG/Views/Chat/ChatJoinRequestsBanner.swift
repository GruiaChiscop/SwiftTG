// ChatJoinRequestsBanner.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's Requests to Join bar at the top of a group or channel: opens Member Requests, and
/// can be dismissed until someone new asks.
struct ChatJoinRequestsBanner: View {
    let count: Int
    let users: [User]
    let onOpen: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onOpen) {
                HStack(spacing: 8) {
                    ChatJoinRequestsAvatars(users: users)
                    Text(.chatRequestsToJoin(count))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)

            StableIconButton(
                systemImageName: "xmark",
                accessibilityLabel: String(localized: .commonDismiss),
                action: onDismiss,
            )
            .frame(width: 30, height: 30)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}
