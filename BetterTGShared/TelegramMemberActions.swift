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
    var currentUserId: Int64?

    /// The actions Telegram offers in a member's context menu, in its order. None for yourself.
    func actions(for member: TelegramChatInfoMember) -> [TelegramMemberAction] {
        if case .messageSenderUser(let user) = member.id, user.userId == currentUserId {
            return []
        }
        guard case .messageSenderUser = member.id else {
            // A channel taking part in the group can only be removed or let back in.
            guard canRestrict else { return [] }
            return member.standing == .banned ? [.unban] : [.remove]
        }
        var actions = [TelegramMemberAction]()
        if member.standing != .banned, member.standing != .left {
            actions.append(.sendMessage)
        }
        switch member.standing {
        case .administrator(let canBeEdited):
            if !isChannel, canManageTags {
                actions.append(.editTag)
            }
            if isSupergroup, canBeEdited {
                actions.append(.editAdminRights)
            }
        case .member, .restricted:
            if !isChannel, canManageTags {
                actions.append(.editTag)
            }
            if isSupergroup, canPromote {
                actions.append(.promote)
            }
            if isSupergroup, !isChannel, canRestrict {
                actions.append(.restrict)
            }
            if canRestrict {
                actions.append(.remove)
            }
        case .banned:
            if canRestrict {
                actions.append(.unban)
            }
        case .creator, .left:
            break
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
        status = group.status
    case .chatTypeBasicGroup(let type):
        guard let group = try? await service.getBasicGroup(basicGroupId: type.basicGroupId) else { return .init() }
        status = group.status
    case .chatTypePrivate, .chatTypeSecret:
        return .init()
    }
    switch status {
    case .chatMemberStatusCreator:
        rights.canPromote = true
        rights.canManageTags = true
    case .chatMemberStatusAdministrator(let value):
        rights.canPromote = value.rights.canPromoteMembers
        rights.canManageTags = value.rights.canManageTags
    case .chatMemberStatusBanned, .chatMemberStatusLeft, .chatMemberStatusMember, .chatMemberStatusRestricted:
        break
    }
    rights.canRestrict = telegramCanRestrictMembers(status)
    return rights
}

/// Changes a member's tag; an empty tag removes it.
func telegramSetMemberTag(_ tag: String, chatId: Int64, userId: Int64, service: any TelegramService) async throws {
    _ = try await service.setChatMemberTag(chatId: chatId, tag: tag, userId: userId)
}

/// Removes a member; in supergroups and channels they can't rejoin until unbanned.
func telegramRemoveMember(chatId: Int64, memberId: MessageSender, service: any TelegramService) async throws {
    _ = try await service.banChatMember(bannedUntilDate: 0, chatId: chatId, memberId: memberId, revokeMessages: false)
}

/// Lifts a ban, so the member can join again; it doesn't add them back.
func telegramUnbanMember(chatId: Int64, memberId: MessageSender, service: any TelegramService) async throws {
    _ = try await service.setChatMemberStatus(chatId: chatId, memberId: memberId, status: .chatMemberStatusLeft)
}
