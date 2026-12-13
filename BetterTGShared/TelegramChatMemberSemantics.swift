// TelegramChatMemberSemantics.swift

import TDLibKit

// Predicates over `ChatMemberStatus`, shared by `TelegramChatInfoLoader` and the info views.

func telegramCanLeaveChat(_ status: ChatMemberStatus) -> Bool {
    switch status {
    case .chatMemberStatusMember:
        true
    case .chatMemberStatusRestricted(let value):
        value.isMember
    case .chatMemberStatusAdministrator, .chatMemberStatusBanned, .chatMemberStatusCreator, .chatMemberStatusLeft:
        false
    }
}

func telegramCanManageMembers(_ status: ChatMemberStatus) -> Bool {
    switch status {
    case .chatMemberStatusAdministrator, .chatMemberStatusCreator:
        true
    case .chatMemberStatusBanned, .chatMemberStatusLeft, .chatMemberStatusMember, .chatMemberStatusRestricted:
        false
    }
}

func telegramCanRestrictMembers(_ status: ChatMemberStatus) -> Bool {
    switch status {
    case .chatMemberStatusCreator:
        true
    case .chatMemberStatusAdministrator(let value):
        value.rights.canRestrictMembers
    case .chatMemberStatusBanned, .chatMemberStatusLeft, .chatMemberStatusMember, .chatMemberStatusRestricted:
        false
    }
}

func telegramCanChangeInfo(_ status: ChatMemberStatus) -> Bool {
    switch status {
    case .chatMemberStatusCreator:
        true
    case .chatMemberStatusAdministrator(let value):
        value.rights.canChangeInfo
    case .chatMemberStatusBanned, .chatMemberStatusLeft, .chatMemberStatusMember, .chatMemberStatusRestricted:
        false
    }
}

func telegramIsChatAdministrator(_ status: ChatMemberStatus) -> Bool {
    switch status {
    case .chatMemberStatusAdministrator, .chatMemberStatusCreator:
        true
    case .chatMemberStatusBanned, .chatMemberStatusLeft, .chatMemberStatusMember, .chatMemberStatusRestricted:
        false
    }
}

func telegramIsChatCreator(_ status: ChatMemberStatus) -> Bool {
    if case .chatMemberStatusCreator = status {
        return true
    }
    return false
}

func telegramChatMemberRole(_ status: ChatMemberStatus, customTitle: String = "") -> String? {
    if !customTitle.isEmpty {
        return customTitle
    }
    return switch status {
    case .chatMemberStatusCreator: String(localized: .memberRoleOwner)
    case .chatMemberStatusAdministrator: String(localized: .memberRoleAdministrator)
    case .chatMemberStatusRestricted: String(localized: .memberRoleRestricted)
    case .chatMemberStatusBanned: String(localized: .memberRoleBanned)
    case .chatMemberStatusLeft, .chatMemberStatusMember: nil
    }
}

/// Telegram's rule for changing a group or channel's name, photo and description: the owner, a
/// basic group's admins, admins who can change info, and in groups anyone the members'
/// permissions let do it.
func telegramCanEditCommunityInfo(
    _ status: ChatMemberStatus,
    memberPermissions: ChatPermissions,
    isChannel: Bool,
    isBasicGroup: Bool,
) -> Bool {
    switch status {
    case .chatMemberStatusCreator:
        true
    case .chatMemberStatusAdministrator(let value):
        isBasicGroup || value.rights.canChangeInfo || (!isChannel && memberPermissions.canChangeInfo)
    case .chatMemberStatusMember:
        !isChannel && memberPermissions.canChangeInfo
    case .chatMemberStatusRestricted(let value):
        !isChannel && value.isMember && value.permissions.canChangeInfo && memberPermissions.canChangeInfo
    case .chatMemberStatusBanned, .chatMemberStatusLeft:
        false
    }
}

/// Telegram's rule for showing Edit on a group or channel: the owner, a supergroup or channel's
/// admins, a basic group's admins who can add admins, ban, change info or invite, and anyone else
/// who can change the info.
func telegramCanOpenCommunityEdit(
    _ status: ChatMemberStatus,
    memberPermissions: ChatPermissions,
    isChannel: Bool,
    isBasicGroup: Bool,
) -> Bool {
    switch status {
    case .chatMemberStatusCreator:
        return true
    case .chatMemberStatusAdministrator(let value):
        guard isBasicGroup else { return true }
        let rights = value.rights
        return rights.canPromoteMembers || rights.canRestrictMembers || rights.canChangeInfo || rights.canInviteUsers
    case .chatMemberStatusBanned, .chatMemberStatusLeft, .chatMemberStatusMember, .chatMemberStatusRestricted:
        return telegramCanEditCommunityInfo(
            status,
            memberPermissions: memberPermissions,
            isChannel: isChannel,
            isBasicGroup: isBasicGroup,
        )
    }
}
