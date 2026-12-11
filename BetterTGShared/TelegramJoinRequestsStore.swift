// TelegramJoinRequestsStore.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// The pending requests to join a group or channel, like Telegram's Member Requests screen,
/// loaded a page at a time and searchable by name.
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
    private(set) var hasMore = false

    /// Loads the first page, keeping only requests from people whose name matches `query`.
    func load(query: String = "") async throws {
        let page = try await fetchPage(query: query, offset: nil)
        guard !Task.isCancelled else { return }
        self.query = query
        requests = page.requests
        lastRequest = page.last
        totalCount = page.totalCount
        hasMore = page.last != nil && page.requests.count < page.totalCount
        isLoaded = true
    }

    func loadMore() async throws {
        guard hasMore, !isLoadingMore, let lastRequest else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let requestedQuery = query
        let page = try await fetchPage(query: requestedQuery, offset: lastRequest)
        guard requestedQuery == query else { return }
        let known = Set(requests.map(\.id))
        requests += page.requests.filter { !known.contains($0.id) }
        self.lastRequest = page.last ?? lastRequest
        hasMore = page.last != nil && requests.count < page.totalCount
    }

    /// Approves or dismisses a request, then drops it from the list.
    func process(_ request: Request, approve: Bool) async throws {
        _ = try await service.processChatJoinRequest(approve: approve, chatId: chatId, userId: request.user.id)
        requests.removeAll { $0.id == request.id }
        totalCount = max(0, totalCount - 1)
    }

    // MARK: Private

    /// Where the next page starts: the last request loaded.
    private struct Offset: Sendable {
        let userId: Int64
        let date: Int
    }

    private struct Page {
        let requests: [Request]
        let last: Offset?
        let totalCount: Int
    }

    private static let pageSize = 50

    private let chatId: Int64
    private let inviteLink: String
    private let service: any TelegramService
    private var query = ""
    private var lastRequest: Offset?
    private var isLoadingMore = false

    private func fetchPage(query: String, offset: Offset?) async throws -> Page {
        // Built here, outside a closure, since TDLibKit's models aren't Sendable.
        let offset: ChatJoinRequest? =
            if let offset {
                ChatJoinRequest(bio: "", date: offset.date, userId: offset.userId)
            } else {
                nil
            }
        let result = try await service.getChatJoinRequests(
            chatId: chatId,
            inviteLink: inviteLink,
            limit: Self.pageSize,
            offsetRequest: offset,
            query: query,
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
        let last = result.requests.last.map { Offset(userId: $0.userId, date: $0.date) }
        return Page(requests: requests, last: last, totalCount: result.totalCount)
    }
}
