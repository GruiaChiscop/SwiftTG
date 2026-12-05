// MacConversationHeader.swift

import Foundation
import SwiftUI
import TDLibKit

// MARK: - MacConversationHeader

struct MacConversationHeader: View {
    let title: String
    let status: String?
    /// Set while viewing a single forum topic - shows a leading "back to topics" chevron before
    /// the title, mirroring iOS's back-button-to-the-parent-chat treatment for topic-scoped views.
    var onGoBack: (() -> Void)?
    let onOpenInfo: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            if let onGoBack {
                Button(action: onGoBack) {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text(.macHeaderBackToTopics))
            }

            Button(action: onOpenInfo) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)

                    if let status, !status.isEmpty {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// MARK: - MacSessionModel Conversation Header

extension MacSessionModel {
    var conversationHeaderStatus: String? {
        if conversationHeaderActivities.count > 1 {
            return String(localized: .macHeaderPeopleActive(conversationHeaderActivities.count))
        }
        if let action = conversationHeaderActivities.values.first {
            return macConversationActionDescription(action)
        }
        guard let base = conversationHeaderBaseStatus else { return nil }
        if conversationHeaderOnlineMemberCount > 0, isOpenedChatGroup {
            return String(localized: .chatStatusOnlineCount(base, conversationHeaderOnlineMemberCount.formatted()))
        }
        return base
    }

    private var isOpenedChatGroup: Bool {
        switch openedChatType {
        case .chatTypeBasicGroup: true
        case .chatTypeSupergroup(let value): !value.isChannel
        default: false
        }
    }

    func prepareConversationHeader(for chatId: Int64, fallbackKind: ChatListItemKind?) {
        conversationHeaderTask?.cancel()
        conversationHeaderTask = nil
        conversationHeaderPresenceExpiryTask?.cancel()
        conversationHeaderPresenceExpiryTask = nil
        openedChatType = nil
        conversationHeaderActivities = [:]
        conversationHeaderOnlineMemberCount = 0
        conversationHeaderBaseStatus = fallbackKind.flatMap(macConversationFallbackStatus)
        composerPlaceholder = nil

        conversationHeaderTask = Task { [weak self] in
            guard let self,
                  let chat = try? await service.getChat(chatId: chatId),
                  !Task.isCancelled,
                  openedChatId == chatId
            else { return }

            openedChatType = chat.type
            switch chat.type {
            case .chatTypePrivate(let privateChat):
                guard let user = try? await service.getUser(userId: privateChat.userId),
                      !Task.isCancelled,
                      openedChatId == chatId
                else { return }
                applyConversationHeaderUserStatus(user)
            case .chatTypeSecret(let secretChat):
                guard let user = try? await service.getUser(userId: secretChat.userId),
                      !Task.isCancelled,
                      openedChatId == chatId
                else { return }
                applyConversationHeaderUserStatus(user)
            case .chatTypeBasicGroup(let basicGroupChat):
                guard let group = try? await service.getBasicGroup(basicGroupId: basicGroupChat.basicGroupId),
                      !Task.isCancelled,
                      openedChatId == chatId
                else { return }
                let fullInfo = group.memberCount == 0
                    ? try? await service.getBasicGroupFullInfo(basicGroupId: basicGroupChat.basicGroupId)
                    : nil
                let memberCount = group.memberCount > 0 ? group.memberCount : fullInfo?.members.count ?? 0
                conversationHeaderBaseStatus = macConversationGroupStatus(memberCount: memberCount)
            case .chatTypeSupergroup(let supergroupChat):
                guard let group = try? await service.getSupergroup(supergroupId: supergroupChat.supergroupId),
                      !Task.isCancelled,
                      openedChatId == chatId
                else { return }
                let fullInfo = group.memberCount == 0
                    ? try? await service.getSupergroupFullInfo(supergroupId: supergroupChat.supergroupId)
                    : nil
                let memberCount = group.memberCount > 0 ? group.memberCount : fullInfo?.memberCount ?? 0
                conversationHeaderBaseStatus = macConversationSupergroupStatus(
                    isChannel: group.isChannel,
                    memberCount: memberCount,
                )
                composerPlaceholder = telegramComposerPlaceholder(
                    isChannel: group.isChannel,
                    defaultDisableNotification: chat.defaultDisableNotification,
                    status: group.status,
                )
            }
        }
    }

    func handleConversationHeaderUpdate(_ update: Update) {
        guard let openedChatType else { return }

        switch update {
        case .updateUserStatus(let value):
            guard macConversationUserId(openedChatType) == value.userId else { return }
            applyConversationHeaderPresence(value.status)
        case .updateUser(let value):
            guard macConversationUserId(openedChatType) == value.user.id else { return }
            applyConversationHeaderUserStatus(value.user)
        case .updateBasicGroup(let value):
            guard case .chatTypeBasicGroup(let chatType) = openedChatType,
                  chatType.basicGroupId == value.basicGroup.id
            else { return }
            conversationHeaderBaseStatus = macConversationGroupStatus(memberCount: value.basicGroup.memberCount)
        case .updateSupergroup(let value):
            guard case .chatTypeSupergroup(let chatType) = openedChatType,
                  chatType.supergroupId == value.supergroup.id
            else { return }
            conversationHeaderBaseStatus = macConversationSupergroupStatus(
                isChannel: value.supergroup.isChannel,
                memberCount: value.supergroup.memberCount,
            )
            if !value.supergroup.isChannel {
                composerPlaceholder = telegramIsAnonymousAdmin(value.supergroup.status)
                    ? String(localized: .composerPlaceholderSendAnonymously)
                    : nil
            }
        case .updateChatDefaultDisableNotification(let value):
            guard case .chatTypeSupergroup(let chatType) = openedChatType,
                  chatType.isChannel,
                  value.chatId == openedChatId
            else { return }
            composerPlaceholder = String(
                localized: value.defaultDisableNotification
                    ? .composerPlaceholderSilentBroadcast
                    : .composerPlaceholderBroadcast,
            )
        case .updateBasicGroupFullInfo(let value):
            guard case .chatTypeBasicGroup(let chatType) = openedChatType,
                  chatType.basicGroupId == value.basicGroupId
            else { return }
            conversationHeaderBaseStatus = macConversationGroupStatus(
                memberCount: value.basicGroupFullInfo.members.count,
            )
        case .updateSupergroupFullInfo(let value):
            guard case .chatTypeSupergroup(let chatType) = openedChatType,
                  chatType.supergroupId == value.supergroupId
            else { return }
            conversationHeaderBaseStatus = macConversationSupergroupStatus(
                isChannel: chatType.isChannel,
                memberCount: value.supergroupFullInfo.memberCount,
            )
        case .updateChatAction(let value):
            guard value.chatId == openedChatId, openedTopic == nil || value.topicId == openedTopic else { return }
            if case .chatActionCancel = value.action {
                conversationHeaderActivities[value.senderId] = nil
            } else {
                conversationHeaderActivities[value.senderId] = value.action
            }
        case .updateChatOnlineMemberCount(let value):
            guard value.chatId == openedChatId else { return }
            conversationHeaderOnlineMemberCount = value.onlineMemberCount
        default:
            break
        }
    }

    /// Header status for a 1:1 peer. Bots and deleted accounts have no expiring presence, so they
    /// take the plain-string path; everyone else goes through `applyConversationHeaderPresence`,
    /// which arms the stale-"Online" timer.
    func applyConversationHeaderUserStatus(_ user: User) {
        switch user.type {
        case .userTypeBot:
            conversationHeaderPresenceExpiryTask?.cancel()
            conversationHeaderPresenceExpiryTask = nil
            conversationHeaderBaseStatus = String(localized: .macHeaderBot)
        case .userTypeDeleted:
            conversationHeaderPresenceExpiryTask?.cancel()
            conversationHeaderPresenceExpiryTask = nil
            conversationHeaderBaseStatus = String(localized: .macHeaderDeletedAccount)
        case .userTypeRegular, .userTypeUnknown:
            applyConversationHeaderPresence(user.status)
        }
    }

    /// Renders `status` and, while the peer is inside their online window, arms a single one-shot
    /// timer that recomputes it the instant that window lapses. `telegramUserPresenceDescription`
    /// is wall-clock aware, so recomputing from the same `status` after the deadline yields the
    /// right "last seen" line without a fabricated status or polling. Mirrors
    /// `ChatVM.applyUserPresence` on iOS.
    func applyConversationHeaderPresence(_ status: UserStatus) {
        conversationHeaderPresenceExpiryTask?.cancel()
        conversationHeaderPresenceExpiryTask = nil

        conversationHeaderBaseStatus = telegramUserPresenceDescription(status)

        guard let delay = telegramPresencePhraseChangeDelay(for: status) else { return }
        let expectedChatId = openedChatId
        conversationHeaderPresenceExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled, openedChatId == expectedChatId else { return }
            applyConversationHeaderPresence(status)
        }
    }
}

