// RootVM.swift

import Combine
import SwiftUI
import TDLibKit

// MARK: - Route

enum Route: Hashable {
    case customChat(
        CustomChat,
        messageId: Int64? = nil,
        messageTopic: MessageTopic? = nil,
        movesAccessibilityFocus: Bool = false,
    )
    case archive(CustomFolder)

    // MARK: Internal

    static func == (lhs: Route, rhs: Route) -> Bool {
        switch (lhs, rhs) {
        case (
            .customChat(let lhsChat, let lhsMessageId, let lhsMessageTopic, let lhsMovesFocus),
            .customChat(let rhsChat, let rhsMessageId, let rhsMessageTopic, let rhsMovesFocus),
        ):
            lhsChat.id == rhsChat.id
                && lhsMessageId == rhsMessageId
                && lhsMessageTopic == rhsMessageTopic
                && lhsMovesFocus == rhsMovesFocus
        case (.archive(let lhsFolder), .archive(let rhsFolder)):
            lhsFolder.id == rhsFolder.id
        default:
            false
        }
    }

    func hash(into hasher: inout Hasher) {
        switch self {
        case .customChat(let customChat, let messageId, let messageTopic, let movesAccessibilityFocus):
            hasher.combine("customChat")
            hasher.combine(customChat.id)
            hasher.combine(messageId)
            hasher.combine(messageTopic)
            hasher.combine(movesAccessibilityFocus)
        case .archive(let customFolder):
            hasher.combine("archive")
            hasher.combine(customFolder.id)
        }
    }
}

// MARK: - ChatListLoadKey

struct ChatListLoadKey: Hashable, Sendable {
    // MARK: Lifecycle

    init(chatId: Int64, list: ChatList) {
        self.chatId = chatId
        self.listKey =
            switch list {
            case .chatListMain: .main
            case .chatListArchive: .archive
            case .chatListFolder(let folder): .folder(folder.chatFolderId)
            }
    }

    // MARK: Internal

    enum ListKey: Hashable, Sendable {
        case main
        case archive
        case folder(Int)
    }

    let chatId: Int64
    let listKey: ListKey
}

// MARK: - TelegramVisibleConversation

struct TelegramVisibleConversation: Equatable {
    let presentationId: UUID
    let chatId: Int64
    let topic: MessageTopic?
}

// MARK: - RootVM

@MainActor @Observable final class RootVM {
    // MARK: Lifecycle

    init(service: any TelegramService = TDLib.shared.service) {
        self.service = service
        setPublishers()
        bootstrapChatListsIfReady()
        // `authorizationStatePublisher` doesn't replay, so a model created for an account that is
        // already logged in (an account switch) would otherwise never see `Ready`.
        Task { [weak self, service] in
            guard case .authorizationStateReady? = try? await service.getAuthorizationState() else { return }
            self?.handleAuthorizationReady()
        }
    }
    
    // MARK: Internal

    /// Replaced by `TelegramAccounts.switchTo(_:)`; `RootView` is rebuilt right after.
    @ObservationIgnored static var shared = RootVM()
    
