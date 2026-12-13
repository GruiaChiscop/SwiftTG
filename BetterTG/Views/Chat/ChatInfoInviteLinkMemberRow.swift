// ChatInfoInviteLinkMemberRow.swift

import SwiftUI

/// Someone who joined through an invite link, like Telegram: photo, name, and when they joined,
/// or that they came through a folder's link.
struct ChatInfoInviteLinkMemberRow: View {
    let member: TelegramInviteLinkMembersStore.Member

    var body: some View {
        ChatInfoInviteLinkUserRow(
            user: member.user,
            detail: member.viaFolderLink
                ? String(localized: .inviteLinkJoinedViaFolder)
                : member.joinedDate.formatted(date: .long, time: .shortened),
        )
    }
}