// MARK: - Formatting

private func macConversationFallbackStatus(_ kind: ChatListItemKind) -> String? {
    switch kind {
    case .privateChat: nil
    case .secretChat: String(localized: .chatKindSecretChat)
    case .group: String(localized: .chatStatusGroup)
    case .channel: String(localized: .chatStatusChannel)
    }
}

private func macConversationUserId(_ chatType: ChatType) -> Int64? {
    switch chatType {
    case .chatTypePrivate(let value): value.userId
    case .chatTypeSecret(let value): value.userId
    case .chatTypeBasicGroup, .chatTypeSupergroup: nil
    }
}

private func macConversationGroupStatus(memberCount: Int) -> String {
    guard memberCount > 0 else { return String(localized: .chatStatusGroup) }
    return String(localized: .chatInfoMemberCount(memberCount))
}

private func macConversationSupergroupStatus(isChannel: Bool, memberCount: Int) -> String {
    guard memberCount > 0 else { return String(localized: isChannel ? .chatStatusChannel : .chatStatusGroup) }
    if isChannel {
        return String(localized: .chatInfoSubscriberCount(memberCount))
    }
    return macConversationGroupStatus(memberCount: memberCount)
}

private func macConversationActionDescription(_ action: ChatAction) -> String? {
    switch action {
    case .chatActionTyping: String(localized: .macChatActionTyping)
    case .chatActionRecordingVideo: String(localized: .macChatActionRecordingVideo)
    case .chatActionUploadingVideo: String(localized: .macChatActionUploadingVideo)
    case .chatActionRecordingVoiceNote: String(localized: .macChatActionRecordingVoice)
    case .chatActionUploadingVoiceNote: String(localized: .macChatActionUploadingVoice)
    case .chatActionUploadingPhoto: String(localized: .macChatActionUploadingPhoto)
    case .chatActionUploadingDocument: String(localized: .macChatActionUploadingFile)
    case .chatActionChoosingSticker: String(localized: .macChatActionChoosingSticker)
    case .chatActionChoosingLocation: String(localized: .macChatActionChoosingLocation)
    case .chatActionChoosingContact: String(localized: .macChatActionChoosingContact)
    case .chatActionStartPlayingGame: String(localized: .macChatActionPlayingGame)
    case .chatActionRecordingVideoNote: String(localized: .macChatActionRecordingVideoMessage)
    case .chatActionUploadingVideoNote: String(localized: .macChatActionUploadingVideoMessage)
    case .chatActionWatchingAnimations: String(localized: .macChatActionWatchingAnimation)
    case .chatActionCancel: nil
    }
}
