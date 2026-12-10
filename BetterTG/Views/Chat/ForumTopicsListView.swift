// ForumTopicsListView.swift

import Combine
import SwiftUI
import TDLibKit

// MARK: - ForumTopicsListView

/// Shown instead of `ChatView` when opening a forum-enabled supergroup (`Supergroup.isForum`) -
/// mirrors Telegram-iOS's behavior of listing topics first rather than a flat message stream.
/// Tapping a topic pushes a `ChatView` scoped to it via `messageTopic: .messageTopicForum(...)`.
struct ForumTopicsListView: View {
    // MARK: Internal

    let customChat: CustomChat
    let service: any TelegramService

    var body: some View {
        List {
            if topics.isEmpty, isLoading {
                HStack {
                    Spacer()
                    ProgressView(.forumTopicsLoading)
                    Spacer()
                }
            } else if topics.isEmpty, let errorMessage {
                ContentUnavailableView(
                    String(localized: .forumTopicsLoadFailed),
                    systemImage: "exclamationmark.triangle",
                    description: Text(errorMessage),
                )
            } else if topics.isEmpty {
                ContentUnavailableView(String(localized: .forumTopicsEmpty), systemImage: "bubble.left.and.bubble.right")
            }

            ForEach(topics, id: \.info.forumTopicId) { topic in
                Button {
                    pushedTopic = topic
                } label: {
                    topicRow(topic)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(accessibilityDescription(for: topic))
                .accessibilityActions {
                    Button(topic.isPinned ? .forumTopicsUnpin : .forumTopicsPin) { togglePinned(topic) }
                    Button(topic.info.isClosed ? .forumTopicsReopen : .forumTopicsClose) { toggleClosed(topic) }
                    Button(isMuted(topic) ? .forumTopicsUnmute : .forumTopicsMute) { muteOrShowOptions(topic) }
                    Button(.forumTopicsSound) { soundSheetTopic = topic }
                    if !topic.info.isGeneral {
                        Button(.forumTopicsEdit) { editedTopic = topic.info }
                        Button(.forumTopicsDelete, role: .destructive) { topicPendingDeletion = topic }
                    }
                }
                .swipeActions(edge: .trailing) {
                    if !topic.info.isGeneral {
                        Button(.forumTopicsDelete, role: .destructive) { topicPendingDeletion = topic }
                    }
                    Button(topic.info.isClosed ? .forumTopicsReopen : .forumTopicsClose) { toggleClosed(topic) }
                        .tint(.orange)
                }
                .swipeActions(edge: .leading) {
                    Button(topic.isPinned ? .forumTopicsUnpin : .forumTopicsPin) { togglePinned(topic) }
                        .tint(.indigo)
                }
                .contextMenu {
                    Button(topic.isPinned ? .forumTopicsUnpin : .forumTopicsPin, systemImage: topic.isPinned ? "pin.slash" : "pin") {
                        togglePinned(topic)
                    }
                    Button(
                        topic.info.isClosed ? .forumTopicsReopen : .forumTopicsClose,
                        systemImage: topic.info.isClosed ? "lock.open" : "lock",
                    ) {
                        toggleClosed(topic)
                    }
                    if isMuted(topic) {
                        Button(.forumTopicsUnmute, systemImage: "speaker.wave.2") {
                            setMuteDuration(topic, 0)
                        }
                    } else {
                        muteMenu(for: topic)
                    }
                    Button(.forumTopicsSound, systemImage: "music.note") {
                        soundSheetTopic = topic
                    }
                    if !topic.info.isGeneral {
                        Button(.forumTopicsEdit, systemImage: "pencil") { editedTopic = topic.info }
                        Button(.forumTopicsDelete, systemImage: "trash", role: .destructive) {
                            topicPendingDeletion = topic
                        }
                    }
                }
            }

            if hasMore, !topics.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .onAppear { loadNextPage() }
            }
        }
        .listStyle(.plain)
        .navigationTitle(customChat.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .nativeNavigationBackButtonTitle(customChat.displayTitle)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(.forumTopicsNewTopic, systemImage: "plus") { showsCreateComposer = true }
            }
        }
        // Declared here (not on an ancestor) so it stacks directly on top of this screen - see
        // the same note in ChatInfoDetailViews.swift's ChatInfoMembersView.
        .navigationDestination(item: $pushedTopic) { topic in
            ChatView(
                customChat: customChat,
                messageTopic: .messageTopicForum(MessageTopicForum(forumTopicId: topic.info.forumTopicId)),
            )
        }
        .sheet(isPresented: $showsCreateComposer) {
            TelegramForumTopicComposerView(service: service, existingTopic: nil) { draft in
                _ = try await TelegramForumTopicSending.create(
                    service: service,
                    chatId: customChat.chat.id,
                    draft: draft,
                )
                await reload(force: true)
            } iconPreview: { icon in
                TelegramStickerView(sticker: icon, service: service, maxSide: 44, playsAnimation: false)
            }
        }
        .sheet(isPresented: editComposerIsPresented) {
            if let topicInfo = editedTopic {
                TelegramForumTopicComposerView(service: service, existingTopic: topicInfo) { draft in
                    try await TelegramForumTopicSending.edit(
                        service: service,
                        chatId: customChat.chat.id,
                        forumTopicId: topicInfo.forumTopicId,
                        draft: draft,
                    )
                    await reload(force: true)
                } iconPreview: { icon in
                    TelegramStickerView(sticker: icon, service: service, maxSide: 44, playsAnimation: false)
                }
            }
        }
        .alert(Text(.forumTopicsDeleteTitle), isPresented: deletionAlertIsPresented, presenting: topicPendingDeletion) { topic in
            Button(.forumTopicsDelete, role: .destructive) { delete(topic) }
            Button(.commonCancel, role: .cancel) {}
        } message: { topic in
            Text(.forumTopicsDeleteMessage(topic.info.name))
        }
        .alert(Text(.forumTopicsErrorTitle), isPresented: errorIsPresented) {
            Button(.commonOK) {}
        } message: {
            Text(actionErrorMessage ?? "")
        }
        // A VoiceOver action can't open a menu, so it offers the same durations in an alert, like
        // the chat list.
        .alert(
            Text(mutePresetTopic.map { .chatListMuteTitle($0.info.name) } ?? .chatListMuteChatTitle),
            isPresented: mutePresetIsPresented,
        ) {
            Button(.commonCancel, role: .cancel) { mutePresetTopic = nil }
            ForEach(TelegramMutePreset.allCases) { preset in
                Button(preset.title) {
                    if let topic = mutePresetTopic {
                        setMuteDuration(topic, preset.duration)
                    }
                    mutePresetTopic = nil
                }
            }
            Button(.muteMenuMuteUntil) {
                muteUntilTopic = mutePresetTopic
                mutePresetTopic = nil
            }
        }
        .sheet(isPresented: muteUntilIsPresented) {
            if let topic = muteUntilTopic {
                TelegramMuteUntilView { setMuteDuration(topic, $0) }
            }
        }
        .sheet(isPresented: soundSheetIsPresented) {
            if let topic = soundSheetTopic {
                NavigationStack {
                    List {
                        TelegramChatSoundRow(
                            service: service,
                            chatId: customChat.chat.id,
                            forumTopicId: topic.info.forumTopicId,
                            settings: topic.notificationSettings,
                        )
                    }
                    .navigationTitle(Text(.forumTopicsSound))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(.commonDone) { soundSheetTopic = nil }
                        }
                    }
                }
                .onDisappear { Task { await reload(force: true) } }
            }
        }
        .task { await reload() }
        .refreshable { await reload(force: true) }
        .onReceive(forumTopicUpdates) {
            Task { await reload(force: true) }
        }
    }

    // MARK: Private

    private static let pageSize = 100

    @State private var topics = [ForumTopic]()
    @State private var isLoading = false
    @State private var hasMore = true
    @State private var errorMessage: String?
    @State private var pushedTopic: ForumTopic?
    @State private var nextOffsetDate = 0
    @State private var nextOffsetForumTopicId = 0
    @State private var nextOffsetMessageId: Int64 = 0
    @State private var loadGeneration: UInt64 = 0
    @State private var showsCreateComposer = false
    @State private var editedTopic: ForumTopicInfo?
    @State private var topicPendingDeletion: ForumTopic?
    @State private var mutePresetTopic: ForumTopic?
    @State private var muteUntilTopic: ForumTopic?
    @State private var soundSheetTopic: ForumTopic?
    @State private var actionErrorMessage: String?

    private var muteUntilIsPresented: Binding<Bool> {
        Binding(
            get: { muteUntilTopic != nil },
            set: { isPresented in
                if !isPresented {
                    muteUntilTopic = nil
                }
            },
        )
    }

    private var mutePresetIsPresented: Binding<Bool> {
        Binding(
            get: { mutePresetTopic != nil },
            set: {
                isPresented in if !isPresented {
                    mutePresetTopic = nil
                }
            },
        )
    }

    private var soundSheetIsPresented: Binding<Bool> {
        Binding(
            get: { soundSheetTopic != nil },
            set: {
                isPresented in if !isPresented {
                    soundSheetTopic = nil
                }
            },
        )
    }

    private var editComposerIsPresented: Binding<Bool> {
        Binding(
            get: { editedTopic != nil },
            set: {
                isPresented in if !isPresented {
                    editedTopic = nil
                }
            },
        )
    }

    private var deletionAlertIsPresented: Binding<Bool> {
        Binding(
            get: { topicPendingDeletion != nil },
            set: {
                isPresented in if !isPresented {
                    topicPendingDeletion = nil
                }
            },
        )
    }

    private var errorIsPresented: Binding<Bool> {
        Binding(
            get: { actionErrorMessage != nil },
            set: {
                isPresented in if !isPresented {
                    actionErrorMessage = nil
                }
            },
        )
    }

    private var forumTopicUpdates: AnyPublisher<Void, Never> {
        let chatId = customChat.chat.id
        let metadataUpdates = service.updatePublisher
            .compactMap { update in
                switch update {
                case .updateForumTopic(let value) where value.chatId == chatId:
                    ()
                case .updateForumTopicInfo(let value) where value.info.chatId == chatId:
                    ()
                default:
                    nil
                }
            }

        // `updateForumTopic` doesn't carry the topic's last message, total unread count, or order.
        // Those change through the per-chat message stream, so metadata updates alone can't keep
        // the list current.
        let messageUpdates = service.messagePublisher(chatId: chatId)
            .dropFirst()
            .map { _ in () }

        return Publishers.Merge(metadataUpdates, messageUpdates)
            // One server-side change can produce several update variants. Refresh once after the
            // burst so order, last message, unread count, and metadata stay coherent.
                .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
                .eraseToAnyPublisher()
    }

    private func topicRow(_ topic: ForumTopic) -> some View {
        HStack(spacing: 12) {
            topicIcon(topic)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if topic.info.isClosed {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }

                    Text(topic.info.name)
                        .font(.headline)
                        .fontWeight(topic.unreadCount > 0 ? .semibold : .regular)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    if let lastMessage = topic.lastMessage {
                        Text(telegramChatListTimestamp(lastMessage.date))
                            .font(.caption)
                            .foregroundStyle(topic.unreadCount > 0
                                ? Color
                                    .accentColor
                                : Color(uiColor: .secondaryLabel))
                    }
                }

                HStack(spacing: 7) {
                    if let lastMessage = topic.lastMessage {
                        Text(telegramChatListMessageDescription(lastMessage))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    if isMuted(topic) {
                        Image(systemName: "speaker.slash.fill")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    if topic.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    if topic.unreadCount > 0 {
                        Text("\(topic.unreadCount)")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .frame(minWidth: 24, minHeight: 22)
                            .background(.tint, in: Capsule())
                    }
                }
            }
        }
        .lineLimit(1)
        .padding(.vertical, 4)
    }

    private func topicIcon(_ topic: ForumTopic) -> some View {
        Circle()
            .fill(Color(topicIconRGB: topic.info.icon.color))
            .overlay {
                Text(String(topic.info.name.first ?? "#"))
                    .font(.headline)
                    .foregroundStyle(.white)
            }
    }

    private func togglePinned(_ topic: ForumTopic) {
        Task {
            do {
                _ = try await service.toggleForumTopicIsPinned(
                    chatId: customChat.chat.id,
                    forumTopicId: topic.info.forumTopicId,
                    isPinned: !topic.isPinned,
                )
                await reload(force: true)
            } catch {
                actionErrorMessage = telegramErrorDescription(error)
            }
        }
    }

    private func toggleClosed(_ topic: ForumTopic) {
        Task {
            do {
                _ = try await service.toggleForumTopicIsClosed(
                    chatId: customChat.chat.id,
                    forumTopicId: topic.info.forumTopicId,
                    isClosed: !topic.info.isClosed,
                )
                await reload(force: true)
            } catch {
                actionErrorMessage = telegramErrorDescription(error)
            }
        }
    }

    private func isMuted(_ topic: ForumTopic) -> Bool {
        TelegramForumTopicSending.isMuted(topic, chatIsMuted: customChat.isMuted)
    }

    /// Telegram-iOS's topic mute menu. "Customise" is left out: the topic's Sound action is
    /// its notification settings here.
    private func muteMenu(for topic: ForumTopic) -> some View {
        Menu {
            TelegramMuteMenuContent(
                onSelect: { setMuteDuration(topic, $0) },
                onMuteUntil: { muteUntilTopic = topic },
                isSoundEnabled: telegramIsNotificationSoundEnabled(topic.notificationSettings),
                onSetSoundEnabled: { setSoundEnabled(topic, $0) },
            )
        } label: {
            Label {
                Text(.forumTopicsMute)
            } icon: {
                Image(systemName: "speaker.slash")
            }
        }
    }

    private func setSoundEnabled(_ topic: ForumTopic, _ isEnabled: Bool) {
        Task {
            await TelegramForumTopicSending.setSoundId(
                service: service,
                chatId: customChat.chat.id,
                forumTopicId: topic.info.forumTopicId,
                soundId: 0,
                useDefault: isEnabled,
                current: topic.notificationSettings,
            )
            await reload(force: true)
        }
    }

    private func muteOrShowOptions(_ topic: ForumTopic) {
        if isMuted(topic) {
            setMuteDuration(topic, 0)
        } else {
            mutePresetTopic = topic
        }
    }

    private func setMuteDuration(_ topic: ForumTopic, _ duration: Int) {
        Task {
            await TelegramForumTopicSending.setMuteDuration(
                service: service,
                chatId: customChat.chat.id,
                forumTopicId: topic.info.forumTopicId,
                duration: duration,
                current: topic.notificationSettings,
            )
            await reload(force: true)
        }
    }

    private func delete(_ topic: ForumTopic) {
        Task {
            do {
                _ = try await service.deleteForumTopic(
                    chatId: customChat.chat.id,
                    forumTopicId: topic.info.forumTopicId,
                )
                await reload(force: true)
            } catch {
                actionErrorMessage = telegramErrorDescription(error)
            }
        }
    }

    private func accessibilityDescription(for topic: ForumTopic) -> String {
        var parts = [topic.info.name]
        if topic.info.isClosed {
            parts.append(String(localized: .forumTopicsClosed))
        }
        if topic.isPinned {
            parts.append(String(localized: .forumTopicsPinned))
        }
        if isMuted(topic) {
            parts.append(String(localized: .forumTopicsMuted))
        }
        if topic.unreadCount > 0 {
            parts.append(String(localized: .forumTopicsUnreadCount(String(topic.unreadCount), unread: topic.unreadCount)))
        }
        if let lastMessage = topic.lastMessage {
            parts.append(telegramChatListMessageDescription(lastMessage))
        }
        return parts.joined(separator: ", ")
    }

    private func reload(force: Bool = false) async {
        guard force || topics.isEmpty else { return }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let result = try await service.getForumTopics(
                chatId: customChat.chat.id,
                limit: Self.pageSize,
                offsetDate: 0,
                offsetForumTopicId: 0,
                offsetMessageId: 0,
                query: nil,
            )
            guard generation == loadGeneration else { return }
            topics = result.topics
            nextOffsetDate = result.nextOffsetDate
            nextOffsetForumTopicId = result.nextOffsetForumTopicId
            nextOffsetMessageId = result.nextOffsetMessageId
            hasMore = result.topics.count >= Self.pageSize
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return }
            errorMessage = telegramErrorDescription(error)
        }
    }

    private func loadNextPage() {
        guard !isLoading, hasMore else { return }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true

        Task {
            defer { isLoading = false }
            do {
                let result = try await service.getForumTopics(
                    chatId: customChat.chat.id,
                    limit: Self.pageSize,
                    offsetDate: nextOffsetDate,
                    offsetForumTopicId: nextOffsetForumTopicId,
                    offsetMessageId: nextOffsetMessageId,
                    query: nil,
                )
                guard generation == loadGeneration else { return }
                topics.append(contentsOf: result.topics)
                nextOffsetDate = result.nextOffsetDate
                nextOffsetForumTopicId = result.nextOffsetForumTopicId
                nextOffsetMessageId = result.nextOffsetMessageId
                hasMore = result.topics.count >= Self.pageSize
            } catch {
                guard generation == loadGeneration else { return }
                hasMore = false
            }
        }
    }
}
