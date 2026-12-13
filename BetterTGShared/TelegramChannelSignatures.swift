// TelegramChannelSignatures.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// A channel's Sign Messages and Show Authors' Profiles switches, which Telegram keeps at the
/// bottom of the Administrators list for admins who can post. Each change applies at once.
@MainActor @Observable final class TelegramChannelSignatures {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
    }

    // MARK: Internal

    private(set) var isAvailable = false
    var signMessages = false
    var showsAuthorProfiles = false

    func load() async {
        guard case .chatTypeSupergroup(let type) = try? await service.getChat(chatId: chatId).type,
              let group = try? await service.getSupergroup(supergroupId: type.supergroupId),
              group.isChannel
        else { return }
        supergroupId = type.supergroupId
        signMessages = group.signMessages
        showsAuthorProfiles = group.showMessageSender
        applied = (signMessages, showsAuthorProfiles)
        isAvailable = switch group.status {
        case .chatMemberStatusCreator: true
        case .chatMemberStatusAdministrator(let value): value.rights.canPostMessages
        default: false
        }
    }

    /// Sends the switches as they are now; puts them back if Telegram refuses.
    func apply() async throws {
        guard let supergroupId, (signMessages, showsAuthorProfiles) != applied else { return }
        // Profiles only show on signed messages, so turning signatures off turns them off too.
        if !signMessages {
            showsAuthorProfiles = false
        }
        let showsProfiles = showsAuthorProfiles
        let previous = applied
        applied = (signMessages, showsProfiles)
        do {
            _ = try await service.toggleSupergroupSignMessages(
                showMessageSender: showsProfiles,
                signMessages: signMessages,
                supergroupId: supergroupId,
            )
        } catch {
            applied = previous
            signMessages = previous.0
            showsAuthorProfiles = previous.1
            throw error
        }
    }

    // MARK: Private

    private let chatId: Int64
    private let service: any TelegramService
    private var supergroupId: Int64?
    private var applied = (false, false)
}
