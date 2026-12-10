// TelegramAdminRights.swift

@preconcurrency import TDLibKit

// MARK: - TelegramAdminRight

/// One administrator right, as Telegram's admin screen lists it.
enum TelegramAdminRight: Hashable, CaseIterable, Sendable {
    case changeInfo
    case postMessages
    case editMessages
    case deleteMessages
    case banUsers
    case inviteUsers
    case manageTags
    case pinMessages
    case manageTopics
    case postStories
    case editStories
    case deleteStories
    case manageDirectMessages
    case manageVideoChats
    case remainAnonymous
    case addAdmins
}

// MARK: - TelegramAdminRights

/// A mutable set of administrator rights, read from and written back to TDLib's
/// `ChatAdministratorRights`.
struct TelegramAdminRights: Equatable {
    // MARK: Lifecycle

    init(_ enabled: Set<TelegramAdminRight> = []) {
        self.enabled = enabled
    }

    init(_ rights: ChatAdministratorRights) {
        var enabled = Set<TelegramAdminRight>()
        let pairs: [(Bool, TelegramAdminRight)] = [
            (rights.canChangeInfo, .changeInfo),
            (rights.canPostMessages, .postMessages),
            (rights.canEditMessages, .editMessages),
            (rights.canDeleteMessages, .deleteMessages),
            (rights.canRestrictMembers, .banUsers),
            (rights.canInviteUsers, .inviteUsers),
            (rights.canManageTags, .manageTags),
            (rights.canPinMessages, .pinMessages),
            (rights.canManageTopics, .manageTopics),
            (rights.canPostStories, .postStories),
            (rights.canEditStories, .editStories),
            (rights.canDeleteStories, .deleteStories),
            (rights.canManageDirectMessages, .manageDirectMessages),
            (rights.canManageVideoChats, .manageVideoChats),
            (rights.isAnonymous, .remainAnonymous),
            (rights.canPromoteMembers, .addAdmins),
        ]
        for (isOn, right) in pairs where isOn {
            enabled.insert(right)
        }
        self.enabled = enabled
    }

    // MARK: Internal

    var enabled: Set<TelegramAdminRight>

    var administratorRights: ChatAdministratorRights {
        ChatAdministratorRights(
            canChangeInfo: self[.changeInfo],
            canDeleteMessages: self[.deleteMessages],
            canDeleteStories: self[.deleteStories],
            canEditMessages: self[.editMessages],
            canEditStories: self[.editStories],
            canInviteUsers: self[.inviteUsers],
            // Implied by every other right; an admin always has it.
            canManageChat: true,
            canManageDirectMessages: self[.manageDirectMessages],
            canManageTags: self[.manageTags],
            canManageTopics: self[.manageTopics],
            canManageVideoChats: self[.manageVideoChats],
            canPinMessages: self[.pinMessages],
            canPostMessages: self[.postMessages],
            canPostStories: self[.postStories],
            canPromoteMembers: self[.addAdmins],
            canRestrictMembers: self[.banUsers],
            isAnonymous: self[.remainAnonymous],
        )
    }

    subscript(right: TelegramAdminRight) -> Bool {
        get { enabled.contains(right) }
        set {
            if newValue {
                enabled.insert(right)
            } else {
                enabled.remove(right)
            }
        }
    }
}