    var path = [Route]()
    var confirmChatClearHistory = ConfirmChatClearHistory(chat: nil, show: false)
    var confirmChatDelete = ConfirmChatDelete(chat: nil, show: false)
    var confirmChatLeave = ConfirmChatLeave(chat: nil, isChannel: false, show: false)
    var folders = [CustomFolder]()
    var archive: CustomFolder?
    var currentFolder: Int?
    var query = ""
    var searchChatResults = [CustomChat]()
    var searchGlobalChatResults = [CustomChat]()
    var searchMessageResults = [Message]()
    var searchMessageChatTitles = [Int64: String]()
    var searchResultChatsById = [Int64: CustomChat]()
    var isSearching = false
    var deepLinkErrorMessage: String?
    var pendingDeepLinkJoin: TelegramPendingDeepLinkJoin?
    var pendingGroupCallJoin: TelegramPendingGroupCallJoin?
    var pendingVideoChatJoin: TelegramPendingVideoChatJoin?
    var inAppNotificationBanner: TelegramInAppNotificationBanner?
    var unconfirmedSession: UnconfirmedSession?
    var unconfirmedSessionActionError: String?
    var showsDeniedSessionNotice = false
    var isProcessingUnconfirmedSession = false
    @ObservationIgnored var cancellables = Set<AnyCancellable>()
    /// `Ready` can arrive both from the publisher and from the one-shot check in `init`.
    @ObservationIgnored var didHandleAuthorizationReady = false
    @ObservationIgnored let service: any TelegramService
    @ObservationIgnored var appliedChatListVersion: UInt64?
    @ObservationIgnored var latestChatListSnapshot = ChatListSnapshot.empty
    @ObservationIgnored var loadingChatKeys = Set<ChatListLoadKey>()
    @ObservationIgnored var loadingFolderIds = Set<Int>()
    @ObservationIgnored var senderLoadVersions = [ObjectIdentifier: Int64]()
    @ObservationIgnored var chatListBootstrapTask: Task<Void, Never>?
    @ObservationIgnored var didBootstrapChatLists = false
    @ObservationIgnored var searchTask: Task<Void, Never>?
    @ObservationIgnored var searchGeneration: UInt64 = 0
    @ObservationIgnored var pendingNotificationTarget: TelegramNotificationTarget?
    @ObservationIgnored var notificationOpenGeneration: UInt64 = 0
    @ObservationIgnored var shareChatCacheWriteTask: Task<Void, Never>?
    @ObservationIgnored var shareRequestProcessingTask: Task<Void, Never>?
    @ObservationIgnored var pendingInAppNotificationBanners = [TelegramInAppNotificationBanner]()
    @ObservationIgnored var inAppNotificationDismissTask: Task<Void, Never>?
    @ObservationIgnored var visibleConversation: TelegramVisibleConversation?
    /// When the app most recently came to the foreground. In-app notification banners are only shown
    /// for notifications dated after this - on launch/reconnect TDLib replays `updateNotificationGroup`
    /// for every chat that still has pending notifications, and without this gate a whole backlog of
    /// unread chats would banner and play a sound at once. Mirrors Telegram-iOS's
    /// `delayNotificatonsUntil` timestamp suppression. See `handleNotificationGroupUpdate`.
    @ObservationIgnored var notificationBannerActiveSince = Date()

    /// The chat whose message history is actually visible. A forum's topic-list route is not a
    /// visible conversation and must not suppress notifications from every topic in that forum.
    var currentlyOpenChatId: Int64? {
        visibleConversation?.chatId
    }
    
    /// Starts from the last persisted value so a cold launch shows the chats without a login
    /// flash. Only the active account's model persists it: a model left behind by an account
    /// switch can still see its old session log out, and must not flip the new account's UI.
    var loggedIn = UserDefaults.standard.bool(forKey: "loggedIn") {
        didSet {
            guard self === RootVM.shared else { return }
            UserDefaults.standard.set(loggedIn, forKey: "loggedIn")
        }
    }
    
    var mainFolder: CustomFolder? { folders.first(where: { $0.type == .main }) }
    var allChats: [CustomChat] {
        var chats = [CustomChat]()
        if let archive {
            chats.append(contentsOf: archive.chats)
        }
        if let mainFolder {
            chats.append(contentsOf: mainFolder.chats)
        }
        return chats
    }

    func navigate(to route: Route) {
        path.append(route)
    }

    /// Like Telegram after a basic group becomes a supergroup: the old chat's screen is replaced
    /// by the new one, and Chat Info closes, so leaving the settings lands in the chat.
    func replaceUpgradedChat(_ oldChatId: Int64, with newChatId: Int64) async {
        guard let customChat = await getCustomChat(from: newChatId),
              let index = path.lastIndex(where: { route in
                  if case .customChat(let chat, _, _, _) = route {
                      chat.chat.id == oldChatId
                  } else {
                      false
                  }
              })
        else { return }
        path[index] = .customChat(customChat)
    }

    /// Like Telegram after topics are turned on or off: the open chat becomes its topic list, or
    /// the topic list becomes the chat. That closes Chat Info, which was opened from the chat.
    func refreshTopics(chatId: Int64) async {
        let customChat = path.lazy
            .compactMap { route -> CustomChat? in
                if case .customChat(let chat, _, _, _) = route, chat.chat.id == chatId {
                    chat
                } else {
                    nil
                }
            }
            .last
        guard let customChat, case .supergroup(let supergroup) = customChat.type,
              let updated = try? await service.getSupergroup(supergroupId: supergroup.id),
              updated.isForum != supergroup.isForum
        else { return }
        customChat.type = .supergroup(updated)
    }

    func presentConversation(_ conversation: TelegramVisibleConversation) {
        visibleConversation = conversation
    }

    func dismissConversation(presentationId: UUID) {
        guard visibleConversation?.presentationId == presentationId else { return }
        visibleConversation = nil
    }

