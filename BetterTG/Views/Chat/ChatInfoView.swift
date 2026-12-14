// ChatInfoView.swift

import SwiftUI
import TDLibKit
import UIKit

// MARK: - ChatInfoView

struct ChatInfoView: View {
    // MARK: Internal

    /// Telegram-iOS's `PeerAutoremoveSetupScreen` preset stops: Off, 1 day, 1 week, 31 days.
    static let autoDeletePresets: [(title: LocalizedStringResource, seconds: Int)] = [
        (.chatInfoAutoDeleteOff, 0),
        (.chatInfoAutoDeleteOneDayOption, 86400),
        (.chatInfoAutoDeleteOneWeekOption, 604_800),
        (.chatInfoAutoDeleteOneMonthOption, 2_678_400),
    ]

    var body: some View {
        withAlerts(withSheets(listContent))
    }

    static func autoDeleteLabel(_ seconds: Int) -> String {
        switch seconds {
        case 0: String(localized: .chatInfoAutoDeleteOff)
        case 86400: String(localized: .chatInfoAutoDeleteOneDay)
        case 604_800: String(localized: .chatInfoAutoDeleteOneWeek)
        case 2_678_400: String(localized: .chatInfoAutoDeleteOneMonth)
        // Telegram's `timeIntervalString` for the rest.
        case ..<86400: String(localized: .chatInfoAutoDeleteHours(max(1, seconds / 3600)))
        case ..<604_800: String(localized: .chatInfoAutoDeleteDays(seconds / 86400))
        case ..<2_592_000: String(localized: .chatInfoAutoDeleteWeeks(seconds / 604_800))
        case ..<31_536_000: String(localized: .chatInfoAutoDeleteMonths(seconds / 2_592_000))
        default: String(localized: .chatInfoAutoDeleteYears(seconds / 31_536_000))
        }
    }

    // MARK: Private

    @Environment(ChatVM.self) private var chatVM
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var errorMessage: String?
    @State private var info: TelegramChatInfoData?
    @State private var reportRequest: TelegramReportRequest?
    @State private var isLoading = true
    @State private var managedVideoChat: GroupCall?
    @State private var showDeleteConfirmation = false
    @State private var showClearHistoryConfirmation = false
    @State private var showLeaveConfirmation = false
    @State private var showsStartSecretChatConfirmation = false
    @State private var isStartingSecretChat = false
    @State private var showsAddContact = false
    @State private var showsSharedMedia = false
    @State private var showsScheduledMessages = false
    @State private var showsCommonGroups = false
    @State private var showsStatistics = false
    @State private var showsBoostList = false
    @State private var boostLevels: TelegramBoostLevels?
    @State private var toast: String?
    @State private var membersFilter: TelegramChatInfoMemberFilter?
    @State private var showsMuteUntil = false
    @State private var showsNotificationSettings = false
    @State private var showsEdit = false
    /// The supergroup a basic group became while editing.
    @State private var upgradedChatId: Int64?
    @State private var topicsToggledChatId: Int64?
    @State private var deletesAfterEdit = false
    @State private var soundEnabledOverride: Bool?
    /// When a timed mute ends; nil when not muted or muted forever.
    @State private var muteExpiry: Foundation.Date?
    @State private var muteOverride: Bool?
    @State private var autoDeleteOverride: Int?
    @State private var isSavingAutoDelete = false
    @State private var showsAutoDeleteCustomTime = false
    @State private var showsCameraPermissionAlert = false
    @State private var showsMicrophonePermissionAlert = false
    @State private var showsRtmpSetup = false
    @State private var showsVideoChatScheduler = false
    @State private var showsVideoChatStartOptions = false
    @State private var videoChatJoinCandidates: VideoChatJoinCandidates?

    private var chat: CustomChat { chatVM.customChat }

