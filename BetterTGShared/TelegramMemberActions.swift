// TelegramMemberActions.swift

import Foundation
@preconcurrency import TDLibKit

// MARK: - TelegramMemberActionRights

/// What the current user may do to other members of a group or channel, for the member lists'
/// actions. Promoting and restricting need a supergroup or channel; removing works in basic
/// groups too.
struct TelegramMemberActionRights: Equatable {
    var isSupergroup = false
    var isChannel = false
    var canPromote = false
    var canRestrict = false
    var canManageTags = false
    var canAddMembers = false
    var isCreator = false
    /// Whether the user may set their own tag: the owner, a tag manager, or a member the
    /// group's permissions allow.
    var canEditOwnTag = false
    var currentUserId: Int64?
    /// Telegram offers Invite via Link only without a public link.
    var hasPublicLink = false
    var isBroadcastGroup = false
    /// Hide Members, for a supergroup that isn't a channel.
    var supergroupId: Int64?
    var hasHiddenMembers = false
    /// Aggressive Anti-Spam, which Telegram offers in a group's admin list.
    var canToggleAntiSpam = false
    var hasAntiSpam = false
    /// Whether the group is big enough to hide its members.
    var canHideMembers = false
    /// The server's `hidden_members_group_size_min`, which Telegram's tip names.
    var hiddenMembersMinimum = 100

    /// The actions Telegram offers in a member's context menu, in its order
    /// (`availableActionsForMemberOfPeer`). On your own row, only your tag.
    func actions(for member: TelegramChatInfoMember) -> [TelegramMemberAction] {
        if case .messageSenderUser(let user) = member.id, user.userId == currentUserId {
            return !isChannel && canEditOwnTag ? [.editTag] : []
        }
        guard case .messageSenderUser = member.id else {
            // A channel taking part in the group can only be removed or let back in.
            guard canRestrict else { return [] }
            return member.standing == .banned ? [.unban] : [.remove]
        }

        // The owner may act on anyone; an admin only on the admins they promoted and on members.
        let mayPromote: Bool
        let mayTag: Bool
        let mayRestrict: Bool
        switch member.standing {
        case .banned:
            guard canRestrict else { return [] }
            return !isChannel && canAddMembers ? [.addToGroup, .unban] : [.unban]
        case .left:
            return []
        case .creator:
            (mayPromote, mayTag, mayRestrict) = (false, false, false)
        case .administrator(let canBeEdited):
            let isTheirs = isCreator || canBeEdited
            (mayPromote, mayTag, mayRestrict) = (
                isTheirs && canPromote,
                isTheirs && canManageTags,
                isTheirs && canRestrict,
            )
        case .member, .restricted:
            (mayPromote, mayTag, mayRestrict) = (canPromote, canManageTags, canRestrict)
        }

        var actions: [TelegramMemberAction] = [.sendMessage]
        if !isChannel, mayTag {
            actions.append(.editTag)
        }
        if isSupergroup, mayPromote {
            if case .administrator = member.standing {
                actions.append(.editAdminRights)
            } else {
                actions.append(.promote)
            }
        }
        if mayRestrict {
            // Telegram doesn't restrict or remove in broadcast groups, and restricts only in
            // supergroups.
            if isChannel {
                actions.append(.remove)
            } else if !isBroadcastGroup {
                if isSupergroup {
                    actions.append(.restrict)
                }
                actions.append(.remove)
            }
        }
        return actions
    }
}

// MARK: - TelegramMemberAction

enum TelegramMemberAction: Hashable {
    case sendMessage
    case editTag
    case promote
    case editAdminRights
    case restrict
    case remove
    case dismissAdmin
    case addToGroup
    case unban
}

