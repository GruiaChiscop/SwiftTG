// TelegramCommunityEditor.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

// MARK: - TelegramCommunityEditState

/// The settings a group or channel's Edit screen changes, kept as a draft until Done.
struct TelegramCommunityEditState: Equatable {
    var title = ""
    var description = ""
    var isPublic = false
    var username = ""
    var isAllHistoryAvailable = false
    var isForum = false
    var signMessages = false
    var hasProtectedContent = false
    var reactions = TelegramReactionSettings()
    var permissions = TelegramMemberPermissions()
    /// In seconds; 0 is off.
    var slowModeDelay = 0
}

// MARK: - TelegramCommunityEditor

/// Loads a group or channel's editable settings and applies the changed ones on Done, like the
/// Edit screen of Telegram-iOS. Which settings show follows Telegram's rules: the type, topics
/// and deletion are the creator's; chat history, permissions and slow mode need the right to ban
/// members.
@MainActor @Observable final class TelegramCommunityEditor {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
    }

    // MARK: Internal

    enum UsernameCheck: Equatable {
        case checking
        case available
        case tooShort
        case invalid
        case taken
        case tooManyPublic
    }

    static let minimumUsernameLength = 5
    /// The slow mode delays Telegram accepts, in seconds.
    static let slowModeDelays = [0, 5, 10, 30, 60, 300, 900, 3600]

    let chatId: Int64

    private(set) var isLoaded = false
    private(set) var isChannel = false
    /// Nil for a basic group: its type, history and topics only change after an upgrade to a
    /// supergroup, which this screen doesn't do yet.
    private(set) var supergroupId: Int64?
    private(set) var isCreator = false
    private(set) var canChangeInfo = false
    private(set) var canRestrictMembers = false
    private(set) var canInviteUsers = false
    private(set) var canPinMessages = false
    private(set) var canManageTags = false
    private(set) var canManageTopics = false
    private(set) var hasLinkedChat = false
    /// The channel's discussion group, or the group's channel; 0 when none.
    private(set) var linkedChatId: Int64 = 0
    private(set) var linkedChatTitle: String?
    private(set) var pendingJoinRequestCount = 0
    /// The saved public username, which Telegram shows as the main link instead of the private one.
    private(set) var publicUsername: String?
    private(set) var isAdministrator = false
    /// Whether a channel can turn on paid reactions.
    private(set) var canEnablePaidReactions = false
    private(set) var inviteLink: String?
    private(set) var isSaving = false
    private(set) var usernameCheck: UsernameCheck?

    var draft = TelegramCommunityEditState()
    var pendingPhotoData: Data?

    var canEditInfo: Bool { canChangeInfo }
    var canEditType: Bool { supergroupId != nil && isCreator }
    var canEditHistory: Bool {
        supergroupId != nil && !isChannel && (isCreator || canRestrictMembers)
            && !draft.isPublic && !hasLinkedChat && !draft.isForum
    }

    var canEditTopics: Bool { supergroupId != nil && !isChannel && isCreator && !hasLinkedChat }
    var canEditSignMessages: Bool { supergroupId != nil && isChannel && canChangeInfo }
    var canDelete: Bool { isCreator }
    var canEditReactions: Bool { canChangeInfo }
    /// A channel picks its discussion group; a linked group can only unlink its channel.
    var canEditDiscussion: Bool {
        supergroupId != nil && canChangeInfo && (isChannel || hasLinkedChat)
    }

    /// Invite links and join requests are for the owner and admins who can add people.
    var canManageInviteLinks: Bool { isCreator || (isAdministrator && canInviteUsers) }
    var canEditPermissions: Bool { !isChannel && canRestrictMembers }
    /// Basic groups have no slow mode until they become supergroups.
    var canEditSlowMode: Bool { canEditPermissions && supergroupId != nil }
    /// Telegram keeps pinning and info changes to admins in public and discussion groups.
    var locksAdminPermissions: Bool { draft.isPublic || hasLinkedChat }

    var hasChanges: Bool { draft != original || pendingPhotoData != nil }

    var canSave: Bool {
        guard !isSaving, !trimmedTitle.isEmpty else { return false }
        guard draft.isPublic, !keepsOriginalUsername else { return true }
        return usernameCheck == .available
    }

    func load() async throws {
        let chat = try await service.getChat(chatId: chatId)
        var state = TelegramCommunityEditState()
        state.title = chat.title
        state.hasProtectedContent = chat.hasProtectedContent
        state.permissions = TelegramMemberPermissions(chat.permissions)
        state.reactions = TelegramReactionSettings(chat.availableReactions)
        pendingJoinRequestCount = chat.pendingJoinRequests?.totalCount ?? 0
        switch chat.type {
        case .chatTypeSupergroup(let type):
            let group = try await service.getSupergroup(supergroupId: type.supergroupId)
            let full = try await service.getSupergroupFullInfo(supergroupId: type.supergroupId)
            supergroupId = type.supergroupId
            isChannel = group.isChannel
            applyStatus(group.status)
            hasLinkedChat = group.hasLinkedChat
            linkedChatId = full.linkedChatId
            if full.linkedChatId != 0 {
                linkedChatTitle = try? await service.getChat(chatId: full.linkedChatId).title
            }
            hasForumTabs = group.hasForumTabs
            showsMessageSender = group.showMessageSender
            inviteLink = full.inviteLink?.inviteLink
            canEnablePaidReactions = full.canEnablePaidReaction
            state.description = full.description
            state.isPublic = !(group.usernames?.activeUsernames.isEmpty ?? true)
            state.username = group.usernames?.editableUsername ?? ""
            publicUsername = group.usernames?.activeUsernames.first
            state.isAllHistoryAvailable = full.isAllHistoryAvailable
            state.isForum = group.isForum
            state.signMessages = group.signMessages
            state.slowModeDelay = full.slowModeDelay
        case .chatTypeBasicGroup(let type):
            let group = try await service.getBasicGroup(basicGroupId: type.basicGroupId)
            let full = try await service.getBasicGroupFullInfo(basicGroupId: type.basicGroupId)
            applyStatus(group.status)
            inviteLink = full.inviteLink?.inviteLink
            state.description = full.description
        case .chatTypePrivate, .chatTypeSecret:
            return
        }
        original = state
        draft = state
        isLoaded = true
    }

    /// Gives the reaction settings Telegram's list of emoji reactions, which isn't a change.
    func setActiveReactionEmojis(_ emojis: [String]) {
        original.reactions.activeEmojis = emojis
        draft.reactions.activeEmojis = emojis
    }

    /// Records a discussion group linked or unlinked on its own screen, which applies at once.
    func setLinkedChat(_ chat: TelegramDiscussionChat?) {
        linkedChatId = chat?.id ?? 0
        linkedChatTitle = chat?.title
        hasLinkedChat = chat != nil
    }

    /// Checks the typed public link with Telegram. Call it after the typing settles.
    func checkUsername() async {
        let username = trimmedUsername
        guard draft.isPublic, !keepsOriginalUsername, !username.isEmpty else {
            usernameCheck = nil
            return
        }
        guard username.count >= Self.minimumUsernameLength else {
            usernameCheck = .tooShort
            return
        }
        usernameCheck = .checking
        let result = try? await service.checkChatUsername(chatId: chatId, username: username)
        guard !Task.isCancelled, username == trimmedUsername else { return }
        usernameCheck =
            switch result {
            case .checkChatUsernameResultOk: .available
            case .checkChatUsernameResultUsernameOccupied, .checkChatUsernameResultUsernamePurchasable: .taken
            case .checkChatUsernameResultPublicChatsTooMany: .tooManyPublic
            case .checkChatUsernameResultPublicGroupsUnavailable, .checkChatUsernameResultUsernameInvalid: .invalid
            case nil: nil
            }
    }

    /// Applies each changed setting in turn. A failure leaves the ones already applied saved, so
    /// trying again only repeats what's left.
    func save() async throws {
        isSaving = true
        defer { isSaving = false }

        let title = trimmedTitle
        if title != original.title {
            _ = try await service.setChatTitle(chatId: chatId, title: title)
            original.title = title
            draft.title = title
        }
        let description = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if description != original.description {
            _ = try await service.setChatDescription(chatId: chatId, description: description)
            original.description = description
            draft.description = description
        }
        if let pendingPhotoData {
            await telegramUploadChatPhoto(pendingPhotoData, chatId: chatId, service: service)
            self.pendingPhotoData = nil
        }
        if let supergroupId {
            try await saveSupergroupSettings(supergroupId: supergroupId)
        }
        if draft.hasProtectedContent != original.hasProtectedContent {
            _ = try await service.toggleChatHasProtectedContent(
                chatId: chatId,
                hasProtectedContent: draft.hasProtectedContent,
            )
            original.hasProtectedContent = draft.hasProtectedContent
        }
        if canEditReactions, draft.reactions != original.reactions {
            _ = try await service.setChatAvailableReactions(
                chatId: chatId,
                availableReactions: draft.reactions.chatAvailableReactions(),
            )
            original.reactions = draft.reactions
        }
        try await savePermissions()
    }

    // MARK: Private

    private let service: any TelegramService
    private var original = TelegramCommunityEditState()
    private var hasForumTabs = false
    private var showsMessageSender = false

    private var trimmedTitle: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedUsername: String { draft.username.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var keepsOriginalUsername: Bool { original.isPublic && trimmedUsername == original.username }

    private func applyStatus(_ status: ChatMemberStatus) {
        isCreator = telegramIsChatCreator(status)
        canChangeInfo = telegramCanChangeInfo(status)
        canRestrictMembers = telegramCanRestrictMembers(status)
        isAdministrator = telegramIsChatAdministrator(status)
        switch status {
        case .chatMemberStatusCreator:
            canInviteUsers = true
            canPinMessages = true
            canManageTags = true
            canManageTopics = true
        case .chatMemberStatusAdministrator(let value):
            canInviteUsers = value.rights.canInviteUsers
            canPinMessages = value.rights.canPinMessages
            canManageTags = value.rights.canManageTags
            canManageTopics = value.rights.canManageTopics
        case .chatMemberStatusBanned, .chatMemberStatusLeft, .chatMemberStatusMember, .chatMemberStatusRestricted:
            canInviteUsers = false
            canPinMessages = false
            canManageTags = false
            canManageTopics = false
        }
    }

    private func savePermissions() async throws {
        guard canEditPermissions else { return }
        var permissions = draft.permissions
        if locksAdminPermissions {
            permissions.pinsMessages = original.permissions.pinsMessages
            permissions.changesInfo = original.permissions.changesInfo
        }
        if permissions != original.permissions {
            _ = try await service.setChatPermissions(chatId: chatId, permissions: permissions.chatPermissions)
            original.permissions = permissions
        }
        if canEditSlowMode, draft.slowModeDelay != original.slowModeDelay {
            _ = try await service.setChatSlowModeDelay(chatId: chatId, slowModeDelay: draft.slowModeDelay)
            original.slowModeDelay = draft.slowModeDelay
        }
    }

    private func saveSupergroupSettings(supergroupId: Int64) async throws {
        let username = trimmedUsername
        if draft.isPublic != original.isPublic || (draft.isPublic && username != original.username) {
            _ = try await service.setSupergroupUsername(
                supergroupId: supergroupId,
                username: draft.isPublic ? username : "",
            )
            original.isPublic = draft.isPublic
            original.username = draft.isPublic ? username : original.username
            draft.username = original.username
            usernameCheck = nil
        }
        if canEditHistory, draft.isAllHistoryAvailable != original.isAllHistoryAvailable {
            _ = try await service.toggleSupergroupIsAllHistoryAvailable(
                isAllHistoryAvailable: draft.isAllHistoryAvailable,
                supergroupId: supergroupId,
            )
            original.isAllHistoryAvailable = draft.isAllHistoryAvailable
        }
        if draft.isForum != original.isForum {
            _ = try await service.toggleSupergroupIsForum(
                hasForumTabs: hasForumTabs,
                isForum: draft.isForum,
                supergroupId: supergroupId,
            )
            original.isForum = draft.isForum
        }
        if draft.signMessages != original.signMessages {
            _ = try await service.toggleSupergroupSignMessages(
                showMessageSender: showsMessageSender,
                signMessages: draft.signMessages,
                supergroupId: supergroupId,
            )
            original.signMessages = draft.signMessages
        }
    }
}