    /// Drives TDLib's `"online"` option from the app's foreground state. Without this the server
    /// never spontaneously pushes peers' `updateUserStatus`, so an open chat shows a stale
    /// "last seen" until some other traffic (like sending a message) drags a fresh status along.
    /// Wired to `scenePhase` in `BetterTGApp` and re-asserted after login in `RootView`.
    func updateOnlinePresence(active: Bool) {
        guard loggedIn else { return }
        Task { await telegramSetOnlinePresence(active, service: service) }
    }

    func getCustomChat(from id: Int64, for chatList: ChatList) async -> CustomChat? {
        guard let chat = try? await service.getChat(chatId: id),
              let position = chat.positions.first(chatList) else { return nil }
        return await makeCustomChat(from: chat, position: position)
    }

    func getCustomChat(from id: Int64) async -> CustomChat? {
        if let existing = folders.lazy.flatMap(\.chats).first(where: { $0.chat.id == id })
            ?? archive?.chats.first(where: { $0.chat.id == id })
        {
            return existing
        }
        guard let chat = try? await service.getChat(chatId: id) else { return nil }
        let position = chat.positions.first ?? ChatPosition(
            isPinned: false,
            list: .chatListMain,
            order: 0,
            source: nil,
        )
        return await makeCustomChat(from: chat, position: position)
    }

    func getPrivateCustomChat(userId: Int64) async -> CustomChat? {
        guard let chat = try? await service.createPrivateChat(force: false, userId: userId) else { return nil }
        return await getCustomChat(from: chat.id)
    }

    func getSenderName(for message: Message?) async -> String? {
        guard let message else { return nil }
        return await TelegramSenderName.displayName(service: service, senderId: message.senderId)
    }
    
    func getCustomFolder(from info: ChatFolderInfo) async -> CustomFolder? {
        guard let folder = try? await service.getChatFolder(chatFolderId: info.id),
              let customChats = await getCustomChats(for: .chatListFolder(.init(chatFolderId: info.id)))
        else { return nil }
        return CustomFolder(
            chats: customChats,
            type: .folder(info, folder),
        )
    }
    
    func getCustomChats(for chatList: ChatList) async -> [CustomChat]? {
        guard let chatIds = try? await service.getChats(chatList: chatList, limit: 200).chatIds else { return nil }
        var customChats = [CustomChat]()
        for chatId in chatIds {
            if let customChat = await getCustomChat(from: chatId, for: chatList) {
                customChats.append(customChat)
            }
        }
        return customChats
    }

    // MARK: Private

    private func makeCustomChat(from chat: Chat, position: ChatPosition) async -> CustomChat? {
        switch chat.type {
        case .chatTypePrivate(let chatTypePrivate):
            guard let user = try? await service.getUser(userId: chatTypePrivate.userId) else { return nil }
            switch user.type {
            case .userTypeRegular:
                return CustomChat(
                    chat: chat,
                    position: position,
                    unreadCount: chat.unreadCount,
                    type: .user(user),
                    lastMessage: chat.lastMessage,
                    draftMessage: chat.draftMessage,
                )
            case .userTypeBot(let userTypeBot):
                return CustomChat(
                    chat: chat,
                    position: position,
                    unreadCount: chat.unreadCount,
                    type: .bot(userTypeBot),
                    lastMessage: chat.lastMessage,
                    draftMessage: chat.draftMessage,
                )
            case .userTypeDeleted, .userTypeUnknown:
                return nil
            }
        case .chatTypeSupergroup(let chatTypeSupergroup):
            guard let supergroup = try? await service.getSupergroup(supergroupId: chatTypeSupergroup.supergroupId)
            else { return nil }
            let senderName: String? =
                if supergroup.isChannel {
                    nil
                } else {
                    await getSenderName(for: chat.lastMessage)
                }
            return CustomChat(
                chat: chat,
                position: position,
                unreadCount: chat.unreadCount,
                type: .supergroup(supergroup),
                lastMessage: chat.lastMessage,
                lastMessageSenderName: senderName,
                draftMessage: chat.draftMessage,
            )
        case .chatTypeBasicGroup(let chatTypeBasicGroup):
            guard let group = try? await service.getBasicGroup(basicGroupId: chatTypeBasicGroup.basicGroupId)
            else { return nil }
            let senderName = await getSenderName(for: chat.lastMessage)
            return CustomChat(
                chat: chat,
                position: position,
                unreadCount: chat.unreadCount,
                type: .group(group),
                lastMessage: chat.lastMessage,
                lastMessageSenderName: senderName,
                draftMessage: chat.draftMessage,
            )
        default:
            return nil
        }
    }
}
