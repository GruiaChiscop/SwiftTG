// TelegramBoostLevels.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

// MARK: - TelegramBoostLevels

/// Telegram's boost levels screen: how far a group or channel is from its next level, what the
/// next levels unlock, and boosting it with the user's Premium boosts.
@MainActor
@Observable final class TelegramBoostLevels {
    // MARK: Lifecycle

    /// `isOwner` is Telegram's admin view, with the boost link; `reason` is what the admin tried to
    /// use, and the level it needs.
    init(
        chatId: Int64,
        isOwner: Bool,
        reason: (subject: TelegramBoostSubject, level: Int)? = nil,
        service: any TelegramService,
    ) {
        self.chatId = chatId
        self.isOwner = isOwner
        self.reason = reason
        self.service = service
    }

    // MARK: Internal

    /// What Boost did, for the screen to follow up like Telegram.
    enum BoostOutcome: Equatable {
        /// Nothing more to show: the chat is at the highest level, or there was nothing to do.
        case none
        case boosted
        /// Every boost is in use elsewhere: pick which to move.
        case reassign
        /// Not a Premium user.
        case premiumNeeded
        /// A Premium user with no boosts left.
        case moreBoostsNeeded
    }

    let chatId: Int64
    let isOwner: Bool
    let reason: (subject: TelegramBoostSubject, level: Int)?

    private(set) var isLoaded = false
    private(set) var chatTitle = ""
    private(set) var isChannel = false
    private(set) var status: ChatBoostStatus?
    private(set) var levelFeatures = [ChatBoostLevelFeatures]()
    private(set) var slots = [ChatBoostSlot]()
    /// The titles of chats the user's boosts are on, for the reassign list.
    private(set) var slotChatTitles = [Int64: String]()
    private(set) var slotChatIsChannel = [Int64: Bool]()
    /// How many boosts the user added on this screen; Telegram's button then says Boost Again.
    private(set) var boostedHere = 0
    /// Telegram's number of extra boosts for gifting Premium, from the app config.
    private(set) var boostsPerGift = 3

    var level: Int { displayed.level }
    var currentLevelBoosts: Int { displayed.currentLevelBoosts }
    /// Nil at the highest level.
    var nextLevelBoosts: Int? { displayed.nextLevelBoosts }
    var boosts: Int { max(status?.boostCount ?? 0, myBoostCount) }

    /// Telegram's progress towards the next level, from 0 to 1.
    var progress: Double {
        guard let next = nextLevelBoosts, next > currentLevelBoosts else { return 1 }
        return min(max(Double(boosts - currentLevelBoosts) / Double(next - currentLevelBoosts), 0), 1)
    }

    /// Boosts still needed for the next level; nil at the highest level.
    var remaining: Int? {
        nextLevelBoosts.map { max(0, $0 - boosts) }
    }

    /// The user's boosts on this chat.
    var myBoostCount: Int { slots.count { $0.currentlyBoostedChatId == chatId } }

    /// The user's boosts on other chats, which can be moved here.
    var occupiedSlots: [ChatBoostSlot] {
        slots.filter { $0.currentlyBoostedChatId != 0 && $0.currentlyBoostedChatId != chatId }
    }

    var boostUrl: String? {
        guard let url = status?.boostUrl, !url.isEmpty else { return nil }
        return url
    }

    func load() async throws {
        let chat = try await service.getChat(chatId: chatId)
        chatTitle = chat.title
        if case .chatTypeSupergroup(let type) = chat.type {
            isChannel = type.isChannel
        }
        status = try await service.getChatBoostStatus(chatId: chatId)
        if case .jsonValueObject(let config) = try? await service.getApplicationConfig(),
           case .jsonValueNumber(let value) = config.members.first(where: { $0.key == "boosts_per_sent_gift" })?.value
        {
            boostsPerGift = Int(value.value)
        }
        isPremium = await (try? service.getMe())?.isPremium ?? false
        // Like Telegram, a user who can't boost sees the screen without their boosts.
        if let found = try? await service.getAvailableChatBoostSlots() {
            await setSlots(found.slots)
        }
        await loadLevelFeatures()
        isLoaded = true
    }

