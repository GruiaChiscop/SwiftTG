// TelegramAdminEditor.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// Promotes someone in a supergroup or channel, or changes or dismisses an admin, like Telegram's
/// admin screen. Only the rights the current user holds are offered; rights they can't see are
/// kept as they were. An admin they can't edit shows every right, and the owner can only change
/// their own anonymity and tag.
@MainActor @Observable final class TelegramAdminEditor {
    // MARK: Lifecycle

    init(chatId: Int64, memberId: MessageSender, service: any TelegramService) {
        self.chatId = chatId
        self.memberId = memberId
        self.service = service
    }

    // MARK: Internal

    static let maximumTagLength = 16

    private(set) var isLoaded = false
    private(set) var isChannel = false
    private(set) var isNewAdmin = true
    /// Whether this is the chat's owner, rather than an admin.
    private(set) var isOwner = false
    /// The person, for the row at the top; nil when it isn't a user.
    private(set) var user: User?
    /// Whether the current user may change this admin's rights.
    private(set) var canEdit = false
    private(set) var canEditTag = false
    private(set) var isSaving = false
    private(set) var chatTitle = ""
    /// The rights shown, in Telegram's order, already limited to the current user's own.
    private(set) var shownRights = [TelegramAdminRight]()
    /// Whether members may already add members, which makes the invite right only about links.
    private(set) var membersCanAddMembers = false
    /// Whether this is a bot that can approve a group's new members, which Telegram calls a guard
    /// bot.
    private(set) var canProcessJoinRequests = false
    /// The bot approving new members now, if any; its name is nil when it can't be loaded.
    private(set) var guardBotUserId: Int64 = 0
    private(set) var guardBotName: String?
    var rights = TelegramAdminRights()
    var tag = ""
    /// Whether this bot approves new members.
    var processesJoinRequests = false

    var canDismiss: Bool { !isNewAdmin && !isOwner && canEdit }

    /// Like Telegram: the owner can hand over to a person holding every right but anonymity.
    var canTransferOwnership: Bool {
        isCreator && !isOwner && isTransferableMember
            && Set(shownRights).subtracting([.remainAnonymous]).isSubset(of: rights.enabled)
    }

    /// Like Telegram, saving without changes just closes the screen.
    var canSave: Bool { !isSaving && canEdit && trimmedTag.count <= Self.maximumTagLength }

    /// The person's first name, or their whole name without one, as Telegram's alerts use it.
    var shortName: String { user.map(Self.shortName) ?? "" }

    /// Whether saving hands new members to this bot, which Telegram confirms first.
    var startsProcessingJoinRequests: Bool {
        canProcessJoinRequests && processesJoinRequests && guardBotUserId != user?.id
    }

    /// Makes the member the owner, with the user's 2-Step Verification password.
    func transferOwnership(password: String) async throws {
        guard case .messageSenderUser(let user) = memberId else { return }
        isSaving = true
        defer { isSaving = false }
        _ = try await service.transferChatOwnership(chatId: chatId, password: password, userId: user.userId)
    }

    /// Why a right can't be changed, as Telegram says when it's tapped, or nil when it can.
    func lockedReason(for right: TelegramAdminRight) -> LocalizedStringResource? {
        if !canEdit {
            .adminRightCannotEdit
        } else if rightsEveryoneHas.contains(right) {
            .adminRightEnabledByDefault
        } else if isOwner, right != .remainAnonymous {
            .adminRightCannotEdit
        } else {
            nil
        }
    }

