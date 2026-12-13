// TelegramChatEventFormatter.swift

import Foundation
@preconcurrency import TDLibKit

/// Puts a group or channel's recent actions into words with Telegram-iOS's wording, looking up the
/// people and chats they mention and keeping what each entry can open.
@MainActor final class TelegramChatEventFormatter {
    // MARK: Lifecycle

    init(isChannel: Bool, service: any TelegramService) {
        self.isChannel = isChannel
        self.service = service
    }

    // MARK: Internal

    func entry(_ event: ChatEvent) async -> TelegramChatEventEntry {
        var entry = TelegramChatEventEntry(
            id: event.id.rawValue,
            date: Date(timeIntervalSince1970: TimeInterval(event.date)),
        )
        switch event.memberId {
        case .messageSenderUser(let user): entry.actorUserId = user.userId
        case .messageSenderChat(let chat): entry.actorChatId = chat.chatId
        }
        entry.actorName = await name(of: event.memberId)
        if let userId = entry.actorUserId, await userId == antiSpamBotUserId() {
            entry.isAntiSpam = true
        }
        let description = await describe(event.action, actor: entry.actorName, entry: &entry)
        entry.summary = description.summary
        entry.detail = description.detail
        entry.previous = description.previous
        return entry
    }

    // MARK: Private

    private struct Description {
        let summary: String
        var detail: String?
        var previous: String?
    }

    private let isChannel: Bool
    private let service: any TelegramService
    private var userNames = [Int64: String]()
    private var chatTitles = [Int64: String]()
    private var usernames = [Int64: String]()
    private var cachedAntiSpamBotUserId: Int64?

    /// What a restricted member may do; everything for anyone else.
    private static func restrictedPermissions(_ status: ChatMemberStatus)
    -> (permissions: ChatPermissions?, isRestricted: Bool) {
        if case .chatMemberStatusRestricted(let value) = status {
            return (value.permissions, true)
        }
        return (nil, false)
    }

    private static func adminRights(_ status: ChatMemberStatus) -> ChatAdministratorRights? {
        if case .chatMemberStatusAdministrator(let value) = status {
            return value.rights
        }
        return nil
    }

    /// Telegram's list of permission changes: "-" for what's now forbidden, "+" for what's allowed.
    /// Like Unigram, media changes are listed by type; Telegram-iOS doesn't show them.
    private static func permissionChanges(from old: ChatPermissions?, to new: ChatPermissions?) -> [String] {
        let names: [(KeyPath<ChatPermissions, Bool>, LocalizedStringResource)] = [
            (\.canSendBasicMessages, .recentActionRightSendMessages),
            (\.canSendPhotos, .chatPermissionsSendPhotos),
            (\.canSendVideos, .chatPermissionsSendVideos),
            (\.canSendAudios, .chatPermissionsSendMusic),
            (\.canSendDocuments, .chatPermissionsSendFiles),
            (\.canSendVoiceNotes, .chatPermissionsSendVoiceMessages),
            (\.canSendVideoNotes, .chatPermissionsSendVideoMessages),
            (\.canSendOtherMessages, .recentActionRightSendStickers),
            (\.canAddLinkPreviews, .recentActionRightEmbedLinks),
            (\.canSendPolls, .recentActionRightSendPolls),
            (\.canReactToMessages, .recentActionRightSendReactions),
            (\.canInviteUsers, .recentActionRightAddMembers),
            (\.canEditTag, .recentActionRightEditTags),
            (\.canPinMessages, .recentActionRightPinMessages),
            (\.canCreateTopics, .recentActionRightManageTopics),
            (\.canChangeInfo, .recentActionRightChangeInfo),
        ]
        var lines = [String]()
        for (keyPath, name) in names {
            let was = old?[keyPath: keyPath] ?? true
            let now = new?[keyPath: keyPath] ?? true
            if was, !now {
                lines.append(String(localized: .recentActionRightRemoved(String(localized: name))))
            } else if !was, now {
                lines.append(String(localized: .recentActionRightAdded(String(localized: name))))
            }
        }
        return lines
    }