    /// The chat's video chat state is owned by `ChatVM` (kept live from `updateChatVideoChat`).
    private var videoChat: VideoChat { chatVM.videoChat }
    private var videoChatDetails: GroupCall? { chatVM.videoChatCall }
    private var hasActiveVideoChat: Bool { chatVM.hasActiveVideoChat }

    private var isLiveStream: Bool { chat.kind == .channel }

    /// Mirrors `TelegramChatActionPolicy.leaveActionTitle` ("Leave Channel"/"Leave Group"), as a
    /// whole sentence with the chat's name.
    private var leaveConfirmationTitle: LocalizedStringResource {
        if chat.actionPolicy.leaveActionTitle == nil {
            return .chatInfoLeaveConfirmTitle(chat.displayTitle)
        }
        return chat.kind == .channel
            ? .chatInfoLeaveChannelConfirmTitle(chat.displayTitle)
            : .chatInfoLeaveGroupConfirmTitle(chat.displayTitle)
    }

    private var canManageVideoChats: Bool {
        let status: ChatMemberStatus?
        switch chat.type {
        case .group(let group):
            status = group.status
        case .supergroup(let supergroup):
            status = supergroup.status
        case .bot, .user:
            return false
        }
        switch status {
        case .chatMemberStatusCreator:
            return true
        case .chatMemberStatusAdministrator(let administrator):
            return administrator.rights.canManageVideoChats
        default:
            return false
        }
    }

    private var canStartSecretChat: Bool {
        // iOS can't open secret chats yet - `RootVM.makeCustomChat` drops `.chatTypeSecret`, so
        // `createNewSecretChat` would just dead-end at "couldn't be opened". Keep the action and
        // its confirmation wired up for when secret-chat support lands, but don't surface it.
        // (macOS handles secret chats via the shared `TelegramChatListStore` and keeps its button.)
        false
    }

    private var canAddContact: Bool {
        guard let info else { return false }
        return info.privateChatUserId != nil && !info.isContact
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        if let info, canEditCommunity(info) {
            ToolbarItem(placement: .primaryAction) {
                Button(.chatInfoEdit) { showsEdit = true }
            }
        }
        if let info, hasMoreMenuItems(info) {
            ToolbarItem(placement: .primaryAction) {
                moreMenu(info)
            }
        }
    }

    private var isSoundEnabled: Bool {
        soundEnabledOverride ?? telegramIsNotificationSoundEnabled(chat.notificationSettings)
    }

