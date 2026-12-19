// TelegramInviteLinksStore.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// Invite links for a group or channel, like Telegram's Invite Links screen: the primary link,
/// additional links and revoked links. They're the current user's, or another admin's when
/// `admin` is given; the owner also gets the other admins who have links.
@MainActor @Observable final class TelegramInviteLinksStore {
    // MARK: Lifecycle

    init(chatId: Int64, admin: User? = nil, service: any TelegramService) {
        self.chatId = chatId
        self.admin = admin
        self.service = service
    }

    // MARK: Internal

    /// Another admin with invite links, and how many active ones they have.
    struct OtherAdmin: Identifiable, Equatable {
        let user: User
        let linkCount: Int

        var id: Int64 { user.id }
    }

    let chatId: Int64
    let admin: User?

    private(set) var isLoaded = false
    private(set) var primaryLink: ChatInviteLink?
    private(set) var additionalLinks = [ChatInviteLink]()
    private(set) var revokedLinks = [ChatInviteLink]()
    private(set) var otherAdmins = [OtherAdmin]()
    /// Whether the chat has a public link, and if a public group asks admins to approve new
    /// members; Telegram's link settings depend on both.
    private(set) var isPublic = false
    private(set) var joinsByRequest = false
    /// The chat's public username, which Telegram shows in place of the main private link.
    private(set) var publicUsername: String?
    private(set) var chatTitle = ""

    func load() async throws {
        let userId = try await linksUserId()
        let active = try await allLinks(creatorUserId: userId, isRevoked: false)
        let revoked = try await allLinks(creatorUserId: userId, isRevoked: true)
        primaryLink = active.first(where: \.isPrimary)
        additionalLinks = active.filter { !$0.isPrimary }
        revokedLinks = revoked
        if admin == nil {
            otherAdmins = await loadOtherAdmins(excluding: userId)
        }
        let chat = try? await service.getChat(chatId: chatId)
        chatTitle = chat?.title ?? ""
        if case .chatTypeSupergroup(let type) = chat?.type,
           let group = try? await service.getSupergroup(supergroupId: type.supergroupId)
        {
            publicUsername = group.usernames?.activeUsernames.first
            isPublic = publicUsername != nil
            joinsByRequest = group.joinByRequest
        }
        isLoaded = true
    }

    /// Revokes a link; revoking the primary one makes Telegram create a new primary link.
    func revoke(_ link: ChatInviteLink) async throws {
        _ = try await service.revokeChatInviteLink(chatId: chatId, inviteLink: link.inviteLink)
        try await load()
    }

    func delete(_ link: ChatInviteLink) async throws {
        _ = try await service.deleteRevokedChatInviteLink(chatId: chatId, inviteLink: link.inviteLink)
        try await load()
    }

    func deleteAllRevoked() async throws {
        _ = try await service.deleteAllRevokedChatInviteLinks(chatId: chatId, creatorUserId: linksUserId())
        try await load()
    }

    /// Creates a link, or changes `link` when given.
    func save(_ draft: TelegramInviteLinkDraft, editing link: ChatInviteLink?) async throws {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Telegram doesn't allow a member limit on links that need approval.
        let memberLimit = draft.createsJoinRequest ? 0 : draft.memberLimit
        _ =
            if let link {
                try await service.editChatInviteLink(
                    chatId: chatId,
                    createsJoinRequest: draft.createsJoinRequest,
                    expirationDate: draft.expirationDate,
                    inviteLink: link.inviteLink,
                    memberLimit: memberLimit,
                    name: name,
                )
            } else {
                try await service.createChatInviteLink(
                    chatId: chatId,
                    createsJoinRequest: draft.createsJoinRequest,
                    expirationDate: draft.expirationDate,
                    memberLimit: memberLimit,
                    name: name,
                )
            }
        try await load()
    }

    // MARK: Private

    private let service: any TelegramService
    private var cachedUserId: Int64?

    /// Only the owner can see other admins' links; for anyone else Telegram refuses, so the list
    /// stays empty.
    private func loadOtherAdmins(excluding userId: Int64) async -> [OtherAdmin] {
        guard let counts = try? await service.getChatInviteLinkCounts(chatId: chatId) else { return [] }
        var admins = [OtherAdmin]()
        for count in counts.inviteLinkCounts where count.userId != userId {
            guard count.inviteLinkCount + count.revokedInviteLinkCount > 0,
                  let user = try? await service.getUser(userId: count.userId)
            else { continue }
            admins.append(OtherAdmin(user: user, linkCount: count.inviteLinkCount))
        }
        return admins
    }

    /// Every link, fetched a page at a time. Actions reload the whole list, so it's loaded in full
    /// rather than on scroll.
    private func allLinks(creatorUserId: Int64, isRevoked: Bool) async throws -> [ChatInviteLink] {
        var links = [ChatInviteLink]()
        while true {
            let page = try await service.getChatInviteLinks(
                chatId: chatId,
                creatorUserId: creatorUserId,
                isRevoked: isRevoked,
                limit: 100,
                offsetDate: links.last?.date ?? 0,
                offsetInviteLink: links.last?.inviteLink ?? "",
            )
            links += page.inviteLinks
            guard !page.inviteLinks.isEmpty, links.count < page.totalCount else { return links }
        }
    }

    private func linksUserId() async throws -> Int64 {
        if let admin {
            return admin.id
        }
        return try await currentUserId()
    }

    private func currentUserId() async throws -> Int64 {
        if let cachedUserId {
            return cachedUserId
        }
        let userId = try await service.getMe().id
        cachedUserId = userId
        return userId
    }
}
