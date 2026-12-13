// TelegramPublicLinksLimit.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

// MARK: - TelegramPublicLinksLimit

/// Telegram's Limit Reached screen for public links: the user owns too many public groups and
/// channels, so it lists them to revoke one's link.
@MainActor
@Observable final class TelegramPublicLinksLimit {
    // MARK: Lifecycle

    init(service: any TelegramService) {
        self.service = service
    }

    // MARK: Internal

    struct Row: Identifiable {
        let id: Int64
        let title: String
        let username: String
        let supergroupId: Int64
        let date: Int
    }

    private(set) var rows = [Row]()
    private(set) var isLoaded = false

    /// Telegram's text above the list.
    var text: String {
        if rows.count >= premiumLimit {
            return String(localized: .publicLinksLimitFinalText)
        }
        if isPremiumDisabled {
            return String(localized: .publicLinksLimitNoPremiumText)
        }
        return String(localized: .publicLinksLimitText(premiumLimit))
    }

    /// Whether an error is TDLib's for owning too many public groups and channels.
    static func isTooManyPublicLinks(_ error: any Swift.Error) -> Bool {
        (error as? TDLibKit.Error)?.message == "CHANNELS_ADMIN_PUBLIC_TOO_MUCH"
    }

    func load() async throws {
        if let limits = try? await service.getPremiumLimit(limitType: .premiumLimitTypeCreatedPublicChatCount) {
            premiumLimit = limits.premiumValue
        }
        if case .jsonValueObject(let config) = try? await service.getApplicationConfig(),
           case .jsonValueBoolean(let value) = config.members
            .first(where: { $0.key == "premium_purchase_blocked" })?
            .value
        {
            isPremiumDisabled = value.value
        }
        var found = [Row]()
        for chatId in try await service.getCreatedPublicChats(type: .publicChatTypeHasUsername).chatIds {
            guard let chat = try? await service.getChat(chatId: chatId),
                  case .chatTypeSupergroup(let type) = chat.type,
                  let group = try? await service.getSupergroup(supergroupId: type.supergroupId)
            else { continue }
            found.append(Row(
                id: chat.id,
                title: chat.title,
                username: group.usernames?.activeUsernames.first ?? "",
                supergroupId: type.supergroupId,
                date: group.date,
            ))
        }
        // Like Telegram, the newest first.
        rows = found.sorted { $0.date > $1.date }
        isLoaded = true
    }

    /// Removes a group or channel's public link, like Telegram's Delete on its row.
    func revoke(_ row: Row) async throws {
        _ = try await service.setSupergroupUsername(supergroupId: row.supergroupId, username: "")
        rows.removeAll { $0.id == row.id }
    }

    // MARK: Private

    private let service: any TelegramService
    private var premiumLimit = 20
    private var isPremiumDisabled = false
}

// MARK: Identifiable

extension TelegramPublicLinksLimit: Identifiable {}