    /// Telegram's admin privileges, in its order, for channels or groups.
    private static func adminRightNames(isChannel: Bool) -> [(
        KeyPath<ChatAdministratorRights, Bool>,
        LocalizedStringResource,
    )] {
        if isChannel {
            return [
                (\.canChangeInfo, .recentActionRightChangeInfo),
                (\.canPostMessages, .recentActionRightPostMessages),
                (\.canDeleteMessages, .recentActionRightDeleteMessagesOfOthers),
                (\.canEditMessages, .recentActionRightEditMessages),
                (\.canPostStories, .recentActionRightPostStories),
                (\.canDeleteStories, .recentActionRightDeleteStories),
                (\.canEditStories, .recentActionRightEditStories),
                (\.canInviteUsers, .recentActionRightInviteViaLink),
                (\.canManageTags, .recentActionRightEditTags),
                (\.canPinMessages, .recentActionRightPinMessages),
                (\.canPromoteMembers, .recentActionRightAddAdmins),
                (\.canManageDirectMessages, .recentActionRightManageDirect),
                (\.canManageVideoChats, .recentActionRightManageLiveStreams),
            ]
        }
        return [
            (\.canChangeInfo, .recentActionRightChangeInfo),
            (\.canDeleteMessages, .recentActionRightDeleteMessages),
            (\.canPostStories, .recentActionRightPostStories),
            (\.canDeleteStories, .recentActionRightDeleteStories),
            (\.canEditStories, .recentActionRightEditStories),
            (\.canRestrictMembers, .recentActionRightBanUsers),
            (\.canInviteUsers, .recentActionRightInviteViaLink),
            (\.canManageTags, .recentActionRightEditTags),
            (\.canPinMessages, .recentActionRightPinMessages),
            (\.canManageTopics, .recentActionRightManageTopics),
            (\.isAnonymous, .recentActionRightRemainAnonymous),
            (\.canPromoteMembers, .recentActionRightAddAdmins),
            (\.canManageVideoChats, .recentActionRightManageVoiceChats),
        ]
    }

    /// "+" for privileges gained, "-" for those lost.
    private static func rightChanges<Rights>(
        _ names: [(KeyPath<Rights, Bool>, LocalizedStringResource)],
        old: Rights?,
        new: Rights?,
    ) -> [String] {
        var lines = [String]()
        for (keyPath, name) in names {
            let was = old?[keyPath: keyPath] ?? false
            let now = new?[keyPath: keyPath] ?? false
            if !was, now {
                lines.append(String(localized: .recentActionRightAdded(String(localized: name))))
            } else if was, !now {
                lines.append(String(localized: .recentActionRightRemoved(String(localized: name))))
            }
        }
        return lines
    }

