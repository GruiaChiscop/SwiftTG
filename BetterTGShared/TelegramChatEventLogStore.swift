// TelegramChatEventLogStore.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// A group or channel's recent actions from the last 48 hours, newest first, loaded a page at a
/// time for the Recent Actions screen.
@MainActor @Observable final class TelegramChatEventLogStore {
    // MARK: Lifecycle

    init(chatId: Int64, isChannel: Bool, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
        self.formatter = TelegramChatEventFormatter(isChannel: isChannel, service: service)
    }

    // MARK: Internal

    /// Nil until the first page loads.
    private(set) var entries: [TelegramChatEventEntry]?
    private(set) var hasMore = false
    private(set) var currentUserId: Int64?

    /// The entries as Telegram shows them, with deletions batched.
    var rows: [TelegramChatEventRow]? {
        entries.map(TelegramChatEventRow.rows)
    }

    /// Starts again from the newest action with a new search or filter.
    func load(query: String, filter: TelegramChatEventFilter) async throws {
        generation += 1
        if currentUserId == nil {
            currentUserId = try? await service.getMe().id
        }
        self.query = query
        self.filter = filter
        let page = try await fetchPage(from: 0)
        guard !Task.isCancelled else { return }
        entries = page.entries
        hasMore = page.hasMore
    }

    /// Loads the next page. A failure stops paging, as there's nothing to show for it.
    func loadMore() async {
        guard hasMore, let last = entries?.last else { return }
        let started = generation
        let page = try? await fetchPage(from: last.id)
        // A new search or filter started meanwhile, so this page belongs to the old one.
        guard started == generation else { return }
        entries?.append(contentsOf: page?.entries ?? [])
        hasMore = page?.hasMore ?? false
    }

    /// Removes someone from the group, like Ban in Telegram's menu on a logged message.
    func ban(userId: Int64) async throws {
        _ = try await service.setChatMemberStatus(
            chatId: chatId,
            memberId: .messageSenderUser(MessageSenderUser(userId: userId)),
            status: .chatMemberStatusBanned(ChatMemberStatusBanned(bannedUntilDate: 0)),
        )
    }

    /// Tells Telegram its anti-spam deleted a message by mistake.
    func reportFalsePositive(messageId: Int64) async throws {
        guard case .chatTypeSupergroup(let type) = try await service.getChat(chatId: chatId).type else { return }
        _ = try await service.reportSupergroupAntiSpamFalsePositive(
            messageId: messageId,
            supergroupId: type.supergroupId,
        )
    }

    /// The group or channel's admins, for the filter.
    func administrators() async throws -> [TelegramChatEventAdmin] {
        guard case .chatTypeSupergroup(let type) = try await service.getChat(chatId: chatId).type else { return [] }
        let members = try await service.getSupergroupMembers(
            filter: .supergroupMembersFilterAdministrators,
            limit: 200,
            offset: 0,
            supergroupId: type.supergroupId,
        )
        var admins = [TelegramChatEventAdmin]()
        for member in members.members {
            guard case .messageSenderUser(let sender) = member.memberId,
                  let user = try? await service.getUser(userId: sender.userId) else { continue }
            admins.append(TelegramChatEventAdmin(id: user.id, name: telegramUserDisplayName(user)))
        }
        return admins
    }

    // MARK: Private

    /// TDLib's most per request.
    private static let pageSize = 100

    private let chatId: Int64
    private let service: any TelegramService
    private let formatter: TelegramChatEventFormatter
    private var query = ""
    private var filter = TelegramChatEventFilter()
    private var generation = 0

    private func fetchPage(from eventId: Int64) async throws -> (entries: [TelegramChatEventEntry], hasMore: Bool) {
        let events = try await service.getChatEventLog(
            chatId: chatId,
            filters: filter.chatEventLogFilters,
            fromEventId: TdInt64(rawValue: eventId),
            limit: Self.pageSize,
            query: query,
            userIds: filter.userIds,
        )
        var page = [TelegramChatEventEntry]()
        for event in events.events {
            await page.append(formatter.entry(event))
        }
        // Like Telegram, keep asking until a page comes back empty, as one can be short of the limit.
        return (page, !events.events.isEmpty)
    }
}