    func load() async throws {
        let chat = try await service.getChat(chatId: chatId)
        guard case .chatTypeSupergroup(let type) = chat.type else { return }
        let group = try await service.getSupergroup(supergroupId: type.supergroupId)
        let member = try await service.getChatMember(chatId: chatId, memberId: memberId)
        isChannel = group.isChannel
        chatTitle = chat.title
        isCreator = telegramIsChatCreator(group.status)
        if case .messageSenderUser(let user) = memberId, let account = try? await service.getUser(userId: user.userId) {
            self.user = account
            isTransferableMember =
                if case .userTypeRegular = account.type {
                    true
                } else {
                    false
                }
        }
        membersCanAddMembers = chat.permissions.canInviteUsers
        rightsEveryoneHas = []
        if !group.isChannel {
            if chat.permissions.canPinMessages {
                rightsEveryoneHas.insert(.pinMessages)
            }
            if chat.permissions.canChangeInfo {
                rightsEveryoneHas.insert(.changeInfo)
            }
        }

        let applicable = Self.applicableRights(isChannel: group.isChannel, isForum: group.isForum)
        let ownRights: Set<TelegramAdminRight>
        let canPromote: Bool
        switch group.status {
        case .chatMemberStatusCreator:
            ownRights = Set(applicable)
            canPromote = true
        case .chatMemberStatusAdministrator(let value):
            ownRights = TelegramAdminRights(value.rights).enabled
            canPromote = value.rights.canPromoteMembers
        case .chatMemberStatusBanned, .chatMemberStatusLeft, .chatMemberStatusMember, .chatMemberStatusRestricted:
            ownRights = []
            canPromote = false
        }
        shownRights = applicable.filter(ownRights.contains)
        isOwner = false
        isNewMember = false

        switch member.status {
        case .chatMemberStatusAdministrator(let value):
            isNewAdmin = false
            canEdit = value.canBeEdited
            originalRights = TelegramAdminRights(value.rights)
            // Telegram lists every right of an admin you can't edit.
            if !canEdit {
                shownRights = applicable
            }
        case .chatMemberStatusCreator(let value):
            isNewAdmin = false
            isOwner = true
            canEdit = isCreator
            ownerIsMember = value.isMember
            shownRights = group.isChannel ? [] : applicable
            originalRights = TelegramAdminRights(Set(applicable)
                .subtracting(value.isAnonymous ? [] : [.remainAnonymous]))
        case .chatMemberStatusBanned, .chatMemberStatusLeft, .chatMemberStatusMember, .chatMemberStatusRestricted:
            isNewAdmin = true
            canEdit = canPromote
            if case .chatMemberStatusLeft = member.status {
                isNewMember = true
            }
            // Telegram starts a new admin with the promoter's rights, without adding admins or
            // staying anonymous.
            originalRights = TelegramAdminRights(Set(shownRights).subtracting([.addAdmins, .remainAnonymous]))
        }
        canEditTag = !group.isChannel && canEdit && (isCreator || ownRights.contains(.manageTags))
        try await loadGuardBot(supergroupId: type.supergroupId, group: group)
        rights = originalRights
        originalTag = member.tag
        tag = member.tag
        isLoaded = true
    }

    func save() async throws {
        isSaving = true
        defer { isSaving = false }

        if canEdit, isNewAdmin || rights != originalRights {
            // Rights the current user can't see stay as they were.
            let shown = Set(shownRights)
            let enabled = rights.enabled.intersection(shown).union(originalRights.enabled.subtracting(shown))
            let saved = TelegramAdminRights(enabled)
            try await setStatus(isOwner
                ? .chatMemberStatusCreator(.init(isAnonymous: saved[.remainAnonymous], isMember: ownerIsMember))
                : .chatMemberStatusAdministrator(.init(canBeEdited: true, rights: saved.administratorRights)))
            originalRights = saved
            rights = saved
            isNewAdmin = false
        }
        let tag = trimmedTag
        if canEditTag, tag != originalTag, case .messageSenderUser(let user) = memberId {
            _ = try await service.setChatMemberTag(chatId: chatId, tag: tag, userId: user.userId)
            originalTag = tag
        }
        try await saveGuardBot()
    }

    func dismiss() async throws {
        isSaving = true
        defer { isSaving = false }
        _ = try await service.setChatMemberStatus(
            chatId: chatId,
            memberId: memberId,
            status: .chatMemberStatusMember(.init(memberUntilDate: 0)),
        )
    }

