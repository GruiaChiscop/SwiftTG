// TelegramDiscussionGroup.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// A channel's discussion group, or a group's linked channel, like Telegram-iOS's Discussion
/// screen. Linking and unlinking apply at once.
@MainActor @Observable final class TelegramDiscussionGroup {
    // MARK: Lifecycle

    init(chatId: Int64, isChannel: Bool, linkedChatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.isChannel = isChannel
        self.linkedChatId = linkedChatId
        self.service = service
    }

    // MARK: Internal

    enum LinkError: Swift.Error {
        /// The group hides its history from new members, so subscribers couldn't read it. Link
        /// this group again, which may now be a supergroup, making its history visible.
        case historyHidden(TelegramDiscussionChat)
    }

    let chatId: Int64
    let isChannel: Bool

    private(set) var linkedChatId: Int64
    private(set) var linkedChat: TelegramDiscussionChat?
    /// The groups a channel can link, once loaded.
    private(set) var suitableChats: [TelegramDiscussionChat]?
    private(set) var isWorking = false

    func load() async throws {
        if linkedChatId != 0 {
            linkedChat = try await discussionChat(chatId: linkedChatId)
        } else if isChannel {
            let chats = try await service.getSuitableDiscussionChats()
            var loaded = [TelegramDiscussionChat]()
            for id in chats.chatIds {
                if let chat = try? await discussionChat(chatId: id) {
                    loaded.append(chat)
                }
            }
            suitableChats = loaded
        }
    }

    /// Links a group to the channel, as Telegram does: a basic group becomes a supergroup first,
    /// and a group whose history is hidden from new members throws until it may be made visible.
    func link(_ group: TelegramDiscussionChat, makingHistoryVisible: Bool) async throws {
        isWorking = true
        defer { isWorking = false }
        var groupId = group.id
        if group.isBasicGroup {
            groupId = try await service.upgradeBasicGroupChatToSupergroupChat(chatId: groupId).id
            // The basic group is gone, so a later try has to use the supergroup.
            if let upgraded = try? await discussionChat(chatId: groupId),
               let index = suitableChats?.firstIndex(where: { $0.id == group.id })
            {
                suitableChats?[index] = upgraded
            }
        }
        if let supergroupId = try await supergroupId(chatId: groupId),
           try await !service.getSupergroupFullInfo(supergroupId: supergroupId).isAllHistoryAvailable
        {
            guard makingHistoryVisible else {
                throw try await LinkError.historyHidden(discussionChat(chatId: groupId))
            }
            _ = try await service.toggleSupergroupIsAllHistoryAvailable(
                isAllHistoryAvailable: true,
                supergroupId: supergroupId,
            )
        }
        _ = try await service.setChatDiscussionGroup(chatId: chatId, discussionChatId: groupId)
        linkedChatId = groupId
        linkedChat = try? await discussionChat(chatId: groupId)
    }

    /// Creates a group and links it, like Telegram's Create New Group. A new group has no
    /// history to hide, so it's made visible to new members as a discussion group needs.
    func createAndLink(title: String, photoData: Data?, messageAutoDeleteTime: Int) async throws {
        isWorking = true
        defer { isWorking = false }
        let chat = try await service.createNewSupergroupChat(
            description: "",
            forImport: false,
            isChannel: false,
            isForum: false,
            location: nil,
            messageAutoDeleteTime: messageAutoDeleteTime,
            title: title,
        )
        if let photoData {
            await telegramUploadChatPhoto(photoData, chatId: chat.id, service: service)
        }
        try await link(discussionChat(chatId: chat.id), makingHistoryVisible: true)
    }

    /// The user's default auto-delete time for new chats, in seconds; 0 if off or unknown.
    func defaultAutoDeleteTime() async -> Int {
        await (try? service.getDefaultMessageAutoDeleteTime().time) ?? 0
    }

    /// Unlinks the group from its channel, from either side.
    func unlink() async throws {
        isWorking = true
        defer { isWorking = false }
        let channelId = isChannel ? chatId : linkedChatId
        _ = try await service.setChatDiscussionGroup(chatId: channelId, discussionChatId: 0)
        linkedChatId = 0
        linkedChat = nil
        // Unlinked either way; a list that fails to load shows as unavailable. A group's screen
        // closes instead, as Telegram's does.
        if isChannel {
            try? await load()
        }
    }

    /// Telegram's Limit Reached screen, for when creating or upgrading a group failed for being in
    /// too many chats.
    func oldChats(intent: TelegramOldChats.Intent) -> TelegramOldChats {
        TelegramOldChats(intent: intent, service: service)
    }

    // MARK: Private

    private let service: any TelegramService

    private func supergroupId(chatId: Int64) async throws -> Int64? {
        guard case .chatTypeSupergroup(let type) = try await service.getChat(chatId: chatId).type else { return nil }
        return type.supergroupId
    }

    private func discussionChat(chatId: Int64) async throws -> TelegramDiscussionChat {
        let chat = try await service.getChat(chatId: chatId)
        switch chat.type {
        case .chatTypeSupergroup(let type):
            let group = try await service.getSupergroup(supergroupId: type.supergroupId)
            return TelegramDiscussionChat(
                id: chat.id,
                title: chat.title,
                username: group.usernames?.activeUsernames.first,
                isChannel: group.isChannel,
                isBasicGroup: false,
                isForum: group.isForum,
            )
        default:
            return TelegramDiscussionChat(
                id: chat.id,
                title: chat.title,
                username: nil,
                isChannel: false,
                isBasicGroup: true,
                isForum: false,
            )
        }
    }
}