    private var listContent: some View {
        List {
            ChatInfoIdentitySection(
                info: info,
                isMuted: isMuted(info),
                onMicrophonePermissionDenied: { showsMicrophonePermissionAlert = true },
                onCameraPermissionDenied: { showsCameraPermissionAlert = true },
                onMuteDurationSelected: setMuteDuration,
                mutedUntil: muteExpiry,
                onMuteUntil: { showsMuteUntil = true },
                isSoundEnabled: isSoundEnabled,
                onSetSoundEnabled: setSoundEnabled,
                onCustomise: info == nil ? nil : { showsNotificationSettings = true },
            )

            if let info {
                ChatInfoUnofficialAppWarningSection(info: info)
                ChatInfoProfileInformationSection(
                    info: info,
                    canAddContact: canAddContact,
                    onAddContact: { showsAddContact = true },
                ) { errorMessage = $0 }
                ChatInfoLocationSection(info: info)
                videoChatSection
                ChatInfoGroupSettingsSection(info: info)
                ChatInfoMemberDetailsSection(info: info) { membersFilter = $0 }
                ChatInfoMembersPreviewSection(info: info)
                ChatInfoSharedContentSection(
                    info: info,
                    onOpenSharedMedia: { showsSharedMedia = true },
                    onOpenScheduledMessages: { showsScheduledMessages = true },
                    onOpenCommonGroups: { showsCommonGroups = true },
                )
            } else if isLoading {
                Section {
                    HStack {
                        Spacer()
                        ProgressView(.chatInfoLoading)
                        Spacer()
                    }
                }
            } else {
                Section {
                    ContentUnavailableView(
                        String(localized: .chatInfoUnavailableTitle),
                        systemImage: "exclamationmark.triangle",
                        description: Text(.chatInfoUnavailableMessage),
                    )
                }
            }
        }
        .navigationTitle(Text(.chatInfoTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .navigationDestination(item: $membersFilter) { filter in
            ChatInfoMembersView(
                chatId: chat.id,
                isChannel: chat.kind == .channel,
                filter: filter,
                service: chatVM.service,
            )
        }
        .navigationDestination(isPresented: $showsStatistics) {
            ChatInfoStatisticsView(chatId: chat.id, isChannel: chat.kind == .channel, service: chatVM.service)
        }
        .navigationDestination(isPresented: $showsBoostList) {
            ChatInfoStatisticsView(
                chatId: chat.id,
                isChannel: chat.kind == .channel,
                showsBoostsFirst: true,
                service: chatVM.service,
            )
        }
        .sheet(item: $boostLevels) { store in
            ChatInfoBoostLevelsView(store: store) { toast = $0 }
        }
        .toast($toast)
        .navigationDestination(isPresented: $showsCommonGroups) {
            if let info, let userId = info.commonGroupsUserId {
                ChatInfoCommonGroupsView(
                    userId: userId,
                    expectedCount: info.commonGroupCount ?? 0,
                    service: chatVM.service,
                )
            }
        }
        .task(id: chat.id) {
            chatVM.refreshVideoChat()
            await refreshMuteExpiry()
            await loadInfo()
        }
    }

    @ViewBuilder private var videoChatSection: some View {
        if chat.kind == .group || chat.kind == .channel,
           hasActiveVideoChat || canManageVideoChats
           || (videoChatDetails?.scheduledStartDate ?? 0) > 0
        {
            Section(isLiveStream ? .chatInfoLiveStream : .chatInfoVoiceChat) {
                if let videoChatDetails, videoChatDetails.scheduledStartDate > 0 {
                    LabeledContent(
                        .chatInfoVideoChatScheduled,
                        value: Foundation.Date(
                            timeIntervalSince1970: TimeInterval(videoChatDetails.scheduledStartDate),
                        )
                        .formatted(date: .abbreviated, time: .shortened),
                    )
                }

                if hasActiveVideoChat, let videoChatDetails {
                    if videoChatDetails.scheduledStartDate > 0 {
                        if videoChatDetails.canBeManaged {
                            Button {
                                startScheduledVideoChat()
                            } label: {
                                Label(.chatInfoVideoChatStartNow, systemImage: "play.fill")
                            }
                        }
                        Button {
                            toggleVideoChatReminder()
                        } label: {
                            Label(
                                videoChatDetails.enabledStartNotification
                                    ? .chatInfoVideoChatTurnOffReminder
                                    : .chatInfoVideoChatSetReminder,
                                systemImage: videoChatDetails.enabledStartNotification ? "bell.slash" : "bell",
                            )
                        }
                    } else {
                        Button {
                            joinVideoChat()
                        } label: {
                            Label(
                                isLiveStream ? .chatInfoJoinLiveStream : .chatInfoJoinVoiceChat,
                                systemImage: chat.kind == .channel
                                    ? "dot.radiowaves.left.and.right"
                                    : "waveform",
                            )
                        }
                    }
                    if videoChatDetails.canBeManaged {
                        Button {
                            managedVideoChat = videoChatDetails
                        } label: {
                            Label(
                                isLiveStream ? .chatInfoManageLiveStream : .chatInfoManageVoiceChat,
                                systemImage: "slider.horizontal.3",
                            )
                        }
                    }
                } else if canManageVideoChats {
                    Button {
                        showsVideoChatStartOptions = true
                    } label: {
                        Label(
                            isLiveStream ? .chatInfoStartLiveStream : .chatInfoStartVoiceChat,
                            systemImage: chat.kind == .channel ? "dot.radiowaves.left.and.right" : "waveform",
                        )
                    }
                }
            }
        }
    }

    private func withSheets(_ content: some View) -> some View {
        content
            .sheet(item: $reportRequest) { request in
                TelegramReportView(service: chatVM.service, request: request)
            }
            .sheet(isPresented: $showsSharedMedia) {
                SharedMediaView(
                    chatId: chat.id,
                    chatTitle: chat.displayTitle,
                    service: chatVM.service,
                ) { messageId in
                    openSharedMediaMessage(messageId)
                }
            }
            .sheet(isPresented: $showsScheduledMessages) {
                ScheduledMessagesView()
            }
            // Once TDLib reports the new sound, or it changes in Customise, the chat's own
            // settings are the truth again.
            .onChange(of: chat.notificationSettings) { _, settings in
                soundEnabledOverride = nil
                muteExpiry = telegramMuteExpiry(settings)
            }
            .sheet(isPresented: $showsEdit, onDismiss: finishEditing) {
                ChatInfoEditView(
                    chatId: chat.id,
                    isChannel: chat.kind == .channel,
                    service: chatVM.service,
                    onUpgrade: { upgradedChatId = $0 },
                    onTopicsToggle: refreshTopics,
                    onDelete: { deletesAfterEdit = true },
                )
            }
            .sheet(isPresented: $showsMuteUntil) {
                TelegramMuteUntilView(onMute: setMuteDuration)
            }
            .sheet(isPresented: $showsAutoDeleteCustomTime) {
                ChatInfoAutoDeleteCustomTimeView(currentTime: info.map(autoDeleteSeconds) ?? 0, onSet: setAutoDelete)
            }
            // Telegram-iOS's "Customize": the chat's sound and preview settings, which Telegram
            // keeps off the profile page.
            .sheet(isPresented: $showsNotificationSettings) {
                NavigationStack {
                    List {
                        if let info {
                            ChatInfoNotificationsSection(
                                defaultShowPreview: info.defaultShowPreview,
                                defaultMuteStories: info.defaultMuteStories,
                                onError: { errorMessage = $0 },
                            )
                        }
                    }
                    .navigationTitle(Text(.chatInfoNotifications))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(.commonDone) { showsNotificationSettings = false }
                        }
                    }
                }
            }
            .alert(Text(.callCameraRequiredTitle), isPresented: $showsCameraPermissionAlert) {
                Button(.commonOpenSettings, action: openSettings)
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(.callCameraRequiredMessage)
            }
            .alert(Text(.callMicrophoneRequiredTitle), isPresented: $showsMicrophonePermissionAlert) {
                Button(.commonOpenSettings, action: openSettings)
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(.callMicrophoneRequiredMessage)
            }
            .sheet(isPresented: $showsAddContact) {
                if let info, let userId = info.privateChatUserId {
                    AddContactSheet(
                        userId: userId,
                        firstName: info.contactFirstName,
                        lastName: info.contactLastName,
                        phoneNumber: info.phoneNumber,
                        service: chatVM.service,
                    ) {
                        self.info?.isContact = true
                    }
                }
            }
            .sheet(item: $videoChatJoinCandidates) { candidates in
                VideoChatJoinAsPicker(
                    chatId: chat.id,
                    candidates: candidates,
                    service: chatVM.service,
                ) { sender in
                    Task { await performVideoChatJoin(participantId: sender) }
                }
            }
            .sheet(isPresented: $showsVideoChatScheduler) {
                NavigationStack {
                    VideoChatScheduleView(
                        chatId: chat.id,
                        service: chatVM.service,
                    ) { call in
                        applyCreatedVideoChat(call)
                    }
                }
            }
            .sheet(isPresented: $showsRtmpSetup) {
                NavigationStack {
                    VideoChatRtmpView(
                        chatId: chat.id,
                        service: chatVM.service,
                        createsStream: true,
                    ) { call in
                        applyCreatedVideoChat(call)
                    }
                }
            }
    }

