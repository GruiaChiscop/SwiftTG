// MacConversationView.swift

import AppKit
import SwiftUI
import TDLibKit

// MARK: - MacConversationView

struct MacConversationView: View {
    // MARK: Internal

    @Bindable var model: MacSessionModel

    let chat: ChatListItemState

    var body: some View {
        @Bindable var videoNotePlayer = TelegramVideoNotePlayer.shared
        VStack(spacing: 0) {
            MacConversationHeader(
                title: isViewingScopedTopic ? (model.openedTopicTitle ?? chat.displayTitle) : chat.displayTitle,
                status: isViewingScopedTopic ? nil : model.conversationHeaderStatus,
                onGoBack: isViewingScopedTopic ? { model.closeOpenedTopic() } : nil,
                onOpenInfo: { showsChatInfo = true },
            )
            Divider()
            if model.isConversationSearchActive {
                conversationSearchField
                Divider()
            } else {
                // Pinned-message state is known as soon as the chat opens, while the translation
                // banner only appears later, once background language detection resolves. Pinned
                // first keeps its position stable when translation shows up afterward - appended
                // below instead of inserted above an already-visible banner.
                if model.currentPinnedMessage != nil {
                    pinnedMessageBanner
                    Divider()
                }
                if model.showsChatTranslationBanner || model.isChatTranslationEnabled {
                    chatTranslationBanner
                    Divider()
                }
            }
            messages
            Divider()
            if model.isConversationSearchActive {
                conversationSearchNavigationBar
            } else if chat.membership == .notMember, !isViewingCommentThread {
                // Telegram has no separate "Join Group" step for channel comments - sending your
                // first comment silently adds you to the discussion group server-side, matching
                // iOS's `ChatVM.isCommentThread` bypass.
                joinChatButton
            } else if chat.kind != .channel || chat.canPostMessages == true {
                composer
            } else {
                Text(.chatChannelAdminsOnly)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
        }
        .sheet(isPresented: $showsChatInfo) {
            MacChatInfoView(model: model, chat: chat)
        }
        .sheet(isPresented: $showsPinnedMessages) {
            MacPinnedMessagesView(model: model)
        }
        .sheet(isPresented: $videoNotePlayer.isPresentingViewOnce) {
            TelegramViewOnceVideoNotePlayerView(player: videoNotePlayer)
                .frame(minWidth: 520, minHeight: 520)
        }
        .sheet(isPresented: $showsScheduleSendPicker) {
            MacScheduleSendView(allowsSendWhenOnline: model.openedChat?.kind == .privateChat) { schedulingState in
                model.submitComposer(schedulingState: schedulingState)
            }
        }
        .sheet(isPresented: $showsScheduleVoicePicker) {
            MacScheduleSendView(allowsSendWhenOnline: model.openedChat?.kind == .privateChat) { schedulingState in
                model.sendVoiceRecording(schedulingState: schedulingState)
            }
        }
        .sheet(isPresented: $showsScheduleVideoPicker) {
            MacScheduleSendView(
                allowsSendWhenOnline: model.openedChat?.kind == .privateChat,
                allowsRepeat: true,
            ) { schedulingState in
                model.sendVideoRecording(schedulingState: schedulingState)
            }
        }
        .sheet(isPresented: $showsVideoEffectPicker) {
            TelegramMessageEffectPicker(service: model.service) { effectId in
                model.sendVideoRecording(effectId: effectId)
            }
        }
        .sheet(isPresented: $showsPollComposer) {
            TelegramPollComposerView { draft in
                guard let chatId = model.openedChatId else { return }
                try await TelegramPollSending.send(
                    draft: draft,
                    service: model.service,
                    chatId: chatId,
                    replyToMessageId: model.replyingToMessage?.id,
                    topicId: model.openedTopic,
                )
                model.replyingToMessage = nil
                model.saveCurrentDraft()
            }
        }
        .sheet(isPresented: $showsContactComposer) {
            TelegramContactComposerView(service: model.service) { draft in
                guard let chatId = model.openedChatId else { return }
                try await TelegramContactSending.send(
                    draft: draft,
                    service: model.service,
                    chatId: chatId,
                    replyToMessageId: model.replyingToMessage?.id,
                    topicId: model.openedTopic,
                )
                model.replyingToMessage = nil
                model.saveCurrentDraft()
            }
        }
        .sheet(isPresented: $showsLocationComposer) {
            TelegramLocationComposerView(
                requestCurrentLocation: { try await PermissionsManager.shared.requestCurrentLocation() },
            ) { draft in
                guard let chatId = model.openedChatId else { return }
                try await TelegramLocationSending.send(
                    draft: draft,
                    service: model.service,
                    chatId: chatId,
                    replyToMessageId: model.replyingToMessage?.id,
                    topicId: model.openedTopic,
                )
                model.replyingToMessage = nil
                model.saveCurrentDraft()
            }
        }
        .sheet(isPresented: $showsChecklistComposer) {
            TelegramChecklistComposerView { draft in
                guard let chatId = model.openedChatId else { return }
                try await TelegramChecklistSending.send(
                    draft: draft,
                    service: model.service,
                    chatId: chatId,
                    replyToMessageId: model.replyingToMessage?.id,
                    topicId: model.openedTopic,
                )
                model.replyingToMessage = nil
                model.saveCurrentDraft()
            }
        }
        .sheet(isPresented: Binding(
            get: { !model.selectedPhotoURLs.isEmpty || !model.selectedDocumentURLs.isEmpty },
            set: { isPresented in
                guard !isPresented else { return }
                model.selectedPhotoURLs.removeAll()
                model.selectedDocumentURLs.removeAll()
            },
        )) {
            MacAttachmentPreview(model: model)
        }
        .onChange(of: model.isConversationSearchActive) { _, isActive in
            conversationSearchFocused = isActive
        }
        .onChange(of: model.conversationSearchQuery) {
            model.conversationSearchQueryDidChange()
        }
        .task(id: chat.chatId) {
            await model.favoriteStickers.load()
            pollIsAvailable = false
            pollIsAvailable = await TelegramPollSending.isAvailable(
                service: model.service,
                chatId: chat.chatId,
            )
        }
        .task {
            checklistIsAvailable = await TelegramChecklistSending.isAvailable(service: model.service)
        }
        .task(id: model.sendAsIdentity) {
            sendAsAccessibilityLabel = await telegramSendAsAccessibilityLabel(
                for: model.sendAsIdentity,
                service: model.service,
            )
        }
        .alert(Text(.chatComposerPremiumRequired), isPresented: $showsChecklistPremiumAlert) {
            Button(.commonOK, role: .cancel) {}
        } message: {
            Text(.chatComposerChecklistsPremium)
        }
    }

    // MARK: Private

    @FocusState private var conversationSearchFocused
    @State private var selectedMessageId: Int64?
    @State private var isAtBottom = false
    @State private var isJoiningChat = false
    @State private var showsChatInfo = false
    @State private var showsPinnedMessages = false
    @State private var showsPollComposer = false
    @State private var showsChecklistComposer = false
    @State private var showsContactComposer = false
    @State private var showsLocationComposer = false
    @State private var showsChecklistPremiumAlert = false
    @State private var checklistIsAvailable = false
    @State private var showsScheduleSendPicker = false
    @State private var showsScheduleVoicePicker = false
    @State private var showsScheduleVideoPicker = false
    @State private var showsVideoEffectPicker = false
    @State private var showsStickersAndGifsPicker = false
    @State private var pollIsAvailable = false
    @State private var sendAsAccessibilityLabel = String(localized: .chatComposerSendAs)

    private var isSendingAsChannel: Bool {
        if case .messageSenderChat = model.sendAsIdentity { return true }
        return false
    }

    private var isViewingForumTopic: Bool {
        if case .messageTopicForum = model.openedTopic {
            true
        } else {
            false
        }
    }

    private var isViewingCommentThread: Bool {
        if case .messageTopicThread = model.openedTopic {
            true
        } else {
            false
        }
    }

    private var isViewingScopedTopic: Bool {
        isViewingForumTopic || isViewingCommentThread
    }

    private var shouldFollowLatestMessage: Bool {
        switch model.messages.change {
        case .newMessage(let update):
            isAtBottom || update.message.isOutgoing
        case .messageSendSucceeded:
            true
        case .messageSendFailed:
            true
        default:
            false
        }
    }

    private var unreadBoundaryMessageId: Int64? {
        guard model.openedUnreadCount > 0 else { return nil }
        return model.messages.orderedMessageIds.first { messageId in
            guard let message = model.messages.messages[messageId] else { return false }
            return !message.isOutgoing && message.id > model.openedLastReadInboxMessageId
        }
    }

    private var composerText: String {
        (model.editingMessage == nil ? model.messageText : model.editMessageText).string
    }

    private var videoRecordingStatus: String {
        if model.videoRecorder.isFinalizing {
            String(localized: .macComposerPreparingVideo)
        } else if model.videoRecorder.isPaused {
            String(localized: .macComposerVideoPaused(telegramClockDuration(Int(model.videoRecorder.duration))))
        } else {
            telegramClockDuration(Int(model.videoRecorder.duration))
        }
    }

    private var pinnedMessageSummary: String {
        guard let message = model.currentPinnedMessage else { return "" }
        return telegramQuotedMessageExcerpt(telegramMessageContentDescription(message))
    }

    private var detectedChatLanguageName: String {
        guard let code = model.detectedChatLanguage else { return "" }
        return Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    private var conversationSearchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField(String(localized: .chatSearchMessages), text: $model.conversationSearchQuery)
                .textFieldStyle(.roundedBorder)
                .focused($conversationSearchFocused)
                .onSubmit {
                    if model.canSelectOlderConversationSearchResult {
                        model.selectOlderConversationSearchResult()
                    }
                }

            Button(.commonCancel, role: .cancel) {
                model.endConversationSearch()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(10)
        .background(.bar)
    }

    private var chatTranslationBanner: some View {
        HStack(spacing: 8) {
            Text(model.isChatTranslationEnabled
                ? String(localized: .chatTranslatedFrom(detectedChatLanguageName))
                : String(localized: .chatTranslateFrom(detectedChatLanguageName)))
                .font(.subheadline)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !model.isChatTranslationEnabled {
                Button(.commonDismiss) {
                    model.dismissChatTranslationSuggestion()
                }
            }

            Button(model.isChatTranslationEnabled ? .chatShowOriginal : .chatTranslate) {
                if model.isChatTranslationEnabled {
                    model.disableChatTranslation()
                } else {
                    model.enableChatTranslation()
                }
            }
            .keyboardShortcut(model.isChatTranslationEnabled ? nil : .defaultAction)
        }
        .padding(10)
        .background(.bar)
    }

    private var pinnedMessageBanner: some View {
        HStack(spacing: 8) {
            Button {
                guard let message = model.currentPinnedMessage else { return }
                model.activateChat(chat.chatId, messageId: message.id)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(.pinnedBannerTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tint)
                    Text(pinnedMessageSummary)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Button(.pinnedBannerShowAll, systemImage: "chevron.right") {
                showsPinnedMessages = true
            }
            .labelStyle(.iconOnly)
            .frame(width: 36, height: 36)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var conversationSearchNavigationBar: some View {
        HStack(spacing: 12) {
            if model.isSearchingConversation {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
            }

            Text(model.conversationSearchStatus)
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text(.chatSearchResults(model.conversationSearchStatus)))

            Spacer()

            Button(.chatSearchOlderResult, systemImage: "chevron.up") {
                model.selectOlderConversationSearchResult()
            }
            .labelStyle(.iconOnly)
            .disabled(!model.canSelectOlderConversationSearchResult || model.isSearchingConversation)

            Button(.chatSearchNewerResult, systemImage: "chevron.down") {
                model.selectNewerConversationSearchResult()
            }
            .labelStyle(.iconOnly)
            .disabled(!model.canSelectNewerConversationSearchResult || model.isSearchingConversation)
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 12)
        .background(.bar)
    }

    private var messages: some View {
        ZStack {
            MacMessageTable(
                model: model,
                chat: chat,
                unreadBoundaryMessageId: unreadBoundaryMessageId,
                shouldFollowLatestMessage: shouldFollowLatestMessage,
                selectedMessageId: $selectedMessageId,
                isAtBottom: $isAtBottom,
                onLoadOlder: {
                    Task { await model.loadOlderMessages() }
                },
            )
            .onChange(of: chat.chatId) {
                selectedMessageId = nil
                isAtBottom = false
                model.latestHistoryTargetMessageId = nil
            }
            .onChange(of: selectedMessageId) { _, messageId in
                guard let messageId,
                      let message = model.messages.messages[messageId]
                else { return }
                Task { await model.loadAvailableReactions(for: message) }
            }
            .overlay(alignment: .bottomTrailing) {
                if !isAtBottom,
                   model.messages.orderedMessageIds.last != nil
                {
                    Button(.macConversationScrollToBottom, systemImage: "arrow.down") {
                        Task { await model.loadLatestMessages() }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(12)
                }
            }
            .overlay(alignment: .top) {
                if model.isLoadingOlderMessages {
                    ProgressView(.macConversationLoading)
                        .controlSize(.small)
                        .padding(8)
                        .background(.regularMaterial, in: Capsule())
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            if model.isLoadingMessages, model.messages.orderedMessageIds.isEmpty {
                ProgressView(.macConversationLoadingMessages)
                    .padding()
            }
        }
    }

    private var joinChatButton: some View {
        Button {
            isJoiningChat = true
            model.joinChat(chat)
        } label: {
            HStack {
                Spacer()
                if isJoiningChat {
                    ProgressView()
                } else {
                    Text(chat.kind == .channel ? .chatJoinChannel : .chatJoinGroup)
                        .font(.body.weight(.semibold))
                }
                Spacer()
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isJoiningChat)
        .onChange(of: chat.membership) { _, newValue in
            guard newValue != .notMember else { return }
            isJoiningChat = false
        }
    }

    private var composer: some View {
        @Bindable var videoRecorder = model.videoRecorder
        return VStack(alignment: .leading, spacing: 8) {
            if let contextMessage = model.editingMessage ?? model.replyingToMessage {
                HStack(spacing: 8) {
                    Image(systemName: model.editingMessage == nil ? "arrowshape.turn.up.left" : "square.and.pencil")
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.editingMessage == nil ? .macComposerReplyingToMessage : .macComposerEditingMessage)
                            .font(.caption.bold())
                        Text(macMessageText(contextMessage))
                            .lineLimit(1)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(.commonCancel, systemImage: "xmark") {
                        model.cancelReplyOrEdit()
                    }
                    .labelStyle(.iconOnly)
                }
            }

            if model.selectedPhotoURLs.isEmpty,
               model.selectedDocumentURLs.isEmpty,
               let preview = model.activeLinkPreviewComposer.preview
            {
                linkPreviewAccessory(preview)
            }

            TelegramStickerSuggestionBar(
                service: model.service,
                chatId: chat.chatId,
                replyToMessageId: model.replyingToMessage?.id,
                topicId: model.openedTopic,
                text: model.messageText.string,
                isEnabled: !showsStickersAndGifsPicker
                    && !model.isRecordingVoice
                    && model.editingMessage == nil
                    && model.selectedPhotoURLs.isEmpty
                    && model.selectedDocumentURLs.isEmpty,
                onSendingChanged: { model.isSubmittingMessage = $0 },
                onSent: {
                    model.messageText = NSAttributedString(string: "")
                    model.replyingToMessage = nil
                    model.saveCurrentDraft()
                },
            ) { sticker in
                MacStickerView(
                    model: model,
                    sticker: sticker,
                    maxSide: 64,
                    playsAnimation: false,
                )
            }

            if model.videoRecorder.isPreparing || model.videoRecorder.isRecording || model.videoRecorder.isPaused
                || model.videoRecorder.isFinalizing
            {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        if videoRecorder.hasPreview {
                            TelegramVideoNotePlaybackPreview(
                                sourceURLs: videoRecorder.previewSourceURLs,
                                trimRange: videoRecorder.normalizedTrimRange,
                                isMuted: videoRecorder.isMuted,
                            )
                            .frame(width: 96, height: 96)
                            .clipShape(Circle())
                        } else {
                            TelegramVideoNoteCapturePreview(
                                session: videoRecorder.captureSession,
                                position: videoRecorder.cameraPosition,
                            )
                            .frame(width: 96, height: 96)
                            .clipShape(Circle())
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(videoRecordingStatus)
                                .monospacedDigit()
                            if chat.kind == .privateChat {
                                Toggle(.chatComposerViewOnce, isOn: $videoRecorder.isViewOnce)
                                    .toggleStyle(.checkbox)
                            }
                        }
                        Spacer()
                        Button(.chatComposerCancelRecording, systemImage: "xmark", role: .cancel) {
                            model.cancelVideoRecording()
                        }
                        Button(
                            videoRecorder.hasPreview ? .chatComposerRecordMore : .chatComposerPauseRecording,
                            systemImage: videoRecorder.hasPreview ? "record.circle" : "pause.fill",
                        ) {
                            Task { await model.toggleVideoRecordingPause() }
                        }
                        .disabled(videoRecorder.isPreparing || videoRecorder.isFinalizing)
                        if videoRecorder.hasPreview {
                            Button(
                                videoRecorder.isMuted ? .chatComposerUnmutePreview : .chatComposerMutePreview,
                                systemImage: videoRecorder.isMuted ? "speaker.wave.2.fill" : "speaker.slash.fill",
                            ) {
                                videoRecorder.isMuted.toggle()
                            }
                        }
                        Button(.chatComposerSendVideoMessage, systemImage: "paperplane.fill") {
                            model.sendVideoRecording()
                        }
                        .keyboardShortcut(.return, modifiers: [.command])
                        .disabled(!videoRecorder.isRecording && !videoRecorder.isPaused)
                        .contextMenu {
                            Button(.chatComposerSendSilently, systemImage: "bell.slash") {
                                model.sendVideoRecording(disableNotification: true)
                            }
                            if chat.kind == .privateChat {
                                Button(.chatComposerSendWithEffectMenu, systemImage: "sparkles") {
                                    showsVideoEffectPicker = true
                                }
                            }
                            Button(.chatComposerSendLaterMenu, systemImage: "clock") {
                                showsScheduleVideoPicker = true
                            }
                            .disabled(videoRecorder.isViewOnce)
                        }
                    }

                    if videoRecorder.hasPreview {
                        let duration = max(0, videoRecorder.duration)
                        let minimumDuration = min(TelegramVideoNoteEditing.minimumTrimDuration, duration)
                        LabeledContent(String(localized: .chatComposerTrimStart)) {
                            Slider(
                                value: $videoRecorder.trimStart,
                                in: 0...max(0, duration - minimumDuration),
                                step: 0.1,
                            )
                            .accessibilityValue(Text(.chatComposerTrimSeconds(
                                videoRecorder.trimStart.formatted(.number.precision(.fractionLength(1))),
                            )))
                        }
                        LabeledContent(String(localized: .chatComposerTrimEnd)) {
                            Slider(
                                value: $videoRecorder.trimEnd,
                                in: minimumDuration...max(minimumDuration, duration),
                                step: 0.1,
                            )
                            .accessibilityValue(Text(.chatComposerTrimSeconds(
                                videoRecorder.trimEnd.formatted(.number.precision(.fractionLength(1))),
                            )))
                        }
                        .onChange(of: videoRecorder.trimStart) { videoRecorder.normalizeTrimValues() }
                        .onChange(of: videoRecorder.trimEnd) { videoRecorder.normalizeTrimValues() }
                    }
                }
            } else if model.isRecordingVoice {
                HStack(spacing: 10) {
                    Image(systemName: "waveform")
                        .foregroundStyle(.red)
                        .accessibilityHidden(true)
                    Text(telegramClockDuration(Int(model.voiceRecordingDuration)))
                        .monospacedDigit()
                    if chat.kind == .privateChat, !chat.isSavedMessages {
                        Toggle(.chatComposerViewOnce, isOn: $model.voiceRecordingIsViewOnce)
                            .toggleStyle(.checkbox)
                    }
                    Spacer()
                    Button(.chatComposerCancelRecording, systemImage: "xmark", role: .cancel) {
                        model.cancelVoiceRecording()
                    }
                    Button(.chatComposerSendVoiceMessage, systemImage: "paperplane.fill") {
                        model.sendVoiceRecording()
                    }
                    .keyboardShortcut(.return, modifiers: [.command])
                    .contextMenu {
                        Button(.chatComposerSendLaterMenu, systemImage: "clock") {
                            showsScheduleVoicePicker = true
                        }
                        .disabled(model.voiceRecordingIsViewOnce)
                    }
                }
            } else {
                HStack(alignment: .bottom, spacing: 10) {
                    if model.sendAsCandidates.count > 1 {
                        Button {
                            model.showsSendAsPicker = true
                        } label: {
                            Image(systemName: isSendingAsChannel ? "megaphone.fill" : "person.crop.circle.fill")
                        }
                        .labelStyle(.iconOnly)
                        .help(Text(.chatComposerSendAs))
                        .accessibilityLabel(sendAsAccessibilityLabel)
                        .disabled(model.editingMessage != nil)
                        .sheet(isPresented: $model.showsSendAsPicker) {
                            TelegramSendAsPicker(
                                candidates: TelegramSendAsCandidates(senders: model.sendAsCandidates),
                                currentSender: model.sendAsIdentity,
                                service: model.service,
                            ) { sender in
                                model.setSendAsIdentity(sender)
                            }
                        }
                    }

                    Menu(.chatComposerAttach, systemImage: "paperclip") {
                        Button(.macComposerAttachPhotos, systemImage: "photo") { model.choosePhotos() }
                        Button(.macComposerAttachFiles, systemImage: "doc") { model.chooseDocuments() }
                        if pollIsAvailable {
                            Button(.chatComposerAttachPoll, systemImage: "chart.bar") { showsPollComposer = true }
                                .disabled(model.editingMessage != nil)
                        }
                        Button(.chatComposerAttachChecklist, systemImage: "checklist") {
                            guard checklistIsAvailable else {
                                showsChecklistPremiumAlert = true
                                return
                            }
                            showsChecklistComposer = true
                        }
                        .disabled(model.editingMessage != nil)
                        Button(.chatComposerAttachContact, systemImage: "person.crop.circle") {
                            showsContactComposer = true
                        }
                        .disabled(model.editingMessage != nil)
                        Button(.chatComposerAttachLocation, systemImage: "location") {
                            showsLocationComposer = true
                        }
                        .disabled(model.editingMessage != nil)
                    }
                    .labelStyle(.iconOnly)
                    .help(Text(.macComposerAttachHelp))

                    let isEditing = model.editingMessage != nil
                    MacComposerTextField(
                        text: isEditing ? $model.editMessageText : $model.messageText,
                        accessibilityLabel: isEditing
                            ? String(localized: .macComposerEditMessage)
                            : (model.composerPlaceholder ?? String(localized: .macComposerMessage)),
                        contextID: model.editingMessage.map { AnyHashable($0.id) } ?? AnyHashable("composer"),
                        onPasteFiles: isEditing ? { _ in false } : model.attachPastedFiles,
                        onSubmit: { model.submitComposer() },
                    )
                    .frame(minHeight: 32, idealHeight: 48, maxHeight: 112)

                    Button(.macComposerStickersAndGifs, systemImage: "face.smiling") {
                        showsStickersAndGifsPicker.toggle()
                    }
                    .labelStyle(.iconOnly)
                    .disabled(model.editingMessage != nil)
                    .popover(isPresented: $showsStickersAndGifsPicker, arrowEdge: .bottom) {
                        TelegramStickersAndGifsPickerView(
                            service: model.service,
                            chatId: chat.chatId,
                            replyToMessageId: model.replyingToMessage?.id,
                            allowsSendWhenOnline: chat.kind == .privateChat,
                            topicId: model.openedTopic,
                            onSent: {
                                model.replyingToMessage = nil
                                model.saveCurrentDraft()
                            },
                            onClose: {
                                showsStickersAndGifsPicker = false
                            },
                        ) { sticker in
                            MacStickerView(
                                model: model,
                                sticker: sticker,
                                maxSide: 76,
                                playsAnimation: false,
                            )
                        } stickerContextPreview: { sticker in
                            MacStickerView(
                                model: model,
                                sticker: sticker,
                                maxSide: 200,
                                playsAnimation: true,
                            )
                        } gifPreview: { animation in
                            MacGifThumbnailView(model: model, animation: animation)
                        }
                        .frame(width: 440, height: 500)
                    }

                    if model.editingMessage == nil,
                       model.selectedDocumentURLs.isEmpty,
                       model.selectedPhotoURLs.isEmpty,
                       composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    {
                        Button(.chatComposerRecordVoiceMessage, systemImage: "mic.fill") {
                            Task { await model.startVoiceRecording() }
                        }
                        .labelStyle(.iconOnly)
                        Button(.chatComposerRecordVideoMessage, systemImage: "video.fill") {
                            Task { await model.startVideoRecording() }
                        }
                        .labelStyle(.iconOnly)
                    } else {
                        Button(
                            model.editingMessage == nil ? .commonSend : .macComposerSaveChanges,
                            systemImage: model.editingMessage == nil ? "paperplane.fill" : "checkmark",
                        ) {
                            model.submitComposer()
                        }
                        .labelStyle(.iconOnly)
                        .keyboardShortcut(.return, modifiers: [.command])
                        .disabled(
                            model.selectedDocumentURLs.isEmpty
                                && model.selectedPhotoURLs.isEmpty
                                && composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        )
                        .contextMenu {
                            if model.editingMessage == nil {
                                Button(.chatComposerSendLaterMenu, systemImage: "clock") {
                                    showsScheduleSendPicker = true
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .disabled(model.isSubmittingMessage)
    }

    private func linkPreviewAccessory(_ preview: LinkPreview) -> some View {
        HStack(alignment: .top, spacing: 6) {
            MacLinkPreviewView(model: model, preview: preview)
                .frame(maxWidth: .infinity, alignment: .leading)

            Menu(.chatComposerLinkPreviewOptions, systemImage: "ellipsis.circle") {
                Button(model.activeLinkPreviewComposer.showsAboveText ? .chatComposerLinkPreviewMoveBelow : .chatComposerLinkPreviewMoveAbove) {
                    model.activeLinkPreviewComposer.togglePosition()
                }
                if preview.hasLargeMedia {
                    Button(
                    model.activeLinkPreviewComposer.showsLargeMedia
                        ? .chatComposerLinkPreviewSmallMedia
                        : .chatComposerLinkPreviewLargeMedia,
                ) {
                        model.activeLinkPreviewComposer.toggleMediaSize()
                    }
                }
            }
            .labelStyle(.iconOnly)

            Button(.chatComposerRemoveLinkPreview, systemImage: "xmark") {
                model.activeLinkPreviewComposer.dismiss()
            }
            .labelStyle(.iconOnly)
        }
    }
}
