// TelegramChannelDirectMessages.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// Whether people can message a channel and what each message costs, like Telegram's Direct
/// Messages screen. Like Telegram, the change applies when the screen closes.
@MainActor @Observable final class TelegramChannelDirectMessages {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
    }

    // MARK: Internal

    var isEnabled = false
    var starCount: Int64 = 0
    private(set) var maximumStarCount: Int64 = 10000
    private(set) var earningsPercent = 85
    private(set) var publicUsername: String?
    /// For Telegram's dollar estimate under the price.
    private(set) var dollarRate: Double?

    /// Telegram's value beside Direct Messages: Off, Free, or the price.
    var summary: String {
        guard original.isEnabled else { return String(localized: .directMessagesOff) }
        return original.starCount > 0
            ? String(localized: .starPriceStars(Int(original.starCount)))
            : String(localized: .directMessagesFree)
    }

    func load() async {
        guard case .chatTypeSupergroup(let type) = try? await service.getChat(chatId: chatId).type,
              let group = try? await service.getSupergroup(supergroupId: type.supergroupId),
              let full = try? await service.getSupergroupFullInfo(supergroupId: type.supergroupId)
        else { return }
        publicUsername = group.usernames?.activeUsernames.first
        isEnabled = group.hasDirectMessagesGroup
        if full.directMessagesChatId != 0,
           case .chatTypeSupergroup(let messagesType) = try? await service.getChat(chatId: full.directMessagesChatId)
            .type,
           let messagesGroup = try? await service.getSupergroup(supergroupId: messagesType.supergroupId)
        {
            starCount = messagesGroup.paidMessageStarCount
        }
        original = (isEnabled, starCount)
        if case .optionValueInteger(let value) = try? await service.getOption(name: "paid_message_star_count_max") {
            maximumStarCount = max(1, value.value.rawValue)
        }
        if case .optionValueInteger(let value) = try? await service.getOption(name: "paid_message_earnings_per_mille") {
            earningsPercent = Int(value.value.rawValue) / 10
        }
        dollarRate = await TelegramStarPriceScale.dollarRate(service: service)
    }

    /// Sends the setting if it changed.
    func apply() async throws {
        let count = isEnabled ? min(max(0, starCount), maximumStarCount) : 0
        guard isEnabled != original.isEnabled || (isEnabled && count != original.starCount) else { return }
        _ = try await service.setChatDirectMessagesGroup(
            chatId: chatId,
            isEnabled: isEnabled,
            paidMessageStarCount: count,
        )
        original = (isEnabled, count)
    }

    // MARK: Private

    private let chatId: Int64
    private let service: any TelegramService
    private var original = (isEnabled: false, starCount: Int64(0))
}
