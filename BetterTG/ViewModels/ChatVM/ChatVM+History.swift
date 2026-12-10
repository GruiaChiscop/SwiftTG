// ChatVM+History.swift

@preconcurrency import TDLibKit

extension ChatVM {
    func loadInitialMessages() {
        guard conversationPreparationTask == nil else { return }

        let chatId = customChat.chat.id
        let service = service
        chatScrollTrace("loadInitialMessages: awaiting openChat")
        conversationPreparationTask = Task { @MainActor [weak self] in
            // With `forceRead: false`, TDLib only advances the read state for an open chat. Await
            // this before exposing loaded rows to the collection view so the first visible batch
            // cannot race the earlier fire-and-forget `openChat` call.
            _ = try? await service.openChat(chatId: chatId)
            chatScrollTrace("loadInitialMessages: openChat returned")
            guard let self, !Task.isCancelled else { return }

            if case .messageTopicForum(let forum) = messageTopic,
               let topic = try? await service.getForumTopic(
                   chatId: chatId,
                   forumTopicId: forum.forumTopicId,
               )
            {
                initialUnreadCount = topic.unreadCount
                initialLastReadInboxMessageId = topic.lastReadInboxMessageId
                conversationUnreadCount = topic.unreadCount
            } else if case .messageTopicThread(let thread) = messageTopic,
                      let info = try? await service.getMessageThread(
                          chatId: chatId,
                          messageId: thread.messageThreadId,
                      )
            {
                initialUnreadCount = info.unreadMessageCount
                conversationUnreadCount = info.unreadMessageCount
            }
            latestKnownMessageId = customChat.chat.lastMessage?.id ?? 0
            // Catching up page by page to a deep unread boundary took 1-3s when TDLib had to fetch
            // each page from the server. One request around the last read message opens there
            // directly; newer pages load as the reader scrolls down.
            opensAtUnreadBoundary = messageTopic == nil && initialMessageId == nil
                && initialUnreadCount >= Self.initialHistoryWindowSize
                && initialLastReadInboxMessageId > 0
            conversationPrepared = true
            conversationPreparationTask = nil
            if let latestMessageSnapshot {
                handle(latestMessageSnapshot)
            }
            chatScrollTrace("loadInitialMessages: conversation prepared, loading messages")
            loadMessages()
        }
    }

    func loadMessages() {
        guard loadingMessagesTask == nil, !hasReachedBeginningOfHistory else { return }
        if opensAtUnreadBoundary, !hasLoadedInitialHistory {
            loadAroundUnreadBoundary()
            return
        }
        chatScrollTrace("loadMessages: fetching history page")
        let fromMessageId = hasLoadedInitialHistory ? (messages.first?.id ?? 0) : (initialMessageId ?? 0)
        let loadsAroundInitialMessage = initialMessageId != nil && !hasLoadedInitialHistory
        let initialWindowTarget =
            !hasLoadedInitialHistory && initialMessageId == nil
                ? Self.initialHistoryWindowSize
                : nil
        // The bounded initial window keeps a normal open fast, but a chat can have far more unread
        // messages than it covers - without this, `ChatView.initialUnreadMessageId` falls back to
        // "the oldest message this window happened to load" instead of the true first-unread one,
        // so the "N unread" divider shows the right count at the wrong position: close enough to
        // "now" that reading from it reaches the real end after only a handful of messages, well
        // short of N. Paging back past the real boundary up front keeps the divider's position and
        // label consistent. `messageTopic` chats zero out these fields in `init`, so this is a
        // no-op for forum topics/comment threads, which resolve their own boundary separately.
        let unreadBoundaryMessageId: Int64? =
            initialWindowTarget != nil && initialUnreadCount > 0 && initialLastReadInboxMessageId > 0
                ? initialLastReadInboxMessageId
                : nil
        loadingMessagesGeneration += 1
        let generation = loadingMessagesGeneration
        loadingMessagesTask = Task.background {
            await self._loadMessages(
                fromMessageId: fromMessageId,
                generation: generation,
                loadsAroundInitialMessage: loadsAroundInitialMessage,
                initialWindowTarget: initialWindowTarget,
                unreadBoundaryMessageId: unreadBoundaryMessageId,
            )
        }
    }