/// Loads what the current user may do to members of `chatId`.
func telegramMemberActionRights(chatId: Int64, service: any TelegramService) async -> TelegramMemberActionRights {
    guard let chat = try? await service.getChat(chatId: chatId) else { return .init() }
    var rights = TelegramMemberActionRights()
    rights.currentUserId = await (try? service.getMe())?.id
    let status: ChatMemberStatus
    switch chat.type {
    case .chatTypeSupergroup(let type):
        guard let group = try? await service.getSupergroup(supergroupId: type.supergroupId) else { return .init() }
        rights.isSupergroup = true
        rights.isChannel = group.isChannel
        rights.hasPublicLink = !(group.usernames?.activeUsernames.isEmpty ?? true)
        rights.isBroadcastGroup = group.isBroadcastGroup
        if !group.isChannel, let full = try? await service.getSupergroupFullInfo(supergroupId: group.id) {
            rights.supergroupId = group.id
            rights.hasHiddenMembers = full.hasHiddenMembers
            rights.canHideMembers = full.canHideMembers
            rights.canToggleAntiSpam = full.canToggleAggressiveAntiSpam
            rights.hasAntiSpam = full.hasAggressiveAntiSpamEnabled
            if case .jsonValueObject(let config) = try? await service.getApplicationConfig(),
               case .jsonValueNumber(let value) = config.members
                .first(where: { $0.key == "hidden_members_group_size_min" })?
                .value
            {
                rights.hiddenMembersMinimum = Int(value.value)
            }
        }
        status = group.status
    case .chatTypeBasicGroup(let type):
        guard let group = try? await service.getBasicGroup(basicGroupId: type.basicGroupId) else { return .init() }
        status = group.status
    case .chatTypePrivate, .chatTypeSecret:
        return .init()
    }
    switch status {
    case .chatMemberStatusCreator:
        rights.isCreator = true
        rights.canPromote = true
        rights.canManageTags = true
        rights.canAddMembers = true
        rights.canEditOwnTag = true
    case .chatMemberStatusAdministrator(let value):
        rights.canPromote = value.rights.canPromoteMembers
        rights.canManageTags = value.rights.canManageTags
        rights.canAddMembers = value.rights.canInviteUsers
        rights.canEditOwnTag = value.rights.canManageTags || chat.permissions.canEditTag
    case .chatMemberStatusMember:
        rights.canAddMembers = !rights.isChannel && chat.permissions.canInviteUsers
        rights.canEditOwnTag = chat.permissions.canEditTag
    case .chatMemberStatusRestricted(let value):
        rights.canAddMembers = !rights.isChannel && value.permissions.canInviteUsers
        rights.canEditOwnTag = value.permissions.canEditTag
    case .chatMemberStatusBanned, .chatMemberStatusLeft:
        break
    }
    rights.canRestrict = telegramCanRestrictMembers(status)
    return rights
}

/// Like Telegram's tag field: no emoji, and at most 16 characters.
func telegramSanitizedMemberTag(_ tag: String) -> String {
    let withoutEmoji = tag.filter { character in
        let scalars = character.unicodeScalars
        return !scalars.contains { $0.properties.isEmojiPresentation }
            && !(scalars.count > 1 && scalars.contains { $0.properties.isEmoji })
    }
    return String(withoutEmoji.prefix(16))
}

/// Changes a member's tag; an empty tag removes it.
func telegramSetMemberTag(_ tag: String, chatId: Int64, userId: Int64, service: any TelegramService) async throws {
    _ = try await service.setChatMemberTag(chatId: chatId, tag: tag, userId: userId)
}

/// Adds people to a group or channel and returns those who couldn't be added, usually because
/// their privacy settings don't allow it. Basic groups take one person at a time and show them
/// up to 100 earlier messages, like Telegram.
func telegramAddMembers(
    _ userIds: [Int64],
    chatId: Int64,
    isSupergroup: Bool,
    service: any TelegramService,
) async throws -> [FailedToAddMember] {
    var failed = [FailedToAddMember]()
    if isSupergroup {
        // TDLib takes at most 20 people per call in a supergroup.
        for start in stride(from: 0, to: userIds.count, by: 20) {
            let batch = Array(userIds[start..<min(start + 20, userIds.count)])
            failed += try await service.addChatMembers(chatId: chatId, userIds: batch).failedToAddMembers
        }
    } else {
        for userId in userIds {
            failed += try await service.addChatMember(chatId: chatId, forwardLimit: 100, userId: userId)
                .failedToAddMembers
        }
    }
    return failed
}

/// Removes a member; in supergroups and channels they can't rejoin until unbanned.
func telegramRemoveMember(chatId: Int64, memberId: MessageSender, service: any TelegramService) async throws {
    _ = try await service.banChatMember(bannedUntilDate: 0, chatId: chatId, memberId: memberId, revokeMessages: false)
}

/// The main invite link from the chat's full info, as Telegram's `ExportedInvitation`; only those
/// who may invite people get one.
func telegramPrimaryInviteLink(chatId: Int64, service: any TelegramService) async -> String? {
    switch await (try? service.getChat(chatId: chatId))?.type {
    case .chatTypeSupergroup(let supergroup):
        try? await service.getSupergroupFullInfo(supergroupId: supergroup.supergroupId).inviteLink?.inviteLink
    case .chatTypeBasicGroup(let group):
        try? await service.getBasicGroupFullInfo(basicGroupId: group.basicGroupId).inviteLink?.inviteLink
    default:
        nil
    }
}

/// Takes away an admin's rights, leaving them a member.
func telegramDismissAdmin(chatId: Int64, memberId: MessageSender, service: any TelegramService) async throws {
    _ = try await service.setChatMemberStatus(
        chatId: chatId,
        memberId: memberId,
        status: .chatMemberStatusMember(.init(memberUntilDate: 0)),
    )
}

/// Lifts a ban, so the member can join again; it doesn't add them back.
func telegramUnbanMember(chatId: Int64, memberId: MessageSender, service: any TelegramService) async throws {
    _ = try await service.setChatMemberStatus(chatId: chatId, memberId: memberId, status: .chatMemberStatusLeft)
}
