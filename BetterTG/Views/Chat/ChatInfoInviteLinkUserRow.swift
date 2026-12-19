// ChatInfoInviteLinkUserRow.swift

import SwiftUI
@preconcurrency import TDLibKit

/// A person on the invite link screens: photo, name, a detail line and an optional number at
/// the end.
struct ChatInfoInviteLinkUserRow: View {
    let user: User
    let detail: String?
    var trailing: String?

    var body: some View {
        let name = telegramUserDisplayName(user)
        HStack(spacing: 12) {
            ProfileImageView(
                photo: user.profilePhoto?.small,
                minithumbnail: user.profilePhoto?.minithumbnail,
                title: name,
                userId: user.id,
                fontSize: 16,
            )
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if let detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let trailing {
                Text(trailing)
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