    private func withAlerts(_ content: some View) -> some View {
        content
            .alert(
                Text(isLiveStream ? .chatInfoStartLiveStream : .chatInfoStartVoiceChat),
                isPresented: $showsVideoChatStartOptions,
            ) {
                Button(.chatInfoVideoChatStartNow) {
                    startVideoChat()
                }
                Button(.chatInfoVideoChatSchedule) {
                    showsVideoChatScheduler = true
                }
                Button(.chatInfoVideoChatStreamWith) {
                    showsRtmpSetup = true
                }
                Button(.commonCancel, role: .cancel) {}
            }
            .navigationDestination(item: $managedVideoChat) { call in
                VideoChatManagementView(
                    chatId: chat.id,
                    service: chatVM.service,
                    initialCall: call,
                ) { updated in
                    if let updated {
                        chatVM.videoChatCall = updated
                    } else {
                        chatVM.refreshVideoChat()
                    }
                }
            }
            .alert(
                Text(.chatInfoDeleteConfirmTitle(chat.displayTitle)),
                isPresented: $showDeleteConfirmation,
            ) {
                if chat.actionPolicy.canDeleteCommunity {
                    Button(.chatInfoDeleteForEveryone, role: .destructive) {
                        deleteChat(forAll: true)
                    }
                } else {
                    if chat.chat.canBeDeletedOnlyForSelf {
                        Button(.chatInfoDeleteOnlyForMe, role: .destructive) {
                            deleteChat(forAll: false)
                        }
                    }
                    if chat.chat.canBeDeletedForAllUsers {
                        Button(.chatInfoDeleteForEveryone, role: .destructive) {
                            deleteChat(forAll: true)
                        }
                    }
                }
                Button(.commonCancel, role: .cancel) {
                    showDeleteConfirmation = false
                }
            }
            .alert(
                Text(.chatInfoClearHistoryConfirmTitle(chat.displayTitle)),
                isPresented: $showClearHistoryConfirmation,
            ) {
                if chat.chat.canBeDeletedOnlyForSelf {
                    Button(.chatInfoClearOnlyForMe, role: .destructive) { clearHistory(forEveryone: false) }
                }
                if chat.chat.canBeDeletedForAllUsers {
                    Button(.chatInfoClearForEveryone, role: .destructive) { clearHistory(forEveryone: true) }
                }
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(.chatInfoClearHistoryMessage)
            }
            .alert(
                Text(leaveConfirmationTitle),
                isPresented: $showLeaveConfirmation,
            ) {
                Button(chat.kind == .channel ? .chatInfoLeaveChannel : .chatInfoLeaveGroup, role: .destructive) {
                    leaveChat()
                }
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(.chatInfoLeaveMessage)
            }
            .alert(Text(.chatInfoStartSecretChat), isPresented: $showsStartSecretChatConfirmation) {
                Button(.chatInfoStartSecretChatStart) { startSecretChat() }
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(.chatInfoStartSecretChatMessage(chat.displayTitle))
            }
            .alert(
                Text(.chatInfoErrorTitle),
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: {
                        if !$0 {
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

    private func moreMenu(_ info: TelegramChatInfoData) -> some View {
        Menu {
            moreMenuContent(info)
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel(Text(.chatInfoMore))
    }

    @ViewBuilder private func moreMenuContent(_ info: TelegramChatInfoData) -> some View {
        let policy = chat.actionPolicy

        if canStartSecretChat {
            Button(.chatInfoStartSecretChat, systemImage: "lock.fill") {
                showsStartSecretChatConfirmation = true
            }
            .disabled(isStartingSecretChat)
        }

        if canEditAutoDelete(info) {
            Menu(.chatInfoAutoDeleteMenu, systemImage: "timer") {
                autoDeletePresetButtons(info)
                Button(.autoDeleteSetCustomTime) { showsAutoDeleteCustomTime = true }
            }
            .disabled(isSavingAutoDelete)
        } else if autoDeleteSeconds(info) > 0 {
            Label(.chatInfoAutoDeleteStatus(Self.autoDeleteLabel(autoDeleteSeconds(info))), systemImage: "timer")
        }

        if info.canViewStatistics {
            Button(.chatInfoViewStatistics, systemImage: "chart.bar") { showsStatistics = true }
        }

        if info.canBoost {
            Button(
                chat.kind == .channel ? .boostLevelsTitleChannel : .boostLevelsTitleGroup,
                systemImage: "bolt.fill",
            ) {
                openBoost(info)
            }
        }

        if policy.canClearHistory {
            Button(.chatInfoClearHistory, systemImage: "trash", role: .destructive) {
                showClearHistoryConfirmation = true
            }
        }

        if let leaveTitle = policy.leaveActionTitle {
            Button(leaveTitle, systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                showLeaveConfirmation = true
            }
        }

        if policy.canDeleteChat, policy.leaveActionTitle == nil {
            Button(policy.deleteActionTitle, systemImage: "trash", role: .destructive) {
                showDeleteConfirmation = true
            }
        }

        if info.blockableUserId != nil {
            Button(
                blockActionTitle(info),
                systemImage: info.isBlocked ? "checkmark.circle" : "hand.raised.slash",
                role: info.isBlocked ? nil : .destructive,
            ) {
                toggleBlocked()
            }
        }

        if chat.chat.canBeReported {
            let title = String(localized: chat.kind == .privateChat ? .chatInfoReportUser : .chatInfoReport)
            Button(title, systemImage: "exclamationmark.triangle", role: .destructive) {
                reportRequest = TelegramReportRequest(chatId: chat.id, messageIds: [], title: title)
            }
        }
    }

    private func autoDeletePresetButtons(_ info: TelegramChatInfoData) -> some View {
        ForEach(Self.autoDeletePresets, id: \.seconds) { preset in
            Button {
                setAutoDelete(preset.seconds)
            } label: {
                if autoDeleteSeconds(info) == preset.seconds {
                    Label(preset.title, systemImage: "checkmark")
                } else {
                    Text(preset.title)
                }
            }
        }
    }

    private func autoDeleteSeconds(_ info: TelegramChatInfoData) -> Int {
        autoDeleteOverride ?? info.messageAutoDeleteTime
    }

    private func canEditAutoDelete(_ info: TelegramChatInfoData) -> Bool {
        guard !chat.isSavedMessages else { return false }
        switch chat.kind {
        case .bot, .privateChat:
            return true
        case .channel, .group:
            return info.canChangeInfo
        }
    }

    private func setAutoDelete(_ seconds: Int) {
        guard let info, seconds != autoDeleteSeconds(info), !isSavingAutoDelete else { return }
        let previous = autoDeleteSeconds(info)
        autoDeleteOverride = seconds
        isSavingAutoDelete = true
        let service = chatVM.service
        let chatId = chat.id
        Task {
            defer { isSavingAutoDelete = false }
            do {
                _ = try await service.setChatMessageAutoDeleteTime(
                    chatId: chatId,
                    messageAutoDeleteTime: seconds,
                )
            } catch {
                autoDeleteOverride = previous
                errorMessage = telegramErrorDescription(error)
            }
        }
    }

    /// Matches Telegram-iOS: these live in the nav bar's "..." menu, not as list rows - only
    /// "Add to Contacts" (a `ChatInfoProfileInformationSection` row) and the destructive-adjacent
    /// mute control (a header quick-action) are pulled out into the scrolling content itself.
    private func hasMoreMenuItems(_ info: TelegramChatInfoData) -> Bool {
        let policy = chat.actionPolicy
        return canStartSecretChat
            || canEditAutoDelete(info)
            || autoDeleteSeconds(info) > 0
            || info.blockableUserId != nil
            || chat.chat.canBeReported
            || policy.canLeave
            || policy.canClearHistory
            || policy.canDeleteChat
    }

    /// Like Telegram: the boosts list for the owner and admins who can invite, the boost screen
    /// for everyone else.
    private func openBoost(_ info: TelegramChatInfoData) {
        if info.opensBoostList {
            showsBoostList = true
        } else {
            boostLevels = TelegramBoostLevels(chatId: chat.id, isOwner: false, service: chatVM.service)
        }
    }

    private func canEditCommunity(_ info: TelegramChatInfoData) -> Bool {
        (chat.kind == .group || chat.kind == .channel) && info.canOpenCommunityEdit
    }

    /// Deleting waits for the Edit sheet to close, so leaving Chat Info doesn't race it.
    private func finishEditing() {
        let topicsChatId = topicsToggledChatId
        topicsToggledChatId = nil
        if let upgradedChatId {
            self.upgradedChatId = nil
            let oldChatId = chat.id
            Task {
                await RootVM.shared.replaceUpgradedChat(oldChatId, with: upgradedChatId)
                if let topicsChatId {
                    await RootVM.shared.refreshTopics(chatId: topicsChatId)
                }
            }
        } else if let topicsChatId {
            Task { await RootVM.shared.refreshTopics(chatId: topicsChatId) }
        } else if deletesAfterEdit {
            deletesAfterEdit = false
            deleteChat(forAll: true)
        } else {
            Task { await loadInfo() }
        }
    }

    /// Topics apply as their screen closes, so this can come before or after Edit closes; either
    /// way the chat's screen changes once Edit is gone.
    private func refreshTopics(chatId: Int64) {
        if showsEdit {
            topicsToggledChatId = chatId
        } else {
            Task { await RootVM.shared.refreshTopics(chatId: chatId) }
        }
    }

    private func deleteChat(forAll: Bool) {
        RootVM.shared.deleteChat(chat, forAll: forAll)
        dismiss()
    }

    private func clearHistory(forEveryone: Bool) {
        RootVM.shared.clearHistory(chat, forEveryone: forEveryone)
        dismiss()
    }

    private func leaveChat() {
        RootVM.shared.leave(chat)
        dismiss()
    }

    private func startSecretChat() {
        guard let userId = info?.privateChatUserId, !isStartingSecretChat else { return }
        isStartingSecretChat = true
        let service = chatVM.service
        Task {
            defer { isStartingSecretChat = false }
            do {
                let chat = try await service.createNewSecretChat(userId: userId)
                guard let customChat = await RootVM.shared.getCustomChat(from: chat.id) else {
                    errorMessage = String(localized: .chatInfoSecretChatOpenFailed)
                    return
                }
                dismiss()
                await Task.yield()
                RootVM.shared.navigate(to: .customChat(customChat))
            } catch {
                errorMessage = telegramErrorDescription(error)
            }
        }
    }

    private func openSharedMediaMessage(_ messageId: Int64) {
        showsSharedMedia = false
        Task { @MainActor in
            await Task.yield()
            dismiss()
            await Task.yield()
            chatVM.navigateToMessage(id: messageId)
        }
    }

    /// Header quick-action, so it needs to render (best-effort) before `info` finishes loading.
    private func isMuted(_ info: TelegramChatInfoData?) -> Bool {
        if let muteOverride {
            return muteOverride
        }
        let settings = chat.notificationSettings
        guard settings.useDefaultMuteFor else { return settings.muteFor > 0 }
        return (info?.defaultMuteFor ?? 0) > 0
    }

    private func setMuteDuration(_ duration: Int) {
        muteOverride = duration > 0
        muteExpiry = telegramMuteExpiry(muteFor: duration)
        RootVM.shared.setMuteDuration(duration, for: chat)
    }

    /// TDLib's `muteFor` is the time left when it sent the settings, so the date is worked out
    /// from a fresh copy of the chat here, and again whenever new settings arrive.
    private func refreshMuteExpiry() async {
        guard let freshChat = try? await chatVM.service.getChat(chatId: chat.chat.id) else { return }
        muteExpiry = telegramMuteExpiry(freshChat.notificationSettings)
    }

    /// Telegram-iOS's "Disable sound" sets the chat's sound to None; "Enable sound" back to the
    /// default.
    private func setSoundEnabled(_ isEnabled: Bool) {
        soundEnabledOverride = isEnabled
        let service = chatVM.service
        let chatId = chat.chat.id
        let current = chat.notificationSettings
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

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    private func blockActionTitle(_ info: TelegramChatInfoData) -> String {
        if info.isBot {
            return String(localized: info.isBlocked ? .chatInfoRestartBot : .chatInfoStopBot)
        }
        return String(localized: info.isBlocked ? .chatInfoUnblockUser : .chatInfoBlockUser)
    }

    private func toggleBlocked() {
        guard let current = info, let userId = current.blockableUserId else { return }
        Task {
            do {
                let blocked = !current.isBlocked
                _ = try await chatVM.service.setMessageSenderBlockList(
                    blockList: blocked ? .blockListMain : nil,
                    senderId: .messageSenderUser(.init(userId: userId)),
                )
                guard !Task.isCancelled else { return }
                info?.isBlocked = blocked
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func loadInfo() async {
        isLoading = true
        defer { isLoading = false }

        do {
            let loaded = try await TelegramChatInfoLoader(service: chatVM.service).load(chatId: chat.id)
            guard !Task.isCancelled else { return }
            info = loaded
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
            info = nil
        }
    }

    private func startVideoChat() {
        Task { @MainActor in
            let started = await TelegramCallSession.shared.createVideoChat(chatId: chat.id)
            if !started {
                errorMessage = String(
                    localized: isLiveStream ? .chatInfoLiveStreamStartFailed : .chatInfoVoiceChatStartFailed,
                )
            }
        }
    }

    private func joinVideoChat() {
        guard hasActiveVideoChat else { return }
        Task { @MainActor in
            if TelegramCallSession.shared.groupCallCoordinator != nil {
                TelegramCallSession.shared.restoreCallView()
                return
            }
            let identities = await chatVM.videoChatJoinIdentities()
            if identities.count > 1 {
                videoChatJoinCandidates = VideoChatJoinCandidates(senders: identities)
                return
            }
            await performVideoChatJoin(participantId: identities.first ?? videoChat.defaultParticipantId)
        }
    }

    private func performVideoChatJoin(participantId: MessageSender?) async {
        let joined = await TelegramCallSession.shared.joinVideoChat(
            groupCallId: videoChat.groupCallId,
            participantId: participantId,
        )
        if !joined {
            errorMessage =
                String(localized: isLiveStream ? .chatInfoLiveStreamOpenFailed : .chatInfoVoiceChatOpenFailed)
        }
    }

    private func startScheduledVideoChat() {
        guard hasActiveVideoChat else { return }
        Task { @MainActor in
            let joined = await TelegramCallSession.shared.joinVideoChat(
                groupCallId: videoChat.groupCallId,
                participantId: videoChat.defaultParticipantId,
                startScheduled: true,
            )
            if !joined {
                errorMessage = String(
                    localized: isLiveStream
                        ? .chatInfoScheduledLiveStreamStartFailed
                        : .chatInfoScheduledVoiceChatStartFailed,
                )
            }
        }
    }

    private func toggleVideoChatReminder() {
        guard let videoChatDetails else { return }
        Task { @MainActor in
            do {
                _ = try await chatVM.service.toggleVideoChatEnabledStartNotification(
                    enabledStartNotification: !videoChatDetails.enabledStartNotification,
                    groupCallId: videoChatDetails.id,
                )
                chatVM.refreshVideoChat()
            } catch {
                errorMessage = telegramErrorDescription(error)
            }
        }
    }

    private func applyCreatedVideoChat(_ call: GroupCall) {
        chatVM.applyCreatedVideoChat(call)
    }
}
