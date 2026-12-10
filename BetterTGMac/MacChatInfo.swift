// MacChatInfo.swift

import AppKit
import SwiftUI
import TDLibKit

// MARK: - MacChatInfoView

struct MacChatInfoView: View {
    // MARK: Internal

    @Bindable var model: MacSessionModel

    let chat: ChatListItemState

    var body: some View {
        NavigationStack {
            Group {
                if let info {
                    List {
                        identitySection(info)
                        notificationsSection()
                        autoDeleteSection(info)
                        detailsSections(info)
                        sharedMediaSection(info)
                        unofficialAppWarningSection(info)
                        membersSection(info)
                        actionsSection(info)
                    }
                    .listStyle(.inset)
                } else if isLoading {
                    ProgressView(.chatInfoLoading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView(
                        String(localized: .chatInfoUnavailableTitle),
                        systemImage: "exclamationmark.triangle",
                        description: Text(.chatInfoUnavailableMessage),
                    )
                }
            }
            .navigationTitle(Text(.chatInfoTitle))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(.commonDone) { dismiss() }
                }
            }
        }
        .frame(minWidth: 520, idealWidth: 620, minHeight: 560, idealHeight: 720)
        .task(id: chat.chatId) { await loadInfo() }
        .sheet(item: $memberListFilter) { filter in
            MacChatMembersView(model: model, chat: chat, filter: filter) { senderId in
                memberListFilter = nil
                dismiss()
                model.activateChatInfoMember(senderId)
            }
        }
        .sheet(isPresented: $showsCommonGroups) {
            if let userId = info?.commonGroupsUserId {
                MacCommonGroupsView(model: model, userId: userId, expectedCount: info?.commonGroupCount ?? 0) { chat in
                    showsCommonGroups = false
                    dismiss()
                    model.activateChatInfoChat(chat)
                }
            }
        }
        .sheet(isPresented: $showsSharedMedia) {
            MacSharedMediaView(model: model, chat: currentChat) { messageId in
                showsSharedMedia = false
                Task { @MainActor in
                    await Task.yield()
                    dismiss()
                    model.activateChat(chat.chatId, messageId: messageId)
                }
            }
        }
        .sheet(item: $reportRequest) { request in
            TelegramReportView(service: model.service, request: request)
                .frame(minWidth: 380, minHeight: 320)
        }
        .sheet(isPresented: $showsAddContact) {
            if let info, let userId = info.privateChatUserId {
                AddContactSheet(
                    userId: userId,
                    firstName: info.contactFirstName,
                    lastName: info.contactLastName,
                    phoneNumber: info.phoneNumber,
                    service: model.service,
                ) {
                    self.info?.isContact = true
                }
            }
        }
        .sheet(isPresented: $showsMuteUntil) {
            TelegramMuteUntilView { model.setMuteDuration($0, for: currentChat) }
        }
        .sheet(isPresented: $showsScheduledMessages) {
            MacScheduledMessagesView(model: model)
        }
        .alert(Text(.chatInfoLeaveConfirmTitle(chat.title)), isPresented: $confirmLeave) {
            Button(.macChatInfoLeave, role: .destructive) {
                Task {
                    if await model.leaveChatFromInfo(currentChat) {
                        dismiss()
                    }
                }
            }
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(.macChatInfoLeaveMessage)
        }
        .alert(Text(.chatInfoStartSecretChat), isPresented: $confirmStartSecretChat) {
            Button(.chatInfoStartSecretChatStart) {
                if let userId = info?.privateChatUserId {
                    dismiss()
                    model.startSecretChat(userId: userId)
                }
            }
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(.chatInfoStartSecretChatMessage(chat.displayTitle))
        }
        .alert(blockDialogTitle, isPresented: $confirmBlock) {
            Button(blockConfirmationTitle, role: info?.isBlocked == true ? nil : .destructive) {
                toggleBlock()
            }
            Button(.commonCancel, role: .cancel) {}
        }
        .alert(deleteDialogTitle, isPresented: $showDeleteOptions) {
            if chat.kind == .privateChat || chat.kind == .secretChat,
               currentChat.canBeDeletedOnlyForSelf
            {
                Button(.chatInfoDeleteOnlyForMe, role: .destructive) {
                    model.deleteChat(currentChat, forEveryone: false)
                    dismiss()
                }
            }
            if chat.kind == .privateChat || chat.kind == .secretChat,
               currentChat.canBeDeletedForAllUsers
            {
                Button(.chatInfoDeleteForEveryone, role: .destructive) {
                    model.deleteChat(currentChat, forEveryone: true)
                    dismiss()
                }
            }
            if chat.kind == .group || chat.kind == .channel {
                Button(.chatInfoDeleteForEveryone, role: .destructive) {
                    Task {
                        if await model.deleteCommunityFromInfo(currentChat) {
                            dismiss()
                        }
                    }
                }
            }
            Button(.commonCancel, role: .cancel) {}
        }
        .alert(Text(.chatInfoClearHistoryConfirmTitle(chat.displayTitle)), isPresented: $showClearHistoryOptions) {
            if currentChat.canBeDeletedOnlyForSelf {
                Button(.chatInfoClearOnlyForMe, role: .destructive) {
                    model.clearChatHistory(currentChat, forEveryone: false)
                }
            }
            if currentChat.canBeDeletedForAllUsers {
                Button(.chatInfoClearForEveryone, role: .destructive) {
                    model.clearChatHistory(currentChat, forEveryone: true)
                }
            }
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(.chatInfoClearHistoryMessage)
        }
        .alert(
            Text(.chatInfoErrorTitle),
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        errorMessage = nil
                    }
                },
            ),
        ) {
            Button(.commonOK) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    /// Telegram-iOS's `PeerAutoremoveSetupScreen` preset stops: Off, 1 day, 1 week, 31 days.
    private static let autoDeletePresets: [(title: LocalizedStringResource, seconds: Int)] = [
        (.chatInfoAutoDeleteOff, 0),
        (.chatInfoAutoDeleteOneDayOption, 86400),
        (.chatInfoAutoDeleteOneWeekOption, 604_800),
        (.chatInfoAutoDeleteOneMonthOption, 2_678_400),
    ]

    @Environment(\.dismiss) private var dismiss
    @State private var avatarPath: String?
    @State private var confirmBlock = false
    @State private var showsMuteUntil = false
    @State private var confirmLeave = false
    @State private var confirmStartSecretChat = false
    @State private var showsAddContact = false
    @State private var info: TelegramChatInfoData?
    @State private var isLoading = true
    @State private var reportRequest: TelegramReportRequest?
    @State private var memberListFilter: TelegramChatInfoMemberFilter?
    @State private var showClearHistoryOptions = false
    @State private var showDeleteOptions = false
    @State private var autoDeleteOverride: Int?
    @State private var isSavingAutoDelete = false
    @State private var errorMessage: String?
    @State private var showsCommonGroups = false
    @State private var showsScheduledMessages = false
    @State private var showsSharedMedia = false

    private var currentChat: ChatListItemState {
        model.chatList.items[chat.chatId] ?? chat
    }

    private var autoDeleteSeconds: Int {
        autoDeleteOverride ?? info?.messageAutoDeleteTime ?? 0
    }

    private var autoDeleteDescription: String {
        Self.autoDeleteLabel(autoDeleteSeconds)
    }

    private var isMuted: Bool {
        guard let settings = currentChat.notificationSettings else {
            return (info?.defaultMuteFor ?? 0) > 0
        }
        return settings.useDefaultMuteFor
            ? (info?.defaultMuteFor ?? 0) > 0
            : settings.muteFor > 0
    }

    /// Telegram-iOS's "Disable sound" sets the chat's sound to None; "Enable sound" back to the
    /// default.
    private func setSoundEnabled(_ isEnabled: Bool) {
        let service = model.service
        let chatId = chat.chatId
        let current = chatNotificationSettings
        Task {
            await TelegramChatActions.setSoundId(
                service: service,
                chatId: chatId,
                soundId: 0,
                useDefault: isEnabled,
                current: current,
            )
        }
    }

    private var chatNotificationSettings: ChatNotificationSettings {
        currentChat.notificationSettings ?? ChatNotificationSettings(
            disableMentionNotifications: false,
            disablePinnedMessageNotifications: false,
            muteFor: 0,
            muteStories: false,
            showPreview: true,
            showStoryPoster: true,
            soundId: 0,
            storySoundId: 0,
            useDefaultDisableMentionNotifications: true,
            useDefaultDisablePinnedMessageNotifications: true,
            useDefaultMuteFor: true,
            useDefaultMuteStories: true,
            useDefaultShowPreview: true,
            useDefaultShowStoryPoster: true,
            useDefaultSound: true,
            useDefaultStorySound: true,
        )
    }

    private var blockDialogTitle: String {
        if info?.isBot == true {
            return String(
                localized: info?.isBlocked == true
                    ? .macChatInfoRestartBotConfirm(chat.title)
                    : .macChatInfoStopBotConfirm(chat.title),
            )
        }
        return String(
            localized: info?.isBlocked == true
                ? .macChatInfoUnblockConfirm(chat.title)
                : .macChatInfoBlockConfirm(chat.title),
        )
    }

    private var blockConfirmationTitle: String {
        if info?.isBot == true {
            return String(localized: info?.isBlocked == true ? .macChatInfoRestart : .macChatInfoStop)
        }
        return String(localized: info?.isBlocked == true ? .macChatInfoUnblock : .macChatInfoBlock)
    }

    private var deleteDialogTitle: String {
        switch chat.kind {
        case .group: String(localized: .macChatInfoDeleteGroupConfirm(chat.displayTitle))
        case .channel: String(localized: .macChatInfoDeleteChannelConfirm(chat.displayTitle))
        case .privateChat, .secretChat: String(localized: .macChatInfoDeleteChatConfirm(chat.displayTitle))
        }
    }

    /// TDLib's `Chat.canBeReported` isn't carried on `ChatListItemState`, so approximate it: every
    /// chat can be reported except your own Saved Messages and E2E secret chats. `reportChat` still
    /// rejects anything the server won't accept, which the report sheet surfaces as a failure.
    private var canReportChat: Bool {
        !currentChat.isSavedMessages && chat.kind != .secretChat
    }

    private var autoDeleteRowLabel: some View {
        LabeledContent {
            Text(autoDeleteDescription)
        } label: {
            Label("Auto-Delete Messages", systemImage: "timer")
        }
        .contentShape(Rectangle())
    }

    private func notificationsSection() -> some View {
        Section(.chatInfoNotifications) {
            // Like Telegram-iOS: Unmute acts at once, Mute opens the mute menu.
            if isMuted {
                Button {
                    model.setMuteDuration(0, for: currentChat)
                } label: {
                    Text(.macChatInfoUnmute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Menu {
                    // "Customise" is left out: this section already holds the chat's
                    // notification settings.
                    TelegramMuteMenuContent(
                        onSelect: { model.setMuteDuration($0, for: currentChat) },
                        onMuteUntil: { showsMuteUntil = true },
                        isSoundEnabled: telegramIsNotificationSoundEnabled(chatNotificationSettings),
                        onSetSoundEnabled: setSoundEnabled,
                    )
                } label: {
                    Text(.macChatInfoMute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
            }

            TelegramChatSoundRow(service: model.service, chatId: chat.chatId, settings: chatNotificationSettings)

            TelegramChatNotificationTogglesRow(
                service: model.service,
                chatId: chat.chatId,
                settings: chatNotificationSettings,
                defaultShowPreview: info?.defaultShowPreview ?? true,
                defaultMuteStories: info?.defaultMuteStories ?? false,
                onError: { errorMessage = $0 },
            )
        }
    }

    @ViewBuilder private func autoDeleteSection(_ info: TelegramChatInfoData) -> some View {
        let canEdit = canEditAutoDelete(info)
        if canEdit || autoDeleteSeconds > 0 {
            Section {
                if canEdit {
                    Menu {
                        ForEach(Self.autoDeletePresets, id: \.seconds) { preset in
                            Button {
                                setAutoDelete(preset.seconds)
                            } label: {
                                if autoDeleteSeconds == preset.seconds {
                                    Label(preset.title, systemImage: "checkmark")
                                } else {
                                    Text(preset.title)
                                }
                            }
                        }
                    } label: {
                        autoDeleteRowLabel
                    }
                    .disabled(isSavingAutoDelete)
                } else {
                    autoDeleteRowLabel
                }
            } footer: {
                Text(.macChatInfoAutoDeleteFooter)
            }
        }
    }

    private func sharedMediaSection(_ info: TelegramChatInfoData) -> some View {
        Section {
            Button(.chatInfoSharedMedia, systemImage: "photo.on.rectangle") {
                showsSharedMedia = true
            }

            Button(.chatInfoScheduledMessages, systemImage: "clock") {
                showsScheduledMessages = true
            }

            if let commonGroupCount = info.commonGroupCount, commonGroupCount > 0 {
                Button {
                    showsCommonGroups = true
                } label: {
                    LabeledContent(String(localized: .chatInfoCommonGroupsRow), value: commonGroupCount.formatted())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func identitySection(_ info: TelegramChatInfoData) -> some View {
        Section {
            VStack(spacing: 10) {
                avatar(info)
                Text(info.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                identityBadges(info)
                Text(identitySubtitle(info))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)

            Button("Search", systemImage: "magnifyingglass") {
                openConversationSearch()
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    @ViewBuilder private func identityBadges(_ info: TelegramChatInfoData) -> some View {
        if info.isScam || info.isFake || info.isVerified || info.isPremium {
            HStack(spacing: 6) {
                if info.isScam {
                    badgeCapsule(String(localized: .chatInfoScam))
                }
                if info.isFake {
                    badgeCapsule(String(localized: .chatInfoFake))
                }
                if info.isVerified {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.blue)
                        .accessibilityLabel(Text(.chatInfoVerified))
                }
                if info.isPremium {
                    Image(systemName: "star.circle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel(Text(.macChatInfoPremium))
                }
            }
            .font(.subheadline)
        }
    }

    private func badgeCapsule(_ text: String) -> some View {
        Text(text)
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.red, in: Capsule())
    }

    @ViewBuilder private func avatar(_ info: TelegramChatInfoData) -> some View {
        if info.isSavedMessages {
            Image(systemName: "bookmark.fill")
                .font(.system(size: 42))
                .foregroundStyle(.white)
                .frame(width: 96, height: 96)
                .background(Color.accentColor.gradient, in: Circle())
                .accessibilityHidden(true)
        } else if let avatarPath, let image = NSImage(contentsOfFile: avatarPath) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 96, height: 96)
                .clipShape(Circle())
                .accessibilityLabel(Text(.macChatInfoProfilePhoto))
        } else {
            Image(systemName: chat.kind.systemImage)
                .font(.system(size: 42))
                .frame(width: 96, height: 96)
                .background(.quaternary, in: Circle())
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func detailsSections(_ info: TelegramChatInfoData) -> some View {
        if !info.usernames.isEmpty || info.phoneNumber != nil || info.birthdate != nil || info.about != nil
            || info.personalChatId != 0
        {
            Section {
                if let phoneNumber = info.phoneNumber {
                    LabeledContent(String(localized: .chatInfoPhone), value: phoneNumber)
                        .textSelection(.enabled)
                }
                if let username = info.usernames.first,
                   let url = URL(string: "https://t.me/\(username)")
                {
                    let isPublicChat = chat.kind == .group || chat.kind == .channel
                    profileLinkRow(
                        title: isPublicChat ? url.absoluteString : "@\(username)",
                        subtitle: isPublicChat ? publicLinkSubtitle(info.usernames) : usernameSubtitle(info.usernames),
                        url: url,
                        systemImage: isPublicChat ? "link" : "at",
                        copyValue: isPublicChat ? url.absoluteString : "@\(username)",
                    )
                }
                if let birthdate = info.birthdate {
                    LabeledContent(String(localized: .chatInfoBirthdate), value: birthdate)
                }
                if info.personalChatId != 0 {
                    Button {
                        dismiss()
                        model.openLinkedChat(chatId: info.personalChatId)
                    } label: {
                        LabeledContent {
                            Text(info.personalChatTitle ?? String(localized: .chatInfoOpen))
                        } label: {
                            Label("Channel", systemImage: "megaphone")
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if let about = info.about, !about.text.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profileInformationLabel(info))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(macAttributedString(about))
                    }
                    .textSelection(.enabled)
                }
            }
        }

        if info.memberCount != nil || info.administratorCount != nil {
            Section {
                if let memberCount = info.memberCount {
                    chatMemberCountRow(
                        title: String(localized: chat.kind == .channel ? .chatInfoSubscribers : .chatInfoMembers),
                        count: memberCount,
                        filter: .members,
                        enabled: info.canBrowseMembers,
                    )
                }
                if info.canManageMembers,
                   let administratorCount = info.administratorCount,
                   administratorCount > 0
                {
                    chatMemberCountRow(
                        title: String(localized: .chatInfoAdministrators),
                        count: administratorCount,
                        filter: .administrators,
                        enabled: true,
                    )
                }
                if info.canRestrictMembers, let restrictedCount = info.restrictedCount, restrictedCount > 0 {
                    chatMemberCountRow(title: String(localized: .chatInfoRestricted), count: restrictedCount, filter: .restricted, enabled: true)
                }
                if info.canRestrictMembers, let bannedCount = info.bannedCount, bannedCount > 0 {
                    chatMemberCountRow(title: String(localized: .chatInfoBanned), count: bannedCount, filter: .banned, enabled: true)
                }
            }
        }

        groupSettingsSection(info)
    }

    @ViewBuilder private func groupSettingsSection(_ info: TelegramChatInfoData) -> some View {
        let isCommunity = chat.kind == .group || chat.kind == .channel
        let isChannel = chat.kind == .channel
        let showsLinkedChat = isCommunity && info.linkedChatId != 0
        let showsSlowMode = chat.kind == .group && info.slowModeDelay > 0
        let showsSignMessages = isChannel && info.canChangeInfo
        let showsHiddenMembers = isCommunity && info.canChangeInfo && info.hasHiddenMembers
        let showsReactions = isCommunity && info.reactionsSummary != nil
        let showsProtectedContent = isCommunity && info.hasProtectedContent
        if showsLinkedChat || showsSlowMode || showsSignMessages || showsProtectedContent
            || showsHiddenMembers || showsReactions
        {
            Section {
                if showsLinkedChat {
                    Button {
                        dismiss()
                        model.openLinkedChat(chatId: info.linkedChatId)
                    } label: {
                        LabeledContent(
                            String(localized: isChannel ? .chatInfoDiscussionGroup : .chatInfoLinkedChannel),
                            value: info.linkedChatTitle ?? String(localized: .chatInfoOpen),
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if showsSlowMode {
                    LabeledContent(String(localized: .chatInfoSlowMode), value: telegramSlowModeDescription(info.slowModeDelay))
                }
                if showsSignMessages {
                    LabeledContent(String(localized: .chatInfoSignMessages), value: String(localized: info.signMessages ? .chatInfoOn : .chatInfoOff))
                }
                if showsReactions, let reactionsSummary = info.reactionsSummary {
                    LabeledContent(String(localized: .chatInfoReactions), value: reactionsSummary)
                }
                if showsHiddenMembers {
                    LabeledContent(String(localized: .chatInfoMembersVisibility), value: String(localized: .chatInfoMembersHidden))
                }
                if showsProtectedContent {
                    LabeledContent(String(localized: .chatInfoSavingContent), value: String(localized: .chatInfoSavingContentRestricted))
                }
            }
        }
    }

    @ViewBuilder private func unofficialAppWarningSection(_ info: TelegramChatInfoData) -> some View {
        if info.usesUnofficialApp {
            Section {
                Label(
                    .chatInfoUnofficialAppWarning,
                    systemImage: "exclamationmark.triangle",
                )
                .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder private func chatMemberCountRow(
        title: String,
        count: Int,
        filter: TelegramChatInfoMemberFilter,
        enabled: Bool,
    ) -> some View {
        if enabled {
            Button {
                memberListFilter = filter
            } label: {
                LabeledContent(title, value: count.formatted())
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            LabeledContent(title, value: count.formatted())
        }
    }

    private func profileLinkRow(
        title: String,
        subtitle: String,
        url: URL,
        systemImage: String,
        copyValue: String,
    ) -> some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .frame(width: 20)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.forward")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if copyValue != url.absoluteString {
                Button(.macChatInfoCopy) { copyToPasteboard(copyValue) }
            }
            Button(.chatInfoCopyLink) { copyToPasteboard(url.absoluteString) }
        }
    }

    @ViewBuilder private func membersSection(_ info: TelegramChatInfoData) -> some View {
        if info.memberTotalCount > 0, info.memberTotalCount <= 5, !info.members.isEmpty {
            Section(chat.kind == .channel ? .chatInfoSubscribers : .chatInfoMembers) {
                ForEach(info.members) { member in
                    Button {
                        dismiss()
                        model.activateChatInfoMember(member.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(member.name)
                            let details = [member.role, member.presence].compactMap(\.self)
                            if !details.isEmpty {
                                Text(details.joined(separator: ", "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    // Without this, a `List` row built from multiple `Text` views reads as an
                    // empty cell to VoiceOver on macOS.
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder private func actionsSection(_ info: TelegramChatInfoData) -> some View {
        if hasActions(info) {
            Section {
                if canAddContact(info) {
                    Button("Add to Contacts", systemImage: "person.crop.circle.badge.plus") {
                        showsAddContact = true
                    }
                }
                if canStartSecretChat(info) {
                    Button(.chatInfoStartSecretChat, systemImage: "lock.fill") {
                        confirmStartSecretChat = true
                    }
                }
                if info.blockableUserId != nil {
                    let blockTitle = info.isBot
                        ? String(localized: info.isBlocked ? .chatInfoRestartBot : .chatInfoStopBot)
                        : String(localized: info.isBlocked ? .chatInfoUnblockUser : .chatInfoBlockUser)
                    Button(blockTitle, role: info.isBlocked ? nil : .destructive) {
                        confirmBlock = true
                    }
                }
                if canReportChat {
                    let title = String(localized: chat.kind == .privateChat ? .chatInfoReportUser : .chatInfoReport)
                    Button(title, role: .destructive) {
                        reportRequest = TelegramReportRequest(chatId: chat.chatId, messageIds: [], title: title)
                    }
                }
                if info.usesPrivacyCommand {
                    Button(.macChatInfoBotPrivacyPolicy) {
                        model.requestBotPrivacyPolicy(chatId: chat.chatId)
                        dismiss()
                    }
                } else if let privacyPolicyURL = info.privacyPolicyURL,
                          let url = URL(string: privacyPolicyURL)
                {
                    Link(.macChatInfoBotPrivacyPolicy, destination: url)
                }
                if info.canLeave {
                    Button(chat.kind == .channel ? .chatInfoLeaveChannel : .chatInfoLeaveGroup, role: .destructive) {
                        confirmLeave = true
                    }
                }
                if currentChat.actionPolicy.canClearHistory {
                    Button(.chatInfoClearHistory, role: .destructive) {
                        showClearHistoryOptions = true
                    }
                }
                if shouldShowDeleteAction(info) {
                    Button(currentChat.actionPolicy.deleteActionTitle, role: .destructive) {
                        showDeleteOptions = true
                    }
                }
            }
        }
    }

    private static func autoDeleteLabel(_ seconds: Int) -> String {
        switch seconds {
        case 0: String(localized: .chatInfoAutoDeleteOff)
        case 86400: String(localized: .chatInfoAutoDeleteOneDay)
        case 604_800: String(localized: .chatInfoAutoDeleteOneWeek)
        case 2_678_400: String(localized: .chatInfoAutoDeleteOneMonth)
        case let value where value % 86400 == 0: String(localized: .chatInfoAutoDeleteDays(value / 86400))
        default: String(localized: .chatInfoAutoDeleteHours(max(1, seconds / 3600)))
        }
    }

    private func identitySubtitle(_ info: TelegramChatInfoData) -> String {
        if let status = model.conversationHeaderStatus, !status.isEmpty {
            return status
        }
        if chat.kind == .group || chat.kind == .channel, let memberCount = info.memberCount {
            return String(
                localized: chat.kind == .channel
                    ? .chatInfoSubscriberCount(memberCount)
                    : .chatInfoMemberCount(memberCount),
            )
        }
        return info.kind
    }

    private func canStartSecretChat(_ info: TelegramChatInfoData) -> Bool {
        chat.kind == .privateChat && !currentChat.isSavedMessages && info.privateChatUserId != nil
    }

    private func canAddContact(_ info: TelegramChatInfoData) -> Bool {
        info.privateChatUserId != nil && !info.isContact
    }

    private func profileInformationLabel(_ info: TelegramChatInfoData) -> String {
        if info.isBot {
            return String(localized: .chatInfoBotInfo)
        }
        return String(localized: chat.kind == .group || chat.kind == .channel ? .chatInfoDescription : .chatInfoBio)
    }

    private func openConversationSearch() {
        dismiss()
        Task { @MainActor in
            await Task.yield()
            model.beginConversationSearch()
        }
    }

    private func hasActions(_ info: TelegramChatInfoData) -> Bool {
        canStartSecretChat(info)
            || canAddContact(info)
            || info.blockableUserId != nil
            || canReportChat
            || info.usesPrivacyCommand
            || info.privacyPolicyURL != nil
            || info.canLeave
            || currentChat.actionPolicy.canClearHistory
            || shouldShowDeleteAction(info)
    }

    private func shouldShowDeleteAction(_ info: TelegramChatInfoData) -> Bool {
        switch chat.kind {
        case .privateChat, .secretChat:
            currentChat.canBeDeletedOnlyForSelf || currentChat.canBeDeletedForAllUsers
        case .channel, .group:
            info.canDeleteCommunity && currentChat.canBeDeletedForAllUsers
        }
    }

    private func usernameSubtitle(_ usernames: [String]) -> String {
        guard usernames.count > 1 else { return String(localized: .chatInfoUsername) }
        return String(localized: .chatInfoUsernameAlso(usernames.dropFirst().map { "@\($0)" }.joined(separator: ", ")))
    }

    private func publicLinkSubtitle(_ usernames: [String]) -> String {
        guard usernames.count > 1 else { return String(localized: .chatInfoLink) }
        return String(localized: .chatInfoLinkAlso(usernames.dropFirst().map { "@\($0)" }.joined(separator: ", ")))
    }

    private func copyToPasteboard(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    private func loadInfo() async {
        isLoading = true
        let loaded = await model.loadChatInfo(for: chat)
        guard !Task.isCancelled else { return }
        info = loaded
        isLoading = false
        if let fileId = loaded?.photoFileId {
            avatarPath = await model.localPhotoPath(fileId: fileId)
        }
    }

    private func toggleBlock() {
        guard let current = info, let userId = current.blockableUserId else { return }
        Task {
            let blocked = !current.isBlocked
            guard await model.setChatInfoBlocked(blocked, userId: userId), !Task.isCancelled else { return }
            info?.isBlocked = blocked
        }
    }

    private func canEditAutoDelete(_ info: TelegramChatInfoData) -> Bool {
        guard !currentChat.isSavedMessages else { return false }
        switch chat.kind {
        case .privateChat, .secretChat:
            return true
        case .channel, .group:
            return info.canChangeInfo
        }
    }

    private func setAutoDelete(_ seconds: Int) {
        let previous = autoDeleteSeconds
        guard seconds != previous, !isSavingAutoDelete else { return }
        autoDeleteOverride = seconds
        isSavingAutoDelete = true
        let service = model.service
        let chatId = chat.chatId
        Task {
            defer { isSavingAutoDelete = false }
            do {
                _ = try await service.setChatMessageAutoDeleteTime(
                    chatId: chatId,
                    messageAutoDeleteTime: seconds,
                )
                info?.messageAutoDeleteTime = seconds
            } catch {
                autoDeleteOverride = previous
                errorMessage = telegramErrorDescription(error)
            }
        }
    }
}
