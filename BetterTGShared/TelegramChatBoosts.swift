// TelegramChatBoosts.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// A group or channel's Boosts tab, like Telegram's: the level and its progress, the overview,
/// who boosts it (with gift boosts on their own tab when there are both), and the boost link.
@MainActor @Observable final class TelegramChatBoosts {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
    }

    // MARK: Internal

    /// One page of boosts and how many there are in all.
    struct List {
        var boosts = [ChatBoost]()
        var totalCount = 0
        var nextOffset = ""
    }

    private(set) var status: ChatBoostStatus?
    private(set) var isGroup = false
    private(set) var boosts = List()
    private(set) var gifts = List()
    private(set) var users = [Int64: User]()
    private(set) var isLoadingMore = false
    /// Like Telegram, shared by both tabs: 5 boosts at first, 25 after the first "Show More", then
    /// 50 more each time.
    private(set) var isExpanded = false
    private(set) var moreDisplayed = 0

    var displayLimit: Int { isExpanded ? 25 + moreDisplayed : 5 }

    /// Telegram shows the Boosts and Gifts tabs only when both have boosts and they differ.
    var showsTabs: Bool {
        boosts.totalCount > 0 && gifts.totalCount > 0 && boosts.totalCount != gifts.totalCount
    }

    static func userId(_ source: ChatBoostSource) -> Int64? {
        switch source {
        case .chatBoostSourcePremium(let value): value.userId
        case .chatBoostSourceGiftCode(let value): value.userId
        case .chatBoostSourceGiveaway(let value): value.userId == 0 ? nil : value.userId
        }
    }

    /// The boosts shown from a list.
    func shown(_ list: List) -> ArraySlice<ChatBoost> {
        list.boosts.prefix(displayLimit)
    }

    /// The number on "Show More", like Telegram: the boosts not shown yet, counting each row's
    /// boosts, up to 80 before the first press and 200 after. Zero hides it.
    func moreCount(_ list: List) -> Int {
        let shownBoosts = shown(list).reduce(0) { $0 + $1.count }
        return max(min(isExpanded ? 200 : 80, list.totalCount - shownBoosts), 0)
    }

    func load() async throws {
        let chat = try await service.getChat(chatId: chatId)
        if case .chatTypeSupergroup(let type) = chat.type {
            isGroup = !type.isChannel
        }
        status = try await service.getChatBoostStatus(chatId: chatId)
        boosts = try await page(onlyGifts: false, after: List(), limit: Self.firstPage)
        gifts = try await page(onlyGifts: true, after: List(), limit: Self.firstPage)
    }

    func loadMore(onlyGifts: Bool) async throws {
        guard !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if isExpanded {
            moreDisplayed += 50
        } else {
            isExpanded = true
        }
        let list = onlyGifts ? gifts : boosts
        let missing = displayLimit - list.boosts.count
        guard missing > 0, !list.nextOffset.isEmpty else { return }
        let next = try await page(onlyGifts: onlyGifts, after: list, limit: missing)
        if onlyGifts {
            gifts = next
        } else {
            boosts = next
        }
    }

    // MARK: Private

    /// Enough for the first "Show More" without waiting.
    private static let firstPage = 25

    private let chatId: Int64
    private let service: any TelegramService

    /// Loads up to `limit` more boosts, in pages of at most 100, which is TDLib's cap.
    private func page(onlyGifts: Bool, after list: List, limit: Int) async throws -> List {
        var next = list
        var remaining = max(limit, 1)
        repeat {
            let found = try await service.getChatBoosts(
                chatId: chatId,
                limit: min(remaining, 100),
                offset: next.nextOffset,
                onlyGiftCodes: onlyGifts,
            )
            for boost in found.boosts {
                if let userId = Self.userId(boost.source), users[userId] == nil {
                    users[userId] = try? await service.getUser(userId: userId)
                }
            }
            next.boosts += found.boosts
            next.totalCount = found.totalCount
            next.nextOffset = found.nextOffset
            remaining -= found.boosts.count
            if found.boosts.isEmpty {
                break
            }
        } while remaining > 0 && !next.nextOffset.isEmpty
        return next
    }
}