    func _loadMessages(
        fromMessageId: Int64,
        generation: Int,
        loadsAroundInitialMessage: Bool,
        initialWindowTarget: Int?,
        unreadBoundaryMessageId: Int64? = nil,
    ) async {
        var collectedMessages = [Message]()
        var collectedIds = Set<Int64>()
        var nextFromMessageId = fromMessageId
        var reachedBeginning = false
        // A real boundary to catch up to gets more pages than the plain bounded-window case, but
        // still a hard cap - an account that ignored a chat for months shouldn't eagerly pull its
        // entire backlog into memory on open.
        // Opening around a message (from a notification or a link): TDLib often answers with only
        // what it has stored, which for an account that ran in the background is a few messages,
        // so older pages are fetched until the window is full, as `jumpToLatestMessages` does.
        let aroundMessageWindow = 31
        let maximumRequestCount = if loadsAroundInitialMessage {
            3
        } else if initialWindowTarget == nil {
            1
        } else {
            unreadBoundaryMessageId == nil ? 2 : Self.maximumUnreadCatchUpRequestCount
        }

        for requestIndex in 0..<maximumRequestCount {
            let limit: Int =
                if loadsAroundInitialMessage {
                    requestIndex == 0
                        ? aroundMessageWindow
                        : max(1, aroundMessageWindow - collectedIds.count + 1)
                } else if let initialWindowTarget, collectedIds.count < initialWindowTarget {
                    max(1, initialWindowTarget - collectedIds.count + (nextFromMessageId == 0 ? 0 : 1))
                } else {
                    // Past the bounded window and still catching up to `unreadBoundaryMessageId`: a
                    // flat page size, not the window-remainder formula above (which would otherwise go
                    // negative here and clamp to 1, turning the catch-up into one message per request).
                    50
                }
            let offset = loadsAroundInitialMessage && requestIndex == 0 ? -15 : 0

            chatScrollTrace("_loadMessages: requesting page \(requestIndex + 1)/\(maximumRequestCount) " +
                "fromMessageId=\(nextFromMessageId) limit=\(limit)")
            guard let history = try? await fetchHistoryPage(
                fromMessageId: nextFromMessageId,
                limit: limit,
                offset: offset,
            ), let page = history.messages else {
                chatScrollTrace("_loadMessages: page \(requestIndex + 1) fetch failed or empty")
                break
            }
            chatScrollTrace("_loadMessages: page \(requestIndex + 1) returned \(page.count) messages")

            if page.isEmpty {
                reachedBeginning = true
                break
            }

            for message in page where collectedIds.insert(message.id).inserted {
                collectedMessages.append(message)
            }

            let windowTarget = loadsAroundInitialMessage ? aroundMessageWindow : initialWindowTarget
            let reachedWindowTarget = windowTarget.map { collectedIds.count >= $0 } ?? true
            let reachedUnreadBoundary = unreadBoundaryMessageId.map { boundary in
                collectedMessages.contains { $0.id <= boundary }
            } ?? true
            guard requestIndex + 1 < maximumRequestCount,
                  !(reachedWindowTarget && reachedUnreadBoundary),
                  let boundaryMessageId = loadsAroundInitialMessage
                  ? collectedIds.min()
                  : page.last(where: { $0.id != nextFromMessageId })?.id,
                  boundaryMessageId != nextFromMessageId
            else { break }
            nextFromMessageId = boundaryMessageId
        }

        let newestLoadedMessageId = collectedMessages.map(\.id).max()
        let loadedIds = collectedIds
        let didReachBeginning = reachedBeginning
        await main {
            self.loadedMessageIds.formUnion(loadedIds)
            if !self.hasLoadedInitialHistory {
                self.hasLoadedInitialHistory = true
                chatScrollTrace("_loadMessages: hasLoadedInitialHistory=true, \(loadedIds.count) ids loaded")
                // Scoped histories must use their own latest message, never the parent chat's.
                if self.initialReadThroughMessageId == nil {
                    self.initialReadThroughMessageId = newestLoadedMessageId
                }
            }
            if didReachBeginning {
                self.hasReachedBeginningOfHistory = true
            }
        }
        if !collectedMessages.isEmpty || !initialMessagesLoaded {
            service.mergeMessageHistory(chatId: customChat.chat.id, messages: collectedMessages)
        }
        await main {
            guard self.loadingMessagesGeneration == generation else { return }
            self.loadingMessagesTask = nil
        }
    }

