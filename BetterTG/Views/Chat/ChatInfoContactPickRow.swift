// ChatInfoContactPickRow.swift

import SwiftUI
@preconcurrency import TDLibKit

/// A contact in the Add Members list, with the same empty or ticked circle as New Group's member
/// selection.
struct ChatInfoContactPickRow: View {
    let user: User
    let isSelected: Bool

    var body: some View {
        let displayName = telegramUserDisplayName(user)
        HStack(spacing: 12) {
            ProfileImageView(
                photo: user.profilePhoto?.small,
                minithumbnail: user.profilePhoto?.minithumbnail,
                title: displayName,
                userId: user.id,
                fontSize: 16,
            )
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
            Text(displayName)
                .lineLimit(1)
            Spacer()
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
        }
        .contentShape(.rect)
    }
}
