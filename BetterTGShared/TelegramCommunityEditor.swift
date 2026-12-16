// TelegramCommunityEditor.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

// MARK: - TelegramCommunityEditState

/// The settings a group or channel's Edit screen changes. Like Telegram, the name and description
/// wait for Done; the rest apply from their own screens.
struct TelegramCommunityEditState: Equatable {
    var title = ""
    var description = ""
    var isPublic = false
    var username = ""
    var isAllHistoryAvailable = false
    var isForum = false
    /// How topics show for everyone: tabs, or a list.
    var hasForumTabs = true
    var hasAutomaticTranslation = false
    var hasProtectedContent = false
    var reactions = TelegramReactionSettings()
    var permissions = TelegramMemberPermissions()
    /// In seconds; 0 is off.
    var slowModeDelay = 0
    /// Approve New Members: people joining wait for an admin.
    var joinByRequest = false
    /// Who can send messages in a discussion group: only members, or everyone.
    var joinToSendMessages = true
}

// MARK: - TelegramCommunityEditor

/// Loads a group or channel's editable settings and applies them the way Telegram-iOS does: the
/// name and description on Done, everything else as soon as it changes or its screen is done. Which settings show
/// follows Telegram's rules: the type, topics
/// and deletion are the creator's; chat history, permissions and slow mode need the right to ban
/// members.
@MainActor @Observable final class TelegramCommunityEditor {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
        self.directMessages = TelegramChannelDirectMessages(chatId: chatId, service: service)
    }

    // MARK: Internal

    /// Telegram's line under the public link: a reason the name can't be used, or the server's
    /// answer.
    enum UsernameCheck: Equatable {
        case checking
        case available
        case tooShort
        case startsWithNumber
        case startsWithUnderscore
        case endsWithUnderscore
        case invalid
        case taken
        /// Taken, but for sale on Fragment.
        case purchasable
    }

    /// The slow mode delays Telegram accepts, in seconds.
    static let slowModeDelays = [0, 5, 10, 30, 60, 300, 900, 3600]

    /// Changes when a basic group becomes a supergroup.
    private(set) var chatId: Int64
    /// The basic group this editor started on, once it became a supergroup.
    private(set) var upgradedFromChatId: Int64?

    private(set) var isLoaded = false
    private(set) var isChannel = false
    /// Nil for a basic group: its type, history and topics only change after an upgrade to a
    /// supergroup.
    private(set) var supergroupId: Int64?
    private(set) var isCreator = false
    /// The admin right to change info, which Telegram asks for reactions, appearance and the
    /// discussion group.
    private(set) var canChangeInfo = false
    /// Telegram's broader rule for the name, photo and description.
    private(set) var canEditInfo = false
    /// A supergroup made a broadcast group, which has no member permissions.
    private(set) var isBroadcastGroup = false
    private(set) var canRestrictMembers = false
    private(set) var canInviteUsers = false
    private(set) var canPinMessages = false
    private(set) var canManageTags = false
    private(set) var canManageTopics = false
    private(set) var hasLinkedChat = false
    /// The channel's discussion group, or the group's channel; 0 when none.
    private(set) var linkedChatId: Int64 = 0
    /// The linked chat as Telegram's Edit row shows it: its @username, or its name if private.
    private(set) var linkedChatLabel: String?
    private(set) var pendingJoinRequestCount = 0
    /// The saved public username, which Telegram shows as the main link instead of the private one.
    private(set) var publicUsername: String?
    private(set) var isAdministrator = false
    /// Whether a channel can turn on paid reactions.
    private(set) var canEnablePaidReactions = false
    /// The counts Telegram shows next to Members, Administrators and Removed Users.
    private(set) var memberCount = 0
    private(set) var administratorCount = 0
    private(set) var bannedCount = 0
    /// How many working invite links the user has made, shown next to Invite Links.
    private(set) var inviteLinkCount = 0
    private(set) var canViewStatistics = false
    /// Whether people can message the channel, and its chat of those messages.
    private(set) var hasDirectMessages = false
    private(set) var directMessagesChatId: Int64 = 0
    let directMessages: TelegramChannelDirectMessages
    private(set) var isSaving = false
    private(set) var usernameCheck: UsernameCheck?

    var draft = TelegramCommunityEditState()
    /// Telegram's Limit Reached screen, when an upgrade failed for being in too many chats.
    var oldChats: TelegramOldChats?
    private(set) var hasPhoto = false

    /// A location-based group's place. Like Telegram, such a group is always public: its owner
    /// sets only the public link, and it has no history or invite links settings.
    private(set) var location: ChatLocation?

    /// Like Telegram: a channel's admins who can change its info, when Telegram allows programs.
    private(set) var canJoinAffiliatePrograms = false

    /// The bot that approves people joining, which Telegram names under Approve New Members.
    private(set) var guardBot: TelegramChatInfoMember?
    private(set) var guardBotUsername: String?
    /// The public links in Telegram's Links Order list, as saved.
    private(set) var publicLinks = [TelegramPublicLink]()
    /// Whether Approve New Members also changes the existing invite links, as Telegram asks.
    var appliesJoinRequestToInviteLinks = false

    /// Whether there's a change to Approve New Members to save.
    var changesJoinByRequest: Bool { draft.joinByRequest != original.joinByRequest }

    /// Like Telegram, a discussion group's Type screen asks who can send messages.
    var canEditJoinToSend: Bool { supergroupId != nil && !isChannel && hasLinkedChat }
    /// Like Telegram: groups, and channels while private. TDLib can't set it for broadcast groups.
    /// Like Unigram, a basic group's owner sees it too; using it makes the group a supergroup.
    var canEditJoinByRequest: Bool {
        (supergroupId != nil || canEditType) && !isBroadcastGroup && !(isChannel && draft.isPublic)
    }

    /// Like Telegram, Links Order shows when public and there's a link besides the editable one.
    var showsLinksOrder: Bool { draft.isPublic && publicLinks.contains { !$0.isEditable } }

    /// Like Telegram, a basic group's owner sees these too; using them makes it a supergroup.
    var canEditType: Bool { isCreator }
    var canEditHistory: Bool {
        !isChannel && (isCreator || (supergroupId != nil && canRestrictMembers))
            && !draft.isPublic && !hasLinkedChat && !draft.isForum && location == nil
    }

    /// Like Telegram: a supergroup or channel's owner and admins who can change its info.
    var canEditAppearance: Bool { supergroupId != nil && canChangeInfo }
    /// Like Telegram, Appearance is marked Level 1+ until the chat has its first boost level.
    var appearanceNeedsBoost: Bool { boostLevel < 1 }

    /// Auto-Translate and Direct Messages: for a channel's owner and admins who can change its info.
    var canEditChannelExtras: Bool { supergroupId != nil && isChannel && canChangeInfo }

    /// The boost level Auto-Translate needs, while the channel is below it.
    var autoTranslateRequiredLevel: Int? {
        boostLevel >= minimumAutoTranslateLevel ? nil : minimumAutoTranslateLevel
    }

    /// Telegram shows Topics to a group's owner.
    var canEditTopics: Bool { !isChannel && isCreator }

    /// Why Telegram won't open Topics yet: the group is a channel's discussion group, or too small.
    var topicsUnavailableReason: String? {
        if draft.isForum {
            return nil
        }
        if hasLinkedChat {
            return String(localized: .topicsUnavailableDiscussion)
        }
        if memberCount < minimumForumMemberCount {
            return String(localized: .topicsUnavailableMemberCount(minimumForumMemberCount))
        }
        return nil
    }

    var canDelete: Bool { isCreator }
    /// Like Telegram: a basic group's owner and admins; elsewhere admins who can change info.
    var canEditReactions: Bool { supergroupId == nil ? isAdministrator : canChangeInfo }
    /// Members, Administrators, Member Requests, Removed Users and Recent Actions: in groups for
    /// the owner and every admin, in channels for those who can ban.
    var canViewAdminsAndBanned: Bool {
        isChannel ? isAdministrator && canRestrictMembers : isAdministrator
    }

    var canViewRecentActions: Bool { supergroupId != nil && canViewAdminsAndBanned }

    /// Like Telegram: a channel's admins who can change info pick its discussion group; a linked
    /// group's owner and admins who can pin see its channel.
    var canEditDiscussion: Bool {
        guard supergroupId != nil else { return false }
        return isChannel ? canChangeInfo : hasLinkedChat && (isCreator || canPinMessages) && location == nil
    }

    /// Like Telegram: the owner of a private chat, or an admin who can add people. A public
    /// chat's owner shares its public link instead.
    var canManageInviteLinks: Bool {
        isCreator ? publicUsername == nil && location == nil : isAdministrator && canInviteUsers
    }

    /// Like Telegram, broadcast groups have no Permissions row.
    var canEditPermissions: Bool { !isChannel && !isBroadcastGroup && canViewAdminsAndBanned }
    /// Basic groups have no slow mode until they become supergroups.
    var canEditSlowMode: Bool { canEditPermissions && supergroupId != nil }
    /// Telegram keeps pinning and info changes to admins in public and discussion groups.
    var locksAdminPermissions: Bool { draft.isPublic || hasLinkedChat }

    /// Unsaved name or description, the only things Done applies.
    var hasChanges: Bool { draft.title != original.title || draft.description != original.description }
    var hasTypeChanges: Bool {
        draft.isPublic != original.isPublic || (draft.isPublic && trimmedUsername != original.username)
            || draft.hasProtectedContent != original.hasProtectedContent
    }

    var hasReactionChanges: Bool { draft.reactions != original.reactions }

    /// Whether the Type screen's Done can apply: a new public link must be checked first.
    var canApplyType: Bool {
        guard !isSaving else { return false }
        guard draft.isPublic, !keepsOriginalUsername else { return true }
        // Like Telegram, a location-based group may clear its link.
        if location != nil, trimmedUsername.isEmpty {
            return true
        }
        return usernameCheck == .available
    }

    /// The saved name, for Telegram's delete question.
    var savedTitle: String { original.title }

    var canSave: Bool { !isSaving && !trimmedTitle.isEmpty }

    /// Whether Done would set a new public link, which Telegram warns about the first time.
    var setsNewPublicLink: Bool {
        draft.isPublic && !trimmedUsername.isEmpty
            && (!original.isPublic || trimmedUsername != original.username)
    }

    /// Telegram's own check before asking the server, `checkAddressNameFormat`.
    static func usernameFormatIssue(_ username: String) -> UsernameCheck? {
        let length = username.count
        for (index, character) in username.enumerated() {
            if character == "_" {
                if index == 0 {
                    return .startsWithUnderscore
                } else if index == length - 1 {
                    return length < 4 ? .tooShort : .endsWithUnderscore
                }
            }
            if index == 0, character.isASCII, character.isNumber {
                return .startsWithNumber
            }
            guard character.isASCII, character.isLetter || character.isNumber || character == "_" else {
                return .invalid
            }
        }
        return length < 4 ? .tooShort : nil
    }

    /// Like Telegram, after boosting from the boost screen the new level counts at once.
    func refreshBoostLevel() async {
        guard let supergroupId, let group = try? await service.getSupergroup(supergroupId: supergroupId) else { return }
        boostLevel = group.boostLevel
    }

    func applyAutoTranslate() async throws {
        guard let supergroupId else { return }
        try await apply(\.hasAutomaticTranslation) { value in
            _ = try await self.service.toggleSupergroupHasAutomaticTranslation(
                hasAutomaticTranslation: value,
                supergroupId: supergroupId,
            )
        }
    }

    func load() async throws {
        let chat = try await service.getChat(chatId: chatId)
        var state = TelegramCommunityEditState()
        state.title = chat.title
        hasPhoto = chat.photo != nil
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
            applyStatus(group.status, memberPermissions: chat.permissions, isBasicGroup: false)
            isBroadcastGroup = group.isBroadcastGroup
            hasLinkedChat = group.hasLinkedChat
            linkedChatId = full.linkedChatId
            if full.linkedChatId != 0 {
                linkedChatLabel = await chatLabel(chatId: full.linkedChatId)
            }
            state.hasForumTabs = group.hasForumTabs
            state.hasAutomaticTranslation = group.hasAutomaticTranslation
            boostLevel = group.boostLevel
            hasDirectMessages = group.hasDirectMessagesGroup
            directMessagesChatId = full.directMessagesChatId
            canEnablePaidReactions = full.canEnablePaidReaction
            memberCount = full.memberCount
            administratorCount = full.administratorCount
            bannedCount = full.bannedCount
            canViewStatistics = full.canGetStatistics
            state.description = full.description
            location = full.location
            // Like Telegram, a location-based group counts as public even without a link.
            state.isPublic = !(group.usernames?.activeUsernames.isEmpty ?? true) || full.location != nil
            state.username = group.usernames?.editableUsername ?? ""
            publicUsername = group.usernames?.activeUsernames.first
            publicLinks = TelegramPublicLink.links(group.usernames)
            state.isAllHistoryAvailable = full.isAllHistoryAvailable
            state.isForum = group.isForum
            state.slowModeDelay = full.slowModeDelay
            state.joinByRequest = group.joinByRequest
            state.joinToSendMessages = group.joinToSendMessages
            guardBotUserId = full.guardBotUserId
            await loadGuardBot()
        case .chatTypeBasicGroup(let type):
            let group = try await service.getBasicGroup(basicGroupId: type.basicGroupId)
            let full = try await service.getBasicGroupFullInfo(basicGroupId: type.basicGroupId)
            applyStatus(group.status, memberPermissions: chat.permissions, isBasicGroup: true)
            memberCount = group.memberCount
            state.description = full.description
        case .chatTypePrivate, .chatTypeSecret:
            return
        }
        original = state
        draft = state
        if canEditTopics || canEditChannelExtras,
           case .jsonValueObject(let config) = try? await service.getApplicationConfig()
        {
            if case .jsonValueNumber(let value) = config.members
                .first(where: { $0.key == "forum_upgrade_participants_min" })?
                .value
            {
                minimumForumMemberCount = Int(value.value)
            }
            if case .jsonValueNumber(let value) = config.members
                .first(where: { $0.key == "channel_autotranslation_level_min" })?
                .value
            {
                minimumAutoTranslateLevel = Int(value.value)
            }
        }
        if canEditChannelExtras {
            await directMessages.load()
            canJoinAffiliatePrograms = await TelegramAffiliatePrograms.isAllowed(service: service)
        }
        // Approve New Members asks about these links too.
        if canManageInviteLinks || canEditType, let me = try? await service.getMe().id {
            inviteLinkCount = await (try? service.getChatInviteLinks(
                chatId: chatId,
                creatorUserId: me,
                isRevoked: false,
                limit: 1,
                offsetDate: 0,
                offsetInviteLink: "",
            )
            .totalCount) ?? 0
        }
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
        linkedChatLabel = chat.map { $0.username.map { "@\($0)" } ?? $0.title }
        hasLinkedChat = chat != nil
    }

    /// Checks the typed public link with Telegram. Call it after the typing settles.
    func checkUsername() async {
        let username = trimmedUsername
        guard draft.isPublic, !keepsOriginalUsername, !username.isEmpty else {
            usernameCheck = nil
            return
        }
        if let issue = Self.usernameFormatIssue(username) {
            usernameCheck = issue
            return
        }
        usernameCheck = .checking
        // Like Telegram, ask the server once typing pauses.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let result = try? await service.checkChatUsername(chatId: chatId, username: username)
        guard !Task.isCancelled, username == trimmedUsername else { return }
        // Like Telegram, every other answer means the name is invalid.
        usernameCheck =
            switch result {
            case .checkChatUsernameResultOk: .available
            case .checkChatUsernameResultUsernameOccupied: .taken
            case .checkChatUsernameResultUsernamePurchasable: .purchasable
            case .checkChatUsernameResultPublicChatsTooMany, .checkChatUsernameResultPublicGroupsUnavailable,
                 .checkChatUsernameResultUsernameInvalid: .invalid
            case nil: nil
            }
    }

    /// Applies a changed name and description, like Telegram's Done. A failure leaves the ones
    /// already applied saved, so trying again only repeats what's left.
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
    }

    /// Sets a new photo at once, as Telegram does when one is picked.
    func applyPhoto(_ data: Data) async {
        await telegramUploadChatPhoto(data, chatId: chatId, service: service)
        hasPhoto = true
    }

    /// Sets a video as the photo, like Telegram.
    func applyVideo(_ fileURL: URL) async throws {
        _ = try await service.setChatPhoto(
            chatId: chatId,
            photo: .inputChatPhotoAnimation(InputChatPhotoAnimation(
                animation: .inputFileLocal(InputFileLocal(path: fileURL.path)),
                mainFrameTimestamp: 0,
            )),
        )
        hasPhoto = true
    }

    /// Sets an emoji or sticker on a gradient as the photo, like Telegram's Use an Emoji.
    func applyEmojiPhoto(_ photo: InputChatPhoto) async throws {
        _ = try await service.setChatPhoto(chatId: chatId, photo: photo)
        hasPhoto = true
    }

    /// Deletes the photo, like Telegram's Delete Photo.
    func removePhoto() async throws {
        _ = try await service.setChatPhoto(chatId: chatId, photo: nil)
        hasPhoto = false
    }

    /// Applies the Type screen, like its Done in Telegram: the public link, saving content, who can
    /// send messages, then Approve New Members.
    func applyType() async throws {
        isSaving = true
        defer { isSaving = false }
        let username = trimmedUsername
        if draft.isPublic != original.isPublic || (draft.isPublic && username != original.username) {
            let supergroupId = try await supergroupIdUpgrading()
            // Like Telegram, going private also hides the collectible links.
            if !draft.isPublic, publicLinks.contains(where: { $0.isActive && !$0.isEditable }) {
                _ = try await service.disableAllSupergroupUsernames(supergroupId: supergroupId)
            }
            // Like Telegram, there's nothing to clear without an editable username.
            if draft.isPublic || publicLinks.contains(where: \.isEditable) {
                _ = try await service.setSupergroupUsername(
                    supergroupId: supergroupId,
                    username: draft.isPublic ? username : "",
                )
            }
            original.isPublic = draft.isPublic
            original.username = draft.isPublic ? username : original.username
            draft.username = original.username
            usernameCheck = nil
            await reloadPublicLinks()
        }
        if draft.hasProtectedContent != original.hasProtectedContent {
            _ = try await service.toggleChatHasProtectedContent(
                chatId: chatId,
                hasProtectedContent: draft.hasProtectedContent,
            )
            original.hasProtectedContent = draft.hasProtectedContent
        }
        if draft.joinToSendMessages != original.joinToSendMessages, let supergroupId {
            _ = try await service.toggleSupergroupJoinToSendMessages(
                supergroupId: supergroupId,
                joinToSendMessages: draft.joinToSendMessages,
            )
            original.joinToSendMessages = draft.joinToSendMessages
        }
        if changesJoinByRequest {
            let supergroupId = try await supergroupIdUpgrading()
            // Like Telegram, the guard bot stays; it may have changed on its admin screen.
            await reloadJoinRequests()
            _ = try await service.toggleSupergroupJoinByRequest(
                supergroupId: supergroupId,
                joinByRequest: draft.joinByRequest,
                guardBotUserId: guardBotUserId,
                applyToInviteLinks: appliesJoinRequestToInviteLinks,
            )
            original.joinByRequest = draft.joinByRequest
            appliesJoinRequestToInviteLinks = false
        }
    }

    /// Picks up a guard bot changed on its admin screen, which also turns on approving new members.
    func reloadJoinRequests() async {
        guard let supergroupId,
              let group = try? await service.getSupergroup(supergroupId: supergroupId),
              let full = try? await service.getSupergroupFullInfo(supergroupId: supergroupId)
        else { return }
        if !changesJoinByRequest {
            draft.joinByRequest = group.joinByRequest
        }
        original.joinByRequest = group.joinByRequest
        guardBotUserId = full.guardBotUserId
        await loadGuardBot()
    }

    /// Like Telegram, choosing Public first checks the limit on public links, unless the chat is
    /// already public or has a collectible link.
    func canGoPublic() async -> Bool {
        guard !original.isPublic, !publicLinks.contains(where: { !$0.isEditable }) else { return true }
        do {
            _ = try await service.checkCreatedPublicChatsLimit(type: .publicChatTypeHasUsername)
            return true
        } catch {
            return !TelegramPublicLinksLimit.isTooManyPublicLinks(error)
        }
    }

    /// Shows or hides a collectible link on the info page, like Telegram's Activate and Deactivate.
    func setPublicLink(_ link: TelegramPublicLink, isActive: Bool) async throws {
        guard let supergroupId else { return }
        _ = try await service.toggleSupergroupUsernameIsActive(
            supergroupId: supergroupId,
            username: link.username,
            isActive: isActive,
        )
        await reloadPublicLinks()
    }

    /// Reorders the active links, like dragging them in Telegram's Links Order.
    func moveActivePublicLinks(from source: IndexSet, to destination: Int) async throws {
        guard let supergroupId else { return }
        var active = publicLinks.filter(\.isActive)
        let inactive = publicLinks.filter { !$0.isActive }
        active.move(fromOffsets: source, toOffset: destination)
        publicLinks = active + inactive
        do {
            _ = try await service.reorderSupergroupActiveUsernames(
                supergroupId: supergroupId,
                usernames: active.map(\.username),
            )
        } catch {
            await reloadPublicLinks()
            throw error
        }
    }

    /// Leaves the Type screen without applying it, like its back button in Telegram.
    func discardType() {
        draft.isPublic = original.isPublic
        draft.username = original.username
        draft.hasProtectedContent = original.hasProtectedContent
        draft.joinByRequest = original.joinByRequest
        draft.joinToSendMessages = original.joinToSendMessages
        appliesJoinRequestToInviteLinks = false
        usernameCheck = nil
    }

    func applyHistory() async throws {
        guard canEditHistory, draft.isAllHistoryAvailable != original.isAllHistoryAvailable else { return }
        let supergroupId: Int64
        do {
            supergroupId = try await supergroupIdUpgrading()
        } catch {
            // The switch goes back when the group couldn't become a supergroup.
            draft.isAllHistoryAvailable = original.isAllHistoryAvailable
            throw error
        }
        try await apply(\.isAllHistoryAvailable) { value in
            _ = try await self.service.toggleSupergroupIsAllHistoryAvailable(
                isAllHistoryAvailable: value,
                supergroupId: supergroupId,
            )
        }
    }

    /// Turns topics on or off and sets how they show, at once like Telegram. Returns whether
    /// topics were turned on or off.
    @discardableResult func applyTopics() async throws -> Bool {
        guard Topics(isForum: draft.isForum, hasForumTabs: draft.hasForumTabs)
            != Topics(isForum: original.isForum, hasForumTabs: original.hasForumTabs)
        else { return false }
        let supergroupId: Int64
        do {
            supergroupId = try await supergroupIdUpgrading()
        } catch {
            // The switches go back when the group couldn't become a supergroup.
            draft.isForum = original.isForum
            draft.hasForumTabs = original.hasForumTabs
            throw error
        }
        let draftTopics = Topics(isForum: draft.isForum, hasForumTabs: draft.hasForumTabs)
        let originalTopics = Topics(isForum: original.isForum, hasForumTabs: original.hasForumTabs)
        guard draftTopics != originalTopics else { return false }
        original.isForum = draftTopics.isForum
        original.hasForumTabs = draftTopics.hasForumTabs
        do {
            _ = try await service.toggleSupergroupIsForum(
                hasForumTabs: draftTopics.hasForumTabs,
                isForum: draftTopics.isForum,
                supergroupId: supergroupId,
            )
        } catch {
            original.isForum = originalTopics.isForum
            original.hasForumTabs = originalTopics.hasForumTabs
            draft.isForum = originalTopics.isForum
            draft.hasForumTabs = originalTopics.hasForumTabs
            throw error
        }
        return draftTopics.isForum != originalTopics.isForum
    }

    /// Applies member permissions and slow mode, as Telegram does on every change.
    func applyPermissions() async throws {
        guard canEditPermissions else { return }
        if locksAdminPermissions {
            draft.permissions.pinsMessages = original.permissions.pinsMessages
            draft.permissions.changesInfo = original.permissions.changesInfo
        }
        let chatId = chatId
        try await apply(\.permissions) { value in
            _ = try await self.service.setChatPermissions(chatId: chatId, permissions: value.chatPermissions)
        }
        if canEditSlowMode {
            try await apply(\.slowModeDelay) { value in
                _ = try await self.service.setChatSlowModeDelay(chatId: chatId, slowModeDelay: value)
            }
        }
    }

    func applyReactions() async throws {
        guard canEditReactions else { return }
        let chatId = chatId
        let isChannel = isChannel
        try await apply(\.reactions) { value in
            _ = try await self.service.setChatAvailableReactions(
                chatId: chatId,
                availableReactions: value.chatAvailableReactions(isChannel: isChannel),
            )
        }
    }

    func discardReactions() {
        draft.reactions = original.reactions
    }

    // MARK: Private

    private struct Topics: Equatable {
        let isForum: Bool
        let hasForumTabs: Bool
    }

    private var guardBotUserId: Int64 = 0

    private let service: any TelegramService
    private var original = TelegramCommunityEditState()
    private var minimumForumMemberCount = 200
    private var upgradeTask: Task<Int64, Swift.Error>?
    private var boostLevel = 0
    private var minimumAutoTranslateLevel = 3

    private var trimmedTitle: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedUsername: String { draft.username.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var keepsOriginalUsername: Bool { original.isPublic && trimmedUsername == original.username }

    private func reloadPublicLinks() async {
        guard let supergroupId, let group = try? await service.getSupergroup(supergroupId: supergroupId) else { return }
        publicLinks = TelegramPublicLink.links(group.usernames)
        publicUsername = group.usernames?.activeUsernames.first
    }

    private func applyStatus(_ status: ChatMemberStatus, memberPermissions: ChatPermissions, isBasicGroup: Bool) {
        isCreator = telegramIsChatCreator(status)
        canChangeInfo = telegramCanChangeInfo(status)
        canEditInfo = telegramCanEditCommunityInfo(
            status,
            memberPermissions: memberPermissions,
            isChannel: isChannel,
            isBasicGroup: isBasicGroup,
        )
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

    /// Marks a setting applied before sending it, so a quick second change compares against the
    /// first, and puts it back if Telegram refuses.
    /// The supergroup's id, first making a basic group a supergroup like Telegram does when a
    /// setting needs one. The editor then carries on with the new chat, keeping unsaved changes.
    private func supergroupIdUpgrading() async throws -> Int64 {
        if let supergroupId {
            return supergroupId
        }
        // Two settings applied together share one upgrade.
        if let upgradeTask {
            return try await upgradeTask.value
        }
        let task = Task { try await upgrade() }
        upgradeTask = task
        defer { upgradeTask = nil }
        return try await task.value
    }

    private func upgrade() async throws -> Int64 {
        let oldChatId = chatId
        let chat: Chat
        do {
            chat = try await service.upgradeBasicGroupChatToSupergroupChat(chatId: oldChatId)
        } catch where TelegramOldChats.isTooManyChats(error) {
            // Like Telegram, too many groups and channels opens the list to leave some, with no
            // error.
            oldChats = TelegramOldChats(intent: .upgrade, service: service)
            throw CancellationError()
        }
        chatId = chat.id
        upgradedFromChatId = upgradedFromChatId ?? oldChatId
        let pending = draft
        try await load()
        draft = pending
        guard let supergroupId else { throw TelegramCommunityEditorError.upgradeFailed }
        return supergroupId
    }

    private func apply<Value: Equatable & Sendable>(
        _ setting: WritableKeyPath<TelegramCommunityEditState, Value>,
        _ send: (Value) async throws -> Void,
    ) async throws {
        let value = draft[keyPath: setting]
        let previous = original[keyPath: setting]
        guard value != previous else { return }
        original[keyPath: setting] = value
        do {
            try await send(value)
        } catch {
            original[keyPath: setting] = previous
            if draft[keyPath: setting] == value {
                draft[keyPath: setting] = previous
            }
            throw error
        }
    }

    /// Like Telegram, the guard bot is named only when it has a username.
    private func loadGuardBot() async {
        guard guardBotUserId != 0, let user = try? await service.getUser(userId: guardBotUserId),
              let username = user.usernames?.activeUsernames.first
        else {
            guardBot = nil
            guardBotUsername = nil
            return
        }
        guardBotUsername = username
        guardBot = TelegramChatInfoMember(
            id: .messageSenderUser(MessageSenderUser(userId: user.id)),
            name: [user.firstName, user.lastName].filter { !$0.isEmpty }.joined(separator: " "),
            role: nil,
            presence: nil,
            photo: nil,
            minithumbnail: nil,
            placeholderId: user.id,
        )
    }

    private func chatLabel(chatId: Int64) async -> String? {
        guard let chat = try? await service.getChat(chatId: chatId) else { return nil }
        if case .chatTypeSupergroup(let type) = chat.type,
           let username = try? await service.getSupergroup(supergroupId: type.supergroupId)
            .usernames?
            .activeUsernames
            .first
        {
            return "@\(username)"
        }
        return chat.title
    }
}

// MARK: - TelegramCommunityEditorError

enum TelegramCommunityEditorError: Swift.Error {
    /// A basic group didn't come back as a supergroup.
    case upgradeFailed
}
