// ChatInfoInviteLinkMemberRow.swift

import SwiftUI

/// Someone who joined through an invite link: photo, name and when they joined.
struct ChatInfoInviteLinkMemberRow: View {
    let member: TelegramInviteLinkMembersStore.Member

    var body: some View {
        ChatInfoInviteLinkUserRow(
            user: member.user,
            detail: String(localized: .inviteLinkMemberJoined(member.joinedDate
                    .formatted(.relative(presentation: .named)))),
        )
    }
}
