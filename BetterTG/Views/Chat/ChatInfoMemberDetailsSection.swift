// ChatInfoMemberDetailsSection.swift

import SwiftUI

/// Member / administrator / restricted / banned counts. Tapping one asks `ChatInfoView` to push
/// `ChatInfoMembersView` for that filter.
struct ChatInfoMemberDetailsSection: View {
    // MARK: Internal

    let info: TelegramChatInfoData
    let onOpenMembers: (TelegramChatInfoMemberFilter) -> Void

    var body: some View {
        if info.memberCount != nil
            || info.administratorCount != nil
            || info.restrictedCount != nil
            || info.bannedCount != nil
        {
            Section {
                if let memberCount = info.memberCount {
                    let title: LocalizedStringResource = chatVM.customChat.kind == .channel
                        ? .chatInfoSubscribers
                        : .chatInfoMembers
                    if info.canBrowseMembers {
                        countRow(title, count: memberCount, filter: .members)
                    } else {
                        LabeledContent(title, value: memberCount.formatted())
                    }
                }

                if let administratorCount = info.administratorCount, administratorCount > 0 {
                    countRow(.chatInfoAdministrators, count: administratorCount, filter: .administrators)
                }

                if let restrictedCount = info.restrictedCount, restrictedCount > 0 {
                    countRow(.chatInfoRestricted, count: restrictedCount, filter: .restricted)
                }

                if let bannedCount = info.bannedCount, bannedCount > 0 {
                    countRow(.chatInfoBanned, count: bannedCount, filter: .banned)
                }
            }
        }
    }

    // MARK: Private

    @Environment(ChatVM.self) private var chatVM

    private func countRow(
        _ title: LocalizedStringResource,
        count: Int,
        filter: TelegramChatInfoMemberFilter,
    ) -> some View {
        Button {
            onOpenMembers(filter)
        } label: {
            LabeledContent(title, value: count.formatted())
                .foregroundStyle(.primary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
