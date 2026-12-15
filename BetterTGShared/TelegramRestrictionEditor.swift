// TelegramRestrictionEditor.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// Restricts one member of a supergroup, or changes or deletes that exception, like Telegram's
/// Exception screen. Permissions turned off for every member stay off. In member mode it's
/// Telegram's Member screen from a member list: the permissions and the member tag, with no
/// duration.
@MainActor @Observable final class TelegramRestrictionEditor {
    // MARK: Lifecycle

    init(chatId: Int64, memberId: MessageSender, isMemberMode: Bool = false, service: any TelegramService) {
        self.chatId = chatId
        self.memberId = memberId
        self.isMemberMode = isMemberMode
        self.service = service
    }

    // MARK: Internal

    /// How long the restriction lasts. `until` keeps an existing end date.
    enum Duration: Hashable {
        case forever
        case day
        case week
        case month
        /// A day the user picks, like Telegram's Custom.
        case custom
        case until(Foundation.Date)
    }

    let isMemberMode: Bool
    private(set) var isLoaded = false
    /// Whether the current user may change what members can do.
    private(set) var canRestrict = true
    private(set) var canEditTag = false
    private(set) var isNewException = true
    private(set) var isForum = false
    private(set) var isSaving = false
    /// What every member may do; a permission that's off here can't be given to one member.
    private(set) var defaultPermissions = TelegramMemberPermissions()

    var permissions = TelegramMemberPermissions()
    var duration = Duration.forever
    /// The day a Custom restriction ends.
    var customEndDate = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
    var tag = ""
    /// Who made the exception and when, which Telegram shows under it.
    private(set) var addedByName: String?
    private(set) var addedDate: Foundation.Date?

    /// The choices for the duration picker, with an existing end date first when there is one.
    var durations: [Duration] {
        var durations: [Duration] = [.day, .week, .month, .forever, .custom]
        if case .until = originalDuration {
            durations.insert(originalDuration, at: 0)
        }
        return durations
    }

    var hasChanges: Bool {
        if isMemberMode {
            return permissionsChanged || trimmedTag != originalTag
        }
        return isNewException || permissionsChanged || duration != originalDuration || duration == .custom
    }

    var canSave: Bool {
        !isSaving && hasChanges && trimmedTag.count <= TelegramAdminEditor.maximumTagLength
    }

    func load() async throws {
        let chat = try await service.getChat(chatId: chatId)
        guard case .chatTypeSupergroup(let type) = chat.type else { return }
        let group = try await service.getSupergroup(supergroupId: type.supergroupId)
        let member = try await service.getChatMember(chatId: chatId, memberId: memberId)
        isForum = group.isForum
        defaultPermissions = TelegramMemberPermissions(chat.permissions)
        canRestrict = telegramCanRestrictMembers(group.status)
        canEditTag =
            switch group.status {
            case .chatMemberStatusCreator: !group.isChannel
            case .chatMemberStatusAdministrator(let value): !group.isChannel && value.rights.canManageTags
            case .chatMemberStatusBanned, .chatMemberStatusLeft, .chatMemberStatusMember,
                 .chatMemberStatusRestricted: false
            }
        originalTag = member.tag
        tag = member.tag
        if case .chatMemberStatusRestricted(let value) = member.status {
            isNewException = false
            if member.inviterUserId != 0, let user = try? await service.getUser(userId: member.inviterUserId) {
                addedByName = telegramUserDisplayName(user)
                addedDate = Foundation.Date(timeIntervalSince1970: TimeInterval(member.joinedChatDate))
            }
            originalPermissions = TelegramMemberPermissions(value.permissions)
            originalDuration =
                value.restrictedUntilDate == 0
                    ? .forever
                    : .until(Foundation.Date(timeIntervalSince1970: TimeInterval(value.restrictedUntilDate)))
        } else {
            isNewException = true
            originalPermissions = defaultPermissions
            originalDuration = .forever
        }
        permissions = originalPermissions
        duration = originalDuration
        isLoaded = true
    }

    func save() async throws {
        isSaving = true
        defer { isSaving = false }
        if isMemberMode {
            try await saveMember()
            return
        }
        _ = try await service.setChatMemberStatus(
            chatId: chatId,
            memberId: memberId,
            status: .chatMemberStatusRestricted(.init(
                isMember: true,
                permissions: permissions.limited(to: defaultPermissions).chatPermissions,
                restrictedUntilDate: untilDate,
            )),
        )
        isNewException = false
        originalPermissions = permissions
        originalDuration = duration
    }

    /// Lifts the restriction, giving the member the group's usual permissions again.
    func deleteException() async throws {
        isSaving = true
        defer { isSaving = false }
        _ = try await service.setChatMemberStatus(
            chatId: chatId,
            memberId: memberId,
            status: .chatMemberStatusMember(.init(memberUntilDate: 0)),
        )
    }

    // MARK: Private

    private let chatId: Int64
    private var originalTag = ""
    private let memberId: MessageSender
    private let service: any TelegramService
    private var originalPermissions = TelegramMemberPermissions()
    private var originalDuration = Duration.forever

    private var trimmedTag: String { tag.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var permissionsChanged: Bool { permissions != originalPermissions }

    /// The end of the restriction as a Unix time; 0 is forever.
    private var untilDate: Int {
        let day: TimeInterval = 24 * 60 * 60
        let end: Foundation.Date? =
            switch duration {
            case .forever: nil
            case .day: .now.addingTimeInterval(day)
            case .week: .now.addingTimeInterval(7 * day)
            case .month: .now.addingTimeInterval(30 * day)
            case .custom: Calendar.current.startOfDay(for: customEndDate)
            case .until(let date): date
            }
        return end.map { Int($0.timeIntervalSince1970) } ?? 0
    }

    /// Like Telegram's Member screen: changed permissions keep the restriction's end date, and the
    /// tag is saved on its own.
    private func saveMember() async throws {
        if canRestrict, permissionsChanged {
            _ = try await service.setChatMemberStatus(
                chatId: chatId,
                memberId: memberId,
                status: .chatMemberStatusRestricted(.init(
                    isMember: true,
                    permissions: permissions.limited(to: defaultPermissions).chatPermissions,
                    restrictedUntilDate: untilDate,
                )),
            )
            originalPermissions = permissions
            isNewException = false
        }
        let tag = trimmedTag
        if canEditTag, tag != originalTag, case .messageSenderUser(let user) = memberId {
            _ = try await service.setChatMemberTag(chatId: chatId, tag: tag, userId: user.userId)
            originalTag = tag
        }
    }
}
