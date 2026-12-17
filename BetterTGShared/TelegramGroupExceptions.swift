// TelegramGroupExceptions.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

// MARK: - TelegramGroupExceptions

/// What Telegram's Permissions screen shows below the permissions of a supergroup: how many people
/// were removed, the boosts that lift restrictions, and the members with exceptions.
@MainActor @Observable final class TelegramGroupExceptions {
    // MARK: Lifecycle

    init(service: any TelegramService) {
        self.service = service
    }

    // MARK: Internal

    struct Exception: Identifiable {
        let member: TelegramChatInfoMember
        let permissions: TelegramMemberPermissions

        var id: MessageSender { member.id }
    }

    /// The boosts Telegram offers for lifting restrictions.
    static let boostCounts = 1...5

    private(set) var exceptions = [Exception]()
    private(set) var removedCount = 0
    /// How many boosts let a member skip the restrictions; 0 when boosters are restricted too.
    private(set) var unrestrictBoostCount = 0

    func load(supergroupId: Int64) async {
        self.supergroupId = supergroupId
        if let full = try? await service.getSupergroupFullInfo(supergroupId: supergroupId) {
            removedCount = full.bannedCount
            unrestrictBoostCount = full.unrestrictBoostCount
        }
        var loaded = [Exception]()
        var offset = 0
        // Like Telegram's list, the first 200.
        while offset < 200, !Task.isCancelled {
            guard let page = try? await service.getSupergroupMembers(
                filter: .supergroupMembersFilterRestricted(.init(query: "")),
                limit: 50,
                offset: offset,
                supergroupId: supergroupId,
            ) else { break }
            let restricted = page.members.compactMap(Self.restriction)
            let service = service
            let users = await restricted.map(\.userId).concurrentCompactMap { try? await service.getUser(userId: $0) }
            let usersById = Dictionary(users.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            loaded += restricted.compactMap { restriction in
                usersById[restriction.userId].map {
                    Exception(member: TelegramChatInfoMember(user: $0), permissions: restriction.permissions)
                }
            }
            offset += page.members.count
            guard !page.members.isEmpty, offset < page.totalCount else { break }
        }
        guard !Task.isCancelled else { return }
        exceptions = loaded
    }

    func setUnrestrictBoostCount(_ count: Int) async throws {
        guard let supergroupId, count != unrestrictBoostCount else { return }
        let previous = unrestrictBoostCount
        unrestrictBoostCount = count
        do {
            _ = try await service.setSupergroupUnrestrictBoostCount(
                supergroupId: supergroupId,
                unrestrictBoostCount: count,
            )
        } catch {
            unrestrictBoostCount = previous
            throw error
        }
    }

    // MARK: Private

    private let service: any TelegramService
    private var supergroupId: Int64?

    private static func restriction(_ member: ChatMember) -> (userId: Int64, permissions: TelegramMemberPermissions)? {
        guard case .chatMemberStatusRestricted(let status) = member.status,
              case .messageSenderUser(let sender) = member.memberId
        else { return nil }
        return (sender.userId, TelegramMemberPermissions(status.permissions))
    }
}

/// What a member can't do that the others can, like "no media, no polls", as Telegram's list of
/// exceptions says it. When no media at all is allowed, the media kinds go as one.
func telegramExceptionSummary(
    _ permissions: TelegramMemberPermissions,
    defaults: TelegramMemberPermissions,
    isForum: Bool,
) -> String {
    let media = TelegramMemberPermissions.mediaPermissions
    let noMedia = !media.contains { permissions[keyPath: $0] }
    var parts = [LocalizedStringResource]()
    func add(_ keyPath: KeyPath<TelegramMemberPermissions, Bool>, _ text: LocalizedStringResource) {
        if defaults[keyPath: keyPath], !permissions[keyPath: keyPath] {
            parts.append(text)
        }
    }
    add(\.sendsMessages, .exceptionNoMessages)
    if noMedia, media.contains(where: { defaults[keyPath: $0] }) {
        parts.append(.exceptionNoMedia)
    } else if !noMedia {
        add(\.sendsPhotos, .exceptionNoPhotos)
        add(\.sendsVideos, .exceptionNoVideos)
        add(\.sendsStickersAndGIFs, .exceptionNoGIFs)
        add(\.sendsMusic, .exceptionNoMusic)
        add(\.sendsFiles, .exceptionNoFiles)
        add(\.sendsVoiceNotes, .exceptionNoAudioMessages)
        add(\.sendsVideoNotes, .exceptionNoVideoMessages)
        add(\.embedsLinks, .exceptionNoLinks)
        add(\.sendsPolls, .exceptionNoPolls)
        add(\.reacts, .exceptionNoReactions)
    }
    add(\.addsMembers, .exceptionNoAddMembers)
    add(\.pinsMessages, .exceptionNoPin)
    if isForum {
        add(\.createsTopics, .exceptionNoTopics)
    }
    add(\.changesInfo, .exceptionNoInfo)
    add(\.editsOwnTag, .exceptionNoTag)
    return parts.map { String(localized: $0) }.formatted(.list(type: .and, width: .narrow))
}
