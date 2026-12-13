// TelegramGroupPaidMessages.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// A group's Charge for Messages setting and its Broadcast Group conversion, which Telegram keeps
/// on the Permissions screen. Each change applies at once.
@MainActor @Observable final class TelegramGroupPaidMessages {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
    }

    // MARK: Internal

    /// Telegram turns charging on at 400 Stars a message.
    static let defaultStarCount: Int64 = 400

    private(set) var canCharge = false
    private(set) var canConvertToBroadcast = false
    private(set) var memberLimit = 200_000
    private(set) var maximumStarCount: Int64 = 10000
    /// The share of each fee the group keeps, in per cent.
    private(set) var earningsPercent = 85
    /// What a message costs now; 0 is free.
    private(set) var starCount: Int64 = 0

    func load() async {
        guard case .chatTypeSupergroup(let type) = try? await service.getChat(chatId: chatId).type,
              let group = try? await service.getSupergroup(supergroupId: type.supergroupId),
              let full = try? await service.getSupergroupFullInfo(supergroupId: type.supergroupId)
        else { return }
        supergroupId = type.supergroupId
        starCount = group.paidMessageStarCount
        let isCreator = if case .chatMemberStatusCreator = group.status { true } else { false }
        canCharge = full.canEnablePaidMessages && (isCreator || telegramCanRestrictMembers(group.status))
        if case .optionValueInteger(let value) = try? await service.getOption(name: "paid_message_star_count_max") {
            maximumStarCount = max(1, value.value.rawValue)
        }
        if case .optionValueInteger(let value) = try? await service.getOption(name: "paid_message_earnings_per_mille") {
            earningsPercent = Int(value.value.rawValue) / 10
        }
        if case .optionValueInteger(let value) = try? await service.getOption(name: "supergroup_size_max") {
            memberLimit = Int(value.value.rawValue)
        }
        // Like Telegram: offered to the owner once the group is within 1,000 of the limit.
        canConvertToBroadcast = isCreator && !group.isBroadcastGroup && group.memberCount > memberLimit - 1000
    }

    /// Sets the price of a message; 0 stops charging. Puts the old price back if Telegram refuses.
    func setStarCount(_ count: Int64) async throws {
        let count = min(max(0, count), maximumStarCount)
        guard count != starCount else { return }
        let previous = starCount
        starCount = count
        do {
            _ = try await service.setChatPaidMessageStarCount(chatId: chatId, paidMessageStarCount: count)
        } catch {
            starCount = previous
            throw error
        }
    }

    func convertToBroadcastGroup() async throws {
        guard let supergroupId else { return }
        _ = try await service.toggleSupergroupIsBroadcastGroup(supergroupId: supergroupId)
        canConvertToBroadcast = false
    }

    // MARK: Private

    private let chatId: Int64
    private let service: any TelegramService
    private var supergroupId: Int64?
}