    /// Loads one window around the last read message: read context above the unread divider,
    /// unread messages below it. Falls back to the newest-first load if TDLib returns nothing.
    private func loadAroundUnreadBoundary() {
        loadingMessagesGeneration += 1
        let generation = loadingMessagesGeneration
        let chatId = customChat.chat.id
        let boundaryMessageId = initialLastReadInboxMessageId
        chatScrollTrace("loadMessages: opening at unread boundary \(boundaryMessageId)")
        loadingMessagesTask = Task.background {
            let page = (try? await self.service.getChatHistory(
                chatId: chatId,
                fromMessageId: boundaryMessageId,
                limit: Self.initialHistoryWindowSize,
                offset: -Self.unreadBoundaryNewerMessageCount,
                onlyLocal: false,
            ))?.messages ?? []
            let pageIds = page.map(\.id)
            let newestId = pageIds.max()
            let loaded = await main { () -> Bool in
                chatScrollTrace("_loadMessages: unread boundary window returned \(pageIds.count) messages")
                guard self.loadingMessagesGeneration == generation else { return false }
                guard let newestId else {
                    self.opensAtUnreadBoundary = false
                    self.loadingMessagesTask = nil
                    return false
                }
                self.loadedMessageIds.formUnion(pageIds)
                self.hasLoadedInitialHistory = true
                self.hasReachedEndOfHistory = newestId >= self.latestKnownMessageId
                // Opening marks the whole entry unread range read, not just this window.
                self.initialReadThroughMessageId = max(newestId, self.latestKnownMessageId)
                chatScrollTrace("_loadMessages: hasLoadedInitialHistory=true, \(pageIds.count) ids loaded, " +
                    "reachedEnd=\(self.hasReachedEndOfHistory)")
                return true
            }
            guard loaded else {
                await main {
                    if self.loadingMessagesGeneration == generation, !self.opensAtUnreadBoundary {
                        self.loadMessages()
                    }
                }
                return
            }
            self.service.mergeMessageHistory(chatId: chatId, messages: page)
            await main {
                guard self.loadingMessagesGeneration == generation else { return }
                self.loadingMessagesTask = nil
            }
        }
    }

    /// Pages in history newer than the loaded window while it stops short of the newest message.
    func loadNewerMessages() {
        guard !hasReachedEndOfHistory, hasLoadedInitialHistory, loadingNewerMessagesTask == nil,
              let newestLoadedId = loadedMessageIds.max()
        else { return }
        let chatId = customChat.chat.id
        chatScrollTrace("loadNewerMessages: fetching after \(newestLoadedId)")
        loadingNewerMessagesTask = Task.background {
            guard let history = try? await self.service.getChatHistory(
                chatId: chatId,
                fromMessageId: newestLoadedId,
                limit: Self.newerHistoryPageSize,
                offset: -(Self.newerHistoryPageSize - 1),
                onlyLocal: false,
            ) else {
                await main {
                    chatScrollTrace("loadNewerMessages: fetch failed")
                    self.loadingNewerMessagesTask = nil
                }
                return
            }
            let newer = (history.messages ?? []).filter { $0.id > newestLoadedId }
            let newerIds = newer.map(\.id)
            await main {
                chatScrollTrace("loadNewerMessages: returned \(newerIds.count) newer messages")
                self.loadedMessageIds.formUnion(newerIds)
                let newestFetched = newerIds.max() ?? 0
                if newerIds.isEmpty || newestFetched >= self.latestKnownMessageId {
                    self.hasReachedEndOfHistory = true
                }
            }
            self.service.mergeMessageHistory(chatId: chatId, messages: newer)
            await main { self.loadingNewerMessagesTask = nil }
        }
    }