    /// Telegram's Boost button: a free boost goes here at once; with none free, moving one from
    /// another chat, or why the user can't boost.
    func boost() async throws -> BoostOutcome {
        guard nextLevelBoosts != nil else { return .none }
        if let free = slots.first(where: { $0.currentlyBoostedChatId == 0 }) {
            try await apply(slotIds: [free.slotId])
            return .boosted
        }
        if !occupiedSlots.isEmpty {
            return .reassign
        }
        if !isPremium {
            return .premiumNeeded
        }
        return boostsPerGift > 0 ? .moreBoostsNeeded : .none
    }

    /// Moves the picked boosts here, and returns Telegram's note about where they came from.
    func reassign(slotIds: [Int]) async throws -> String {
        let moved = slots.filter { slotIds.contains($0.slotId) }
        let sourceChats = Set(moved.map(\.currentlyBoostedChatId))
        try await apply(slotIds: slotIds)
        let channelCount = sourceChats.count { slotChatIsChannel[$0] == true }
        let groupCount = sourceChats.count - channelCount
        let others =
            if channelCount > 0, groupCount == 0 {
                String(localized: .reassignBoostOtherChannels(channelCount))
            } else if groupCount > 0, channelCount == 0 {
                String(localized: .reassignBoostOtherGroups(groupCount))
            } else {
                String(localized: .reassignBoostOtherGroupsAndChannels(sourceChats.count))
            }
        return String(localized: .reassignBoostSuccess(
            String(localized: .reassignBoostCount(moved.count)),
            others,
        ))
    }

    // MARK: Private

    private struct Displayed {
        let level: Int
        let currentLevelBoosts: Int
        let nextLevelBoosts: Int?
    }

    private let service: any TelegramService
    private var isPremium = false

    /// Like Telegram, right after a boost that reached a new level, the bar shows the level just
    /// completed, full.
    private var displayed: Displayed {
        guard let status else { return Displayed(level: 0, currentLevelBoosts: 0, nextLevelBoosts: nil) }
        let next = status.nextLevelBoostCount == 0 ? nil : status.nextLevelBoostCount
        if boostedHere > 0, status.boostCount == status.currentLevelBoostCount {
            return Displayed(
                level: max(0, status.level - 1),
                currentLevelBoosts: max(0, status.currentLevelBoostCount - 1),
                nextLevelBoosts: status.currentLevelBoostCount,
            )
        }
        return Displayed(level: status.level, currentLevelBoosts: status.currentLevelBoostCount, nextLevelBoosts: next)
    }

    private func apply(slotIds: [Int]) async throws {
        let updated = try await service.boostChat(chatId: chatId, slotIds: slotIds)
        boostedHere += 1
        await setSlots(updated.slots)
        status = try await service.getChatBoostStatus(chatId: chatId)
        await loadLevelFeatures()
    }

    private func setSlots(_ found: [ChatBoostSlot]) async {
        slots = found
        for chatId in Set(found.map(\.currentlyBoostedChatId)) where chatId != 0 && slotChatTitles[chatId] == nil {
            guard let chat = try? await service.getChat(chatId: chatId) else { continue }
            slotChatTitles[chatId] = chat.title
            if case .chatTypeSupergroup(let type) = chat.type {
                slotChatIsChannel[chatId] = type.isChannel
            }
        }
    }

    /// Telegram lists every level above the current one, up to 10.
    private func loadLevelFeatures() async {
        guard nextLevelBoosts != nil else {
            levelFeatures = []
            return
        }
        var found = [ChatBoostLevelFeatures]()
        for next in (level + 1)...max(level + 1, 10) {
            if let features = try? await service.getChatBoostLevelFeatures(isChannel: isChannel, level: next) {
                found.append(features)
            }
        }
        levelFeatures = found
    }
}

// MARK: Identifiable

extension TelegramBoostLevels: Identifiable {}