    private static func copyableText(_ content: MessageContent) -> String? {
        let text: String? =
            switch content {
            case .messageText(let value): value.text.text
            case .messagePhoto(let value): value.caption.text
            case .messageVideo(let value): value.caption.text
            case .messageAnimation(let value): value.caption.text
            case .messageDocument(let value): value.caption.text
            case .messageAudio(let value): value.caption.text
            case .messageVoiceNote(let value): value.caption.text
            default: nil
            }
        return text?.isEmpty == false ? text : nil
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func describe(
        _ action: ChatEventAction,
        actor: String,
        entry: inout TelegramChatEventEntry,
    ) async -> Description {
        switch action {
        case .chatEventMessageEdited(let value):
            await attach(value.newMessage, to: &entry)
            let isText =
                if case .messageText = value.newMessage.content {
                    true
                } else {
                    false
                }
            let old = telegramMessageContentDescription(value.oldMessage)
            return Description(
                summary: String(localized: isText
                    ? .recentActionMessageEdited(actor)
                    : .recentActionCaptionEdited(actor)),
                detail: telegramMessageContentDescription(value.newMessage),
                previous: String(localized: isText
                    ? .recentActionOriginalMessage(old)
                    : .recentActionOriginalCaption(old)),
            )
        case .chatEventMessageDeleted(let value):
            await attach(value.message, to: &entry)
            entry.isDeletion = true
            return Description(
                summary: String(localized: .recentActionMessageDeleted(actor)),
                detail: telegramMessageContentDescription(value.message),
            )
        case .chatEventMessagePinned(let value):
            await attach(value.message, to: &entry)
            return Description(
                summary: String(localized: .recentActionMessagePinned(actor)),
                detail: telegramMessageContentDescription(value.message),
            )
        case .chatEventMessageUnpinned(let value):
            await attach(value.message, to: &entry)
            return Description(
                summary: String(localized: .recentActionMessageUnpinned(actor)),
                detail: telegramMessageContentDescription(value.message),
            )
        case .chatEventPollStopped(let value):
            await attach(value.message, to: &entry)
            return Description(
                summary: String(localized: .recentActionPollStopped(actor)),
                detail: telegramMessageContentDescription(value.message),
            )
        case .chatEventMemberJoined:
            return Description(summary: String(localized: isChannel
                    ? .recentActionJoinedChannel(actor)
                    : .recentActionJoinedGroup(actor)))
        case .chatEventMemberJoinedByInviteLink(let value):
            entry.url = URL(string: value.inviteLink.inviteLink)
            let title = telegramInviteLinkTitle(value.inviteLink)
            return Description(summary: String(localized: value.viaChatFolderInviteLink
                    ? .recentActionJoinedViaFolderLink(actor, title)
                    : .recentActionJoinedViaLink(actor, title)))
        case .chatEventMemberJoinedByRequest(let value):
            let approver = await userName(value.approverUserId)
            if let link = value.inviteLink {
                entry.url = URL(string: link.inviteLink)
                return Description(summary: String(localized: .recentActionJoinedViaRequestLink(
                    actor,
                    telegramInviteLinkTitle(link),
                    approver,
                )))
            }
            return Description(summary: String(localized: .recentActionJoinedViaRequest(actor, approver)))
        case .chatEventMemberInvited(let value):
            return await Description(summary: String(localized: .recentActionInvited(
                actor,
                mention(value.userId, in: &entry),
            )))
        case .chatEventMemberLeft:
            return Description(summary: String(localized: isChannel
                    ? .recentActionLeftChannel(actor)
                    : .recentActionLeftGroup(actor)))
        case .chatEventMemberPromoted(let value):
            return await promotion(value, actor: actor, member: mention(value.userId, in: &entry))
        case .chatEventMemberRestricted(let value):
            let member: String =
                if case .messageSenderUser(let user) = value.memberId {
                    await mention(user.userId, in: &entry)
                } else {
                    await name(of: value.memberId)
                }
            return restriction(value, actor: actor, member: member)
        case .chatEventMemberTagChanged(let value):
            let member = await mention(value.userId, in: &entry)
            return value.newTag.isEmpty
                ? Description(summary: String(localized: .recentActionTagRemoved(actor, member)))
                : Description(summary: String(localized: .recentActionTagChanged(actor, member)), detail: value.newTag)
        case .chatEventMemberSubscriptionExtended:
            return Description(summary: String(localized: .recentActionSubscriptionExtended(actor)))
        case .chatEventAvailableReactionsChanged(let value):
            return Description(summary: reactions(value.newAvailableReactions, actor: actor))
        case .chatEventBackgroundChanged(let value):
            return Description(summary: value.newBackground == nil
                ? String(localized: .recentActionBackgroundRemoved(actor))
                : String(localized: .recentActionBackgroundChanged(actor)))
        case .chatEventDescriptionChanged(let value):
            return Description(
                summary: String(localized: isChannel
                    ? .recentActionChannelDescriptionChanged(actor)
                    : .recentActionGroupDescriptionChanged(actor)),
                detail: value.newDescription.isEmpty ? nil : value.newDescription,
                previous: value.oldDescription.isEmpty
                    ? nil
                    : String(localized: .recentActionPreviousDescription(value.oldDescription)),
            )
        case .chatEventEmojiStatusChanged(let value):
            return Description(summary: value.newEmojiStatus == nil
                ? String(localized: .recentActionEmojiStatusRemoved(actor))
                : String(localized: .recentActionEmojiStatusChanged(actor)))
        case .chatEventLinkedChatChanged(let value):
            return await Description(summary: linkedChat(value, actor: actor))
        case .chatEventLocationChanged(let value):
            if let location = value.newLocation {
                return Description(summary: String(localized: .recentActionLocationChanged(actor, location.address)))
            }
            return Description(summary: String(localized: .recentActionLocationRemoved(actor)))
        case .chatEventMessageAutoDeleteTimeChanged(let value):
            if value.newMessageAutoDeleteTime == 0 {
                return Description(summary: String(localized: .recentActionAutoDeleteOff(actor)))
            }
            let duration = Duration.seconds(value.newMessageAutoDeleteTime)
                .formatted(.units(allowed: [.weeks, .days, .hours, .minutes, .seconds], width: .wide))
            return Description(summary: String(localized: .recentActionAutoDeleteSet(actor, duration)))
        case .chatEventPermissionsChanged(let value):
            let changes = Self.permissionChanges(from: value.oldPermissions, to: value.newPermissions)
            return Description(
                summary: String(localized: .recentActionPermissionsChanged(actor)),
                detail: changes.isEmpty ? nil : changes.joined(separator: "\n"),
            )
        case .chatEventPhotoChanged(let value):
            return Description(summary: value.newPhoto == nil
                ? String(localized: .recentActionPhotoRemoved(actor))
                : String(localized: .recentActionPhotoChanged(actor)))
        case .chatEventSlowModeDelayChanged(let value):
            return Description(summary: value.newSlowModeDelay == 0
                ? String(localized: .recentActionSlowModeOff(actor))
                : String(localized: .recentActionSlowModeSet(
                    actor,
                    telegramSlowModeDescription(value.newSlowModeDelay),
                )))
        case .chatEventStickerSetChanged(let value):
            entry.stickerSetId = value.newStickerSetId.rawValue == 0 ? nil : value.newStickerSetId.rawValue
            return Description(summary: value.newStickerSetId.rawValue == 0
                ? String(localized: .recentActionStickerSetRemoved(actor))
                : String(localized: .recentActionStickerSetChanged(actor)))
        case .chatEventCustomEmojiStickerSetChanged(let value):
            entry.stickerSetId = value.newStickerSetId.rawValue == 0 ? nil : value.newStickerSetId.rawValue
            return Description(summary: value.newStickerSetId.rawValue == 0
                ? String(localized: .recentActionEmojiPackRemoved(actor))
                : String(localized: .recentActionEmojiPackChanged(actor)))
        case .chatEventTitleChanged(let value):
            return Description(summary: String(localized: isChannel
                    ? .recentActionChannelRenamed(actor, value.newTitle)
                    : .recentActionGroupRenamed(actor, value.newTitle)))
        case .chatEventUsernameChanged(let value):
            if !value.newUsername.isEmpty {
                entry.url = URL(string: telegramPublicLink(username: value.newUsername))
            }
            return username(new: value.newUsername, old: value.oldUsername, actor: actor)
        case .chatEventActiveUsernamesChanged(let value):
            if value.newUsernames.isEmpty {
                return Description(summary: String(localized: isChannel
                        ? .recentActionChannelLinkRemoved(actor)
                        : .recentActionLinkRemoved(actor)))
            }
            entry.url = value.newUsernames.first.flatMap { URL(string: telegramPublicLink(username: $0)) }
            return Description(
                summary: String(localized: isChannel
                    ? .recentActionChannelLinksChanged(actor)
                    : .recentActionGroupLinksChanged(actor)),
                detail: value.newUsernames.map(telegramPublicLink(username:)).joined(separator: "\n"),
            )
        case .chatEventAccentColorChanged:
            return Description(summary: String(localized: .recentActionNameColourChanged(actor)))
        case .chatEventProfileAccentColorChanged:
            return Description(summary: String(localized: .recentActionProfileColourChanged(actor)))
        case .chatEventHasProtectedContentToggled(let value):
            return Description(summary: value.hasProtectedContent
                ? String(localized: .recentActionSavingRestricted(actor))
                : String(localized: .recentActionSavingAllowed(actor)))
        case .chatEventInvitesToggled(let value):
            return Description(summary: value.canInviteUsers
                ? String(localized: .recentActionInvitesOn(actor))
                : String(localized: .recentActionInvitesOff(actor)))
        case .chatEventIsAllHistoryAvailableToggled(let value):
            return Description(summary: value.isAllHistoryAvailable
                ? String(localized: .recentActionHistoryVisible(actor))
                : String(localized: .recentActionHistoryHidden(actor)))
        case .chatEventHasAggressiveAntiSpamEnabledToggled(let value):
            return Description(summary: value.hasAggressiveAntiSpamEnabled
                ? String(localized: .recentActionAntiSpamOn(actor))
                : String(localized: .recentActionAntiSpamOff(actor)))
        case .chatEventSignMessagesToggled(let value):
            return Description(summary: value.signMessages
                ? String(localized: .recentActionSignaturesOn(actor))
                : String(localized: .recentActionSignaturesOff(actor)))
        case .chatEventShowMessageSenderToggled(let value):
            return Description(summary: value.showMessageSender
                ? String(localized: .recentActionAuthorProfilesOn(actor))
                : String(localized: .recentActionAuthorProfilesOff(actor)))
        case .chatEventAutomaticTranslationToggled(let value):
            return Description(summary: value.hasAutomaticTranslation
                ? String(localized: .recentActionTranslationOn(actor))
                : String(localized: .recentActionTranslationOff(actor)))
        case .chatEventInviteLinkEdited(let value):
            entry.url = URL(string: value.newInviteLink.inviteLink)
            return Description(summary: String(localized: .recentActionInviteLinkEdited(
                actor,
                telegramInviteLinkTitle(value.newInviteLink),
            )))
        case .chatEventInviteLinkRevoked(let value):
            entry.url = URL(string: value.inviteLink.inviteLink)
            return Description(summary: String(localized: .recentActionInviteLinkRevoked(
                actor,
                telegramInviteLinkTitle(value.inviteLink),
            )))
        case .chatEventInviteLinkDeleted(let value):
            entry.url = URL(string: value.inviteLink.inviteLink)
            return Description(summary: String(localized: .recentActionInviteLinkDeleted(
                actor,
                telegramInviteLinkTitle(value.inviteLink),
            )))
        case .chatEventVideoChatCreated:
            return Description(summary: String(localized: isChannel
                    ? .recentActionLiveStreamStarted(actor)
                    : .recentActionVideoChatStarted(actor)))
        case .chatEventVideoChatEnded:
            return Description(summary: String(localized: isChannel
                    ? .recentActionLiveStreamEnded(actor)
                    : .recentActionVideoChatEnded(actor)))
        case .chatEventVideoChatMuteNewParticipantsToggled(let value):
            return Description(summary: value.muteNewParticipants
                ? String(localized: .recentActionNewParticipantsMuted(actor))
                : String(localized: .recentActionNewParticipantsCanSpeak(actor)))
        case .chatEventVideoChatParticipantIsMutedToggled(let value):
            let participant = await name(of: value.participantId)
            return Description(summary: value.isMuted
                ? String(localized: .recentActionParticipantMuted(actor, participant))
                : String(localized: .recentActionParticipantUnmuted(actor, participant)))
        case .chatEventVideoChatParticipantVolumeLevelChanged(let value):
            let participant = await name(of: value.participantId)
            let volume = (Double(value.volumeLevel) / 10000).formatted(.percent)
            return Description(summary: String(localized: .recentActionParticipantVolume(actor, participant, volume)))
        case .chatEventIsForumToggled(let value):
            return Description(summary: value.isForum
                ? String(localized: .recentActionTopicsOn(actor))
                : String(localized: .recentActionTopicsOff(actor)))
        case .chatEventForumTopicCreated(let value):
            return Description(summary: String(localized: .recentActionTopicCreated(actor, value.topicInfo.name)))
        case .chatEventForumTopicEdited(let value):
            let old = value.oldTopicInfo.name
            let new = value.newTopicInfo.name
            return Description(summary: old == new
                ? String(localized: .recentActionTopicEdited(actor, new))
                : String(localized: .recentActionTopicRenamed(actor, old, new)))
        case .chatEventForumTopicToggleIsClosed(let value):
            return Description(summary: value.topicInfo.isClosed
                ? String(localized: .recentActionTopicClosed(actor, value.topicInfo.name))
                : String(localized: .recentActionTopicReopened(actor, value.topicInfo.name)))
        case .chatEventForumTopicToggleIsHidden(let value):
            return Description(summary: value.topicInfo.isHidden
                ? String(localized: .recentActionTopicHidden(actor, value.topicInfo.name))
                : String(localized: .recentActionTopicUnhidden(actor, value.topicInfo.name)))
        case .chatEventForumTopicDeleted(let value):
            return Description(summary: String(localized: .recentActionTopicDeleted(actor, value.topicInfo.name)))
        case .chatEventForumTopicPinned(let value):
            if let topic = value.newTopicInfo {
                return Description(summary: String(localized: .recentActionTopicPinned(actor, topic.name)))
            }
            return Description(summary: String(localized: .recentActionTopicUnpinned(
                actor,
                value.oldTopicInfo?.name ?? "",
            )))
        }
    }

    /// Like Telegram: ownership moving, someone promoted or demoted, or which privileges changed.
    private func promotion(_ value: ChatEventMemberPromoted, actor: String, member: String) -> Description {
        if case .chatMemberStatusCreator = value.newStatus {
            return Description(summary: String(localized: .recentActionOwnershipTransferred(actor, member)))
        }
        let old = Self.adminRights(value.oldStatus)
        let new = Self.adminRights(value.newStatus)
        let changes = Self.rightChanges(Self.adminRightNames(isChannel: isChannel), old: old, new: new)
        let summary =
            switch (old != nil, new != nil) {
            case (false, true): String(localized: .recentActionPromoted(actor, member))
            case (true, false): String(localized: .recentActionDemoted(actor, member))
            default: String(localized: .recentActionAdminRightsChanged(actor, member))
            }
        return Description(summary: summary, detail: changes.isEmpty ? nil : changes.joined(separator: "\n"))
    }

    /// Like Telegram: banned, unbanned, or until when and which permissions changed.
    private func restriction(_ value: ChatEventMemberRestricted, actor: String, member: String) -> Description {
        if case .chatMemberStatusBanned = value.newStatus {
            return Description(summary: String(localized: .recentActionBanned(actor, member)))
        }
        if case .chatMemberStatusBanned = value.oldStatus {
            return Description(summary: String(localized: .recentActionUnbanned(actor, member)))
        }
        let old = Self.restrictedPermissions(value.oldStatus)
        let new = Self.restrictedPermissions(value.newStatus)
        // Like Telegram: until when, or "now:" when only the end changed.
        var lines = [String]()
        let isChanged = old.permissions != new.permissions
        if case .chatMemberStatusRestricted(let restricted) = value.newStatus, restricted.restrictedUntilDate != 0 {
            let date = Date(timeIntervalSince1970: TimeInterval(restricted.restrictedUntilDate))
                .formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
            lines.append(String(localized: isChanged
                    ? .recentActionRestrictedUntil(date)
                    : .recentActionRestrictedNow(date)))
        } else {
            let forever = String(localized: .recentActionRestrictedForever)
            lines.append(isChanged ? forever : String(localized: .recentActionRestrictedNow(forever)))
        }
        lines += Self.permissionChanges(from: old.permissions, to: new.permissions)
        let summary = String(localized: new.isRestricted
            ? .recentActionRestrictionsChanged(actor, member)
            : .recentActionRestrictionsRemoved(actor, member))
        return Description(summary: summary, detail: lines.isEmpty ? nil : lines.joined(separator: "\n"))
    }

    /// The message an entry is about, for its menu: its text and who sent it.
    private func attach(_ message: Message, to entry: inout TelegramChatEventEntry) async {
        entry.messageId = message.id
        entry.messageText = Self.copyableText(message.content)
        if case .messageSenderUser(let user) = message.senderId {
            entry.messageSenderUserId = user.userId
        }
        entry.messageSenderName = await name(of: message.senderId)
    }

    /// A member's name, with their @username like Telegram, remembered as what the entry is about.
    private func mention(_ userId: Int64, in entry: inout TelegramChatEventEntry) async -> String {
        let name = await userName(userId)
        entry.memberUserId = userId
        entry.memberName = name
        if let username = usernames[userId] {
            return String(localized: .recentActionNameWithUsername(name, "@\(username)"))
        }
        return name
    }

    private func antiSpamBotUserId() async -> Int64? {
        if let cachedAntiSpamBotUserId {
            return cachedAntiSpamBotUserId
        }
        guard case .optionValueInteger(let value) = try? await service.getOption(name: "anti_spam_bot_user_id")
        else { return nil }
        cachedAntiSpamBotUserId = value.value.rawValue
        return cachedAntiSpamBotUserId
    }

    private func reactions(_ reactions: ChatAvailableReactions, actor: String) -> String {
        switch reactions {
        case .chatAvailableReactionsAll:
            return String(localized: .recentActionReactionsAll(actor))
        case .chatAvailableReactionsSome(let some) where some.reactions.isEmpty:
            return String(localized: .recentActionReactionsOff(actor))
        case .chatAvailableReactionsSome(let some):
            let list = some.reactions.map(telegramReactionName).formatted(.list(type: .and))
            return String(localized: .recentActionReactionsChanged(actor, list))
        }
    }

    private func linkedChat(_ value: ChatEventLinkedChatChanged, actor: String) async -> String {
        if value.newLinkedChatId != 0 {
            let title = await chatTitle(value.newLinkedChatId)
            return String(localized: isChannel
                ? .recentActionDiscussionGroupLinked(actor, title)
                : .recentActionChannelLinked(actor, title))
        }
        let title = await chatTitle(value.oldLinkedChatId)
        return String(localized: isChannel
            ? .recentActionDiscussionGroupUnlinked(actor, title)
            : .recentActionChannelUnlinked(actor, title))
    }

    private func username(new: String, old: String, actor: String) -> Description {
        let previous = old.isEmpty
            ? nil
            : String(localized: .recentActionPreviousLink(telegramPublicLink(username: old)))
        if new.isEmpty {
            return Description(
                summary: String(localized: isChannel
                    ? .recentActionChannelLinkRemoved(actor)
                    : .recentActionLinkRemoved(actor)),
                previous: previous,
            )
        }
        return Description(
            summary: String(localized: isChannel
                ? .recentActionChannelLinkChanged(actor)
                : .recentActionGroupLinkChanged(actor)),
            detail: telegramPublicLink(username: new),
            previous: previous,
        )
    }

    private func name(of sender: MessageSender) async -> String {
        switch sender {
        case .messageSenderUser(let user): await userName(user.userId)
        case .messageSenderChat(let chat): await chatTitle(chat.chatId)
        }
    }

    private func userName(_ userId: Int64) async -> String {
        if let cached = userNames[userId] {
            return cached
        }
        guard let user = try? await service.getUser(userId: userId) else {
            return String(localized: .commonUnknown)
        }
        let name = telegramUserDisplayName(user)
        userNames[userId] = name
        if let username = user.usernames?.activeUsernames.first {
            usernames[userId] = username
        }
        return name
    }

    private func chatTitle(_ chatId: Int64) async -> String {
        if let cached = chatTitles[chatId] {
            return cached
        }
        guard let chat = try? await service.getChat(chatId: chatId) else {
            return String(localized: .commonUnknown)
        }
        chatTitles[chatId] = chat.title
        return chat.title
    }
}
