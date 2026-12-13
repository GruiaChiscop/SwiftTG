// TelegramInviteLinkMembersStore.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// The people who joined through an invite link, for its link screen, a page at a time.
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
        /// Joined through a chat folder's link rather than this one directly.
        var viaFolderLink = false

        var id: Int64 { user.id }
    }

    private(set) var members = [Member]()
    private(set) var totalCount = 0
    private(set) var hasMore = false

    func load() async throws {
        let page = try await fetchPage(offset: nil)
        members = page.members
        lastMember = page.last
        totalCount = page.totalCount
        hasMore = page.last != nil && members.count < page.totalCount
    }

    func loadMore() async throws {
        guard hasMore, !isLoadingMore, let lastMember else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let page = try await fetchPage(offset: lastMember)
        let known = Set(members.map(\.id))
        members += page.members.filter { !known.contains($0.id) }
        self.lastMember = page.last ?? lastMember
        hasMore = page.last != nil && members.count < page.totalCount
    }

    // MARK: Private

    /// Where the next page starts: the last member loaded.
    private struct Offset: Sendable {
        let userId: Int64
        let joinedDate: Int
    }

    private struct Page {
        let members: [Member]
        let last: Offset?
        let totalCount: Int
    }

    private static let pageSize = 50

    private let chatId: Int64
    private let inviteLink: String
    private let service: any TelegramService
    private var lastMember: Offset?
    private var isLoadingMore = false

    private func fetchPage(offset: Offset?) async throws -> Page {
        // Built here, outside a closure, since TDLibKit's models aren't Sendable.
        let offset: ChatInviteLinkMember? =
            if let offset {
                ChatInviteLinkMember(
                    approverUserId: 0,
                    joinedChatDate: offset.joinedDate,
                    userId: offset.userId,
                    viaChatFolderInviteLink: false,
                )
            } else {
                nil
            }
        let result = try await service.getChatInviteLinkMembers(
            chatId: chatId,
            inviteLink: inviteLink,
            limit: Self.pageSize,
            offsetMember: offset,
        )
        var members = [Member]()
        for member in result.members {
            guard let user = try? await service.getUser(userId: member.userId) else { continue }
            members.append(Member(
                user: user,
                joinedDate: Foundation.Date(timeIntervalSince1970: TimeInterval(member.joinedChatDate)),
                viaFolderLink: member.viaChatFolderInviteLink,
            ))
        }
        let last = result.members.last.map { Offset(userId: $0.userId, joinedDate: $0.joinedChatDate) }
        return Page(members: members, last: last, totalCount: result.totalCount)
    }
}
