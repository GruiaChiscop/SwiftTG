// TelegramRestrictionEditor.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// Restricts one member of a supergroup, or changes or deletes that exception, like Telegram's
/// Exception screen. Permissions turned off for every member stay off.
@MainActor @Observable final class TelegramRestrictionEditor {
    // MARK: Lifecycle

    init(chatId: Int64, memberId: MessageSender, service: any TelegramService) {
        self.chatId = chatId
        self.memberId = memberId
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

    private(set) var isLoaded = false
    private(set) var isNewException = true
    private(set) var isForum = false
    private(set) var isSaving = false
    /// What every member may do; a permission that's off here can't be given to one member.
    private(set) var defaultPermissions = TelegramMemberPermissions()

    var permissions = TelegramMemberPermissions()
    var duration = Duration.forever
    /// The day a Custom restriction ends.
    var customEndDate = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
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
        isNewException || permissions != originalPermissions || duration != originalDuration || duration == .custom
    }
    var canSave: Bool { !isSaving && hasChanges }

    func load() async throws {
        let chat = try await service.getChat(chatId: chatId)
        guard case .chatTypeSupergroup(let type) = chat.type else { return }
        let group = try await service.getSupergroup(supergroupId: type.supergroupId)
        let member = try await service.getChatMember(chatId: chatId, memberId: memberId)
        isForum = group.isForum
        defaultPermissions = TelegramMemberPermissions(chat.permissions)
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
    private let memberId: MessageSender
    private let service: any TelegramService
    private var originalPermissions = TelegramMemberPermissions()
    private var originalDuration = Duration.forever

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
}
