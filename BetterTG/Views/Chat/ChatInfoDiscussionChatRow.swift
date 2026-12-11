// ChatInfoDiscussionChatRow.swift

import SwiftUI

/// A group or channel on the Discussion screen: its name, and its public username or whether
/// it's private.
struct ChatInfoDiscussionChatRow: View {
    let chat: TelegramDiscussionChat

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(chat.title)
                .foregroundStyle(.primary)
            Group {
                if let username = chat.username {
                    Text(verbatim: "@\(username)")
                } else {
                    Text(chat.isChannel ? .discussionPrivateChannel : .discussionPrivateGroup)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
