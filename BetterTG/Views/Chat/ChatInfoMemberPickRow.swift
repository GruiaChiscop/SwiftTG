// ChatInfoMemberPickRow.swift

import SwiftUI

/// A person in the Add Admin and Add Exception lists, or at the top of the admin and
/// exception screens: photo, name and last seen, or a label such as Owner in its place, like
/// Telegram.
struct ChatInfoMemberPickRow: View {
    let member: TelegramChatInfoMember
    var label: String?

    var body: some View {
        HStack(spacing: 12) {
            ProfileImageView(
                photo: member.photo,
                minithumbnail: member.minithumbnail,
                title: member.name,
                userId: member.placeholderId,
                fontSize: 16,
            )
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.name)
                if let presence = label ?? member.presence {
                    Text(presence)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(.rect)
    }
}