    /// Replaces a window that stops short of the end with the newest messages and scrolls there,
    /// like Telegram's jump-to-bottom from deep history. `extraIds` keeps a just-sent message.
    func jumpToLatestMessages(including extraIds: Set<Int64> = []) {
        loadingMessagesTask?.cancel()
        loadingNewerMessagesTask?.cancel()
        loadingNewerMessagesTask = nil
        loadingMessagesGeneration += 1
        let generation = loadingMessagesGeneration
        let chatId = customChat.chat.id
        chatScrollTrace("jumpToLatestMessages: reloading the newest window")
        let windowSize = Self.initialHistoryWindowSize
        loadingMessagesTask = Task.background {
            // TDLib often answers the first request from 0 with only the last message (all it has
            // cached), so keep paging back from the oldest one collected until the window is full,
            // as the regular opening does.
            var page = [Message]()
            var collectedIds = Set<Int64>()
            var fromMessageId: Int64 = 0
            for _ in 0..<3 {
                let remaining = windowSize - collectedIds.count
                guard remaining > 0, !Task.isCancelled else { break }
                guard let batch = try? await self.service.getChatHistory(
                    chatId: chatId,
                    fromMessageId: fromMessageId,
                    limit: remaining + (fromMessageId == 0 ? 0 : 1),
                    offset: 0,
                    onlyLocal: false,
                ).messages, !batch.isEmpty else { break }
                for message in batch where collectedIds.insert(message.id).inserted {
                    page.append(message)
                }
                guard let oldest = collectedIds.min(), oldest != fromMessageId else { break }
                fromMessageId = oldest
            }
            let pageCount = page.count
            guard !page.isEmpty else {
                await main {
                    chatScrollTrace("jumpToLatestMessages: fetch failed or empty")
                    guard self.loadingMessagesGeneration == generation else { return }
                    self.loadingMessagesTask = nil
                }
                return
            }
            await main { chatScrollTrace("jumpToLatestMessages: loaded \(pageCount) messages") }
            let ids = collectedIds.union(extraIds)
            let applied = await main { () -> Bool in
                guard self.loadingMessagesGeneration == generation else { return false }
                self.loadedMessageIds = ids
                self.hasReachedEndOfHistory = true
                self.hasReachedBeginningOfHistory = false
                if let newestId = ids.max() {
                    self.latestKnownMessageId = max(self.latestKnownMessageId, newestId)
                    self.pendingJumpMessageId = newestId
                }
                return true
            }
            guard applied else { return }
            self.service.mergeMessageHistory(chatId: chatId, messages: page)
            await main {
                guard self.loadingMessagesGeneration == generation else { return }
                self.loadingMessagesTask = nil
            }
        }
    }

    /// Dispatches to whichever TDLib history call matches `messageTopic` - `getChatHistory` for
    /// ordinary chats, `getMessageThreadHistory` for comment threads, `getForumTopicHistory` for
    /// forum topics. All three return `Messages`, so callers need no further branching.
    func fetchHistoryPage(fromMessageId: Int64, limit: Int, offset: Int) async throws -> Messages {
        switch messageTopic {
        case .messageTopicThread(let thread):
            try await service.getMessageThreadHistory(
                chatId: customChat.chat.id,
                fromMessageId: fromMessageId,
                limit: limit,
                messageId: thread.messageThreadId,
                offset: offset,
            )
        case .messageTopicForum(let forum):
            try await service.getForumTopicHistory(
                chatId: customChat.chat.id,
                forumTopicId: forum.forumTopicId,
                fromMessageId: fromMessageId,
                limit: limit,
                offset: offset,
            )
        case .messageTopicDirectMessages, .messageTopicSavedMessages, nil:
            try await service.getChatHistory(
                chatId: customChat.chat.id,
                fromMessageId: fromMessageId,
                limit: limit,
                offset: offset,
                onlyLocal: false,
            )
        }
    }

