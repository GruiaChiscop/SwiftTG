// ChatInfoMemberPickRow.swift

import SwiftUI

/// A member in the Add Admin and Add Exception lists: photo, name and last seen.
struct ChatInfoMemberPickRow: View {
    let member: TelegramChatInfoMember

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
                if let presence = member.presence {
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
