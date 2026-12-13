// TelegramChatEventFilter.swift

import Foundation
@preconcurrency import TDLibKit

/// Which recent actions to show, like Telegram-iOS's Recent Actions filter: kinds of action and
/// which admins took them.
struct TelegramChatEventFilter: Equatable, Sendable {
    enum Category: CaseIterable, Hashable, Sendable {
        case restrictions
        case admins
        case newMembers
        case info
        case inviteLinks
        case deletedMessages
        case editedMessages
        case pinnedMessages
        case leaving
        case videoChats
    }

    /// Telegram's three sections of the filter, each a set of categories.
    enum Group: CaseIterable, Hashable, Sendable {
        case members
        case settings
        case messages

        // MARK: Internal

        var categories: [Category] {
            switch self {
            case .members: [.admins, .restrictions, .newMembers, .leaving]
            case .settings: [.info, .inviteLinks, .videoChats]
            case .messages: [.deletedMessages, .editedMessages, .pinnedMessages]
            }
        }
    }

    var categories = Set(Category.allCases)
    /// Every admin of the group or channel, once the filter has loaded them.
    var adminIds = [Int64]()
    /// The admins whose actions don't show; none means everyone's do.
    var excludedAdminIds = Set<Int64>()

    var showsEverything: Bool { categories.count == Category.allCases.count && excludedAdminIds.isEmpty }
    /// Whether anything at all would show.
    var isValid: Bool { !categories.isEmpty && excludedAdminIds.count < max(adminIds.count, 1) }

    var includesAllCategories: Bool {
        get { categories.count == Category.allCases.count }
        set { categories = newValue ? Set(Category.allCases) : [] }
    }

    var includesAllAdmins: Bool {
        get { excludedAdminIds.isEmpty }
        set { excludedAdminIds = newValue ? [] : Set(adminIds) }
    }

    /// The people whose actions TDLib returns; empty for everyone.
    var userIds: [Int64] {
        excludedAdminIds.isEmpty ? [] : adminIds.filter { !excludedAdminIds.contains($0) }
    }

    /// The filters for TDLib; nil for every kind of action.
    var chatEventLogFilters: ChatEventLogFilters? {
        guard categories.count != Category.allCases.count else { return nil }
        return ChatEventLogFilters(
            forumChanges: categories.contains(.info),
            infoChanges: categories.contains(.info),
            inviteLinkChanges: categories.contains(.inviteLinks),
            memberInvites: categories.contains(.newMembers),
            memberJoins: categories.contains(.newMembers),
            memberLeaves: categories.contains(.leaving),
            memberPromotions: categories.contains(.admins),
            memberRestrictions: categories.contains(.restrictions),
            memberTagChanges: categories.contains(.admins),
            messageDeletions: categories.contains(.deletedMessages),
            messageEdits: categories.contains(.editedMessages),
            messagePins: categories.contains(.pinnedMessages),
            settingChanges: categories.contains(.info),
            subscriptionExtensions: categories.contains(.newMembers),
            videoChatChanges: categories.contains(.videoChats),
        )
    }

    /// Whether every category in a section shows; switching it sets them all.
    subscript(includesGroup group: Group) -> Bool {
        get { group.categories.allSatisfy(categories.contains) }
        set {
            if newValue {
                categories.formUnion(group.categories)
            } else {
                categories.subtract(group.categories)
            }
        }
    }

    subscript(includes category: Category) -> Bool {
        get { categories.contains(category) }
        set {
            if newValue {
                categories.insert(category)
            } else {
                categories.remove(category)
            }
        }
    }

    subscript(includesAdmin adminId: Int64) -> Bool {
        get { !excludedAdminIds.contains(adminId) }
        set {
            if newValue {
                excludedAdminIds.remove(adminId)
            } else {
                excludedAdminIds.insert(adminId)
            }
        }
    }
}
