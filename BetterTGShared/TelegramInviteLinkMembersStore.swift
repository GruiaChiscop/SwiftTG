// TelegramInviteLinkMembersStore.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// The people who joined through an invite link, for its link screen.
@MainActor @Observable final class TelegramInviteLinkMembersStore {
    // MARK: Lifecycle

    init(chatId: Int64, inviteLink: String, service: any TelegramService) {
        self.chatId = chatId
        self.inviteLink = inviteLink
        self.service = service
    }

    // MARK: Internal

    struct Member: Identifiable, Equatable {
        let user: User
        let joinedDate: Foundation.Date

        var id: Int64 { user.id }
    }

    private(set) var members = [Member]()
    private(set) var totalCount = 0

    func load() async throws {
        let result = try await service.getChatInviteLinkMembers(
            chatId: chatId,
            inviteLink: inviteLink,
            limit: 100,
            offsetMember: nil,
        )
        var members = [Member]()
        for member in result.members {
            guard let user = try? await service.getUser(userId: member.userId) else { continue }
            members.append(Member(
                user: user,
                joinedDate: Foundation.Date(timeIntervalSince1970: TimeInterval(member.joinedChatDate)),
            ))
        }
        self.members = members
        totalCount = result.totalCount
    }

    // MARK: Private

    private let chatId: Int64
    private let inviteLink: String
    private let service: any TelegramService
}
