// TelegramOldChats.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

// MARK: - TelegramOldChats

/// Telegram's Limit Reached screen: the user is in too many groups and channels, so it lists the
/// most inactive ones to leave.
@MainActor
@Observable final class TelegramOldChats {
    // MARK: Lifecycle

    init(intent: Intent, service: any TelegramService) {
        self.intent = intent
        self.service = service
    }

    // MARK: Internal

    /// What the user was doing when they hit the limit, which Telegram's text names.
    enum Intent {
        case join
        case create
        case upgrade
    }

    struct Row: Identifiable {
        let id: Int64
        let title: String
        let isChannel: Bool
        let memberCount: Int
        /// The last message's date, or nil when there's none.
        let lastActivity: Foundation.Date?
    }

    let intent: Intent

    private(set) var rows = [Row]()
    private(set) var isLoaded = false
    var selected = Set<Int64>()

    /// Telegram's text above the list.
    var text: String {
        let count = max(isPremium ? premiumLimit : limit, rows.count)
        if isPremium {
            return switch intent {
            case .create: String(localized: .oldChatsCreateFinalText(premiumLimit))
            case .upgrade: String(localized: .oldChatsUpgradeFinalText(premiumLimit))
            case .join: String(localized: .oldChatsJoinFinalText(premiumLimit))
            }
        }
        if isPremiumDisabled {
            return switch intent {
            case .create: String(localized: .oldChatsCreateNoPremiumText(premiumLimit))
            case .upgrade: String(localized: .oldChatsUpgradeNoPremiumText(premiumLimit))
            case .join: String(localized: .oldChatsJoinNoPremiumText(count))
            }
        }
        return switch intent {
        case .create: String(localized: .oldChatsCreateText(count, premiumLimit))
        case .upgrade: String(localized: .oldChatsUpgradeText(count, premiumLimit))
        case .join: String(localized: .oldChatsJoinText(count, premiumLimit))
        }
    }

    /// Whether an error is TDLib's for being in too many groups and channels.
    static func isTooManyChats(_ error: any Swift.Error) -> Bool {
        (error as? TDLibKit.Error)?.message == "CHANNELS_TOO_MUCH"
    }

    func load() async throws {
        if let limits = try? await service.getPremiumLimit(limitType: .premiumLimitTypeSupergroupCount) {
            limit = limits.defaultValue
            premiumLimit = limits.premiumValue
        }
        isPremium = await (try? service.getMe())?.isPremium ?? false
        if case .jsonValueObject(let config) = try? await service.getApplicationConfig(),
           case .jsonValueBoolean(let value) = config.members
            .first(where: { $0.key == "premium_purchase_blocked" })?
            .value
        {
            isPremiumDisabled = value.value
        }
        var found = [Row]()
        for chatId in try await service.getInactiveSupergroupChats().chatIds {
            guard let chat = try? await service.getChat(chatId: chatId),
                  case .chatTypeSupergroup(let type) = chat.type
            else { continue }
            let group = try? await service.getSupergroup(supergroupId: type.supergroupId)
            found.append(Row(
                id: chat.id,
                title: chat.title,
                isChannel: type.isChannel,
                memberCount: group?.memberCount ?? 0,
                lastActivity: chat.lastMessage.map { Foundation.Date(timeIntervalSince1970: TimeInterval($0.date)) },
            ))
        }
        rows = found
        isLoaded = true
    }

    /// Leaves the picked groups and channels. Each one left is unpicked, so trying again after an
    /// error only leaves the rest.
    func leaveSelected() async throws {
        for chatId in selected {
            _ = try await service.leaveChat(chatId: chatId)
            selected.remove(chatId)
            rows.removeAll { $0.id == chatId }
        }
    }

    // MARK: Private

    private let service: any TelegramService
    private var limit = 500
    private var premiumLimit = 1000
    private var isPremium = false
    private var isPremiumDisabled = false
}

// MARK: Identifiable

extension TelegramOldChats: Identifiable {}
