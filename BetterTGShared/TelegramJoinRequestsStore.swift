// TelegramJoinRequestsStore.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// The pending requests to join a group or channel, like Telegram's Member Requests screen.
@MainActor @Observable final class TelegramJoinRequestsStore {
    // MARK: Lifecycle

    /// `inviteLink` limits the requests to those made through that link.
    init(chatId: Int64, inviteLink: String = "", service: any TelegramService) {
        self.chatId = chatId
        self.inviteLink = inviteLink
        self.service = service
    }

    // MARK: Internal

    struct Request: Identifiable, Equatable {
        let user: User
        let bio: String
        let date: Foundation.Date

        var id: Int64 { user.id }
    }

    private(set) var isLoaded = false
    private(set) var requests = [Request]()
    private(set) var totalCount = 0

    func load() async throws {
        let result = try await service.getChatJoinRequests(
            chatId: chatId,
            inviteLink: inviteLink,
            limit: 100,
            offsetRequest: nil,
            query: "",
        )
        var requests = [Request]()
        for request in result.requests {
            guard let user = try? await service.getUser(userId: request.userId) else { continue }
            requests.append(Request(
                user: user,
                bio: request.bio,
                date: Foundation.Date(timeIntervalSince1970: TimeInterval(request.date)),
            ))
        }
        self.requests = requests
        totalCount = result.totalCount
        isLoaded = true
    }

    /// Approves or dismisses a request, then drops it from the list.
    func process(_ request: Request, approve: Bool) async throws {
        _ = try await service.processChatJoinRequest(approve: approve, chatId: chatId, userId: request.user.id)
        requests.removeAll { $0.id == request.id }
        totalCount = max(0, totalCount - 1)
    }

    // MARK: Private

    private let chatId: Int64
    private let inviteLink: String
    private let service: any TelegramService
}