    // MARK: Private

    private var isCreator = false
    private var isTransferableMember = false

    private let chatId: Int64
    private let memberId: MessageSender
    private let service: any TelegramService
    private var originalRights = TelegramAdminRights()
    private var originalTag = ""
    /// Rights the group's permissions already give every member.
    private var rightsEveryoneHas = Set<TelegramAdminRight>()
    private var ownerIsMember = true
    private var supergroupId: Int64 = 0
    private var joinsByRequest = false
    /// Whether the person isn't in the chat yet, so promoting them also adds them.
    private var isNewMember = false

    private var trimmedTag: String { tag.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func shortName(_ user: User) -> String {
        user.firstName.isEmpty ? telegramUserDisplayName(user) : user.firstName
    }

    /// The rights Telegram lists for a channel or a group, in its order.
    private static func applicableRights(isChannel: Bool, isForum: Bool) -> [TelegramAdminRight] {
        if isChannel {
            return [
                .changeInfo, .postMessages, .editMessages, .deleteMessages, .postStories, .editStories,
                .deleteStories, .banUsers, .inviteUsers, .manageDirectMessages, .manageVideoChats, .addAdmins,
            ]
        }
        var rights: [TelegramAdminRight] = [
            .changeInfo, .deleteMessages, .banUsers, .inviteUsers, .manageTags, .pinMessages,
        ]
        if isForum {
            rights.append(.manageTopics)
        }
        rights += [.postStories, .editStories, .deleteStories, .manageVideoChats, .remainAnonymous, .addAdmins]
        return rights
    }

    private func loadGuardBot(supergroupId: Int64, group: Supergroup) async throws {
        guard !group.isChannel, canEdit, let user, case .userTypeBot(let bot) = user.type, bot.isGuard else { return }
        self.supergroupId = supergroupId
        joinsByRequest = group.joinByRequest
        guardBotUserId = try await service.getSupergroupFullInfo(supergroupId: supergroupId).guardBotUserId
        if guardBotUserId != 0, guardBotUserId != user.id {
            guardBotName = await (try? service.getUser(userId: guardBotUserId)).map(Self.shortName)
        }
        processesJoinRequests = guardBotUserId == user.id
        canProcessJoinRequests = true
    }

    /// Like Telegram, a bot that approves new members turns on approving them; without it, the
    /// setting stays as it was.
    private func saveGuardBot() async throws {
        guard canProcessJoinRequests, let user, processesJoinRequests != (guardBotUserId == user.id) else { return }
        let newGuardBotUserId = processesJoinRequests ? user.id : 0
        _ = try await service.toggleSupergroupJoinByRequest(
            supergroupId: supergroupId,
            joinByRequest: processesJoinRequests || joinsByRequest,
            guardBotUserId: newGuardBotUserId,
            applyToInviteLinks: false,
        )
        guardBotUserId = newGuardBotUserId
    }

    /// Sets the admin's status. Like Telegram, someone who isn't in the chat is added first.
    private func setStatus(_ status: ChatMemberStatus) async throws {
        do {
            _ = try await service.setChatMemberStatus(chatId: chatId, memberId: memberId, status: status)
        } catch let error as TDLibKit.Error {
            guard case .messageSenderUser(let user) = memberId else { throw error }
            if error.message.contains("USER_NOT_PARTICIPANT") {
                let result = try await service.addChatMembers(chatId: chatId, userIds: [user.userId])
                if let failure = result.failedToAddMembers.first {
                    throw TelegramAdminPrivacyError(failure: failure)
                }
                _ = try await service.setChatMemberStatus(chatId: chatId, memberId: memberId, status: status)
            } else if isNewMember, error.message.contains("USER_PRIVACY_RESTRICTED") {
                throw TelegramAdminPrivacyError(failure: FailedToAddMember(
                    premiumRequiredToSendMessages: false,
                    premiumWouldAllowInvite: false,
                    userId: user.userId,
                ))
            } else {
                throw error
            }
        }
    }
}