    /// TDLib excludes a comment thread's own starting message (the channel post's copy in the
    /// discussion group) from `getMessageThreadHistory` - `MessagesManager` only adds a message to
    /// the thread's local history if its thread id differs from its own id, so the root is always
    /// missing from that call and has to be fetched separately, matching Telegram-iOS/Unigram
    /// (both fetch it via a dedicated discussion-message lookup and splice it into the top of the
    /// scrollback themselves).
    func loadThreadRootMessageIfNeeded() {
        guard case .messageTopicThread(let thread) = messageTopic else { return }
        let chatId = customChat.chat.id
        Task.background {
            guard let rootMessage = try? await self.service.getMessage(
                chatId: chatId,
                messageId: thread.messageThreadId,
            ) else { return }
            self.service.mergeMessageHistory(chatId: chatId, messages: [rootMessage])
            await main {
                _ = self.loadedMessageIds.insert(rootMessage.id)
            }
        }
    }

    /// Opening a conversation clears the unread range present on entry. The UI keeps its
    /// separate initial unread snapshot so the header does not disappear as receipts arrive.
    /// The caller gates this on an active, visible, non-preview conversation after positioning.
    func markInitialMessagesRead() {
        guard initialMessagesLoaded, initialMessageId == nil, messageTopic == nil, initialUnreadCount > 0,
              !didMarkInitialMessagesRead, let messageId = initialReadThroughMessageId
        else { return }
        didMarkInitialMessagesRead = true
        let service = service
        let chatId = chatId
        chatScrollTrace("mark initial history read through: \(messageId)")
        // This receipt belongs to the completed opening, so a quick Back must not cancel it or
        // make TDLib ignore it just because closeChat reaches the service first.
        initialReadTask = Task {
            do {
                _ = try await service.viewMessages(
                    chatId: chatId,
                    forceRead: true,
                    messageIds: [messageId],
                    source: .messageSourceChatHistory,
                )
                chatScrollTrace("initial history read receipt accepted: \(messageId)")
            } catch {
                chatScrollTrace("initial history read receipt failed: \(error)")
            }
        }
    }

    @MainActor func viewMessage(id: Int64) {
        pendingViewedMessageIds.insert(id)
        guard viewMessagesTask == nil else { return }

        viewMessagesTask = Task { @MainActor [weak self] in
            // One yield coalesces every row `willDisplay` reports within the current layout pass.
            await Task.yield()
            guard let self else { return }
            viewMessagesTask = nil

            let messageIds = Array(pendingViewedMessageIds)
            pendingViewedMessageIds.removeAll(keepingCapacity: true)
            guard !messageIds.isEmpty else { return }

            // Captured as plain values and sent from a detached task with no reference back to
            // `self`, so this read receipt still reaches TDLib even if the screen - and this
            // `ChatVM` - goes away the instant after: leaving a chat must never silently drop a
            // batch of messages that were already collected for "mark as read".
            let chatId = customChat.chat.id
            let service = service
            Task.background {
                try? await service.viewMessages(
                    chatId: chatId,
                    // The chat is open while this screen exists; don't force messages read after
                    // TDLib considers it closed during a navigation transition.
                    forceRead: false,
                    messageIds: messageIds,
                    source: .messageSourceChatHistory,
                )
            }

            // Best-effort unread-count refresh for the scroll-to-bottom badge - fine to skip if
            // the screen is already gone, unlike the read receipt above.
            if case .messageTopicForum(let forum) = messageTopic,
               let topic = try? await service.getForumTopic(chatId: chatId, forumTopicId: forum.forumTopicId)
            {
                conversationUnreadCount = topic.unreadCount
            } else if case .messageTopicThread(let thread) = messageTopic,
                      let info = try? await service.getMessageThread(chatId: chatId, messageId: thread.messageThreadId)
            {
                conversationUnreadCount = info.unreadMessageCount
            }
        }
    }
}
