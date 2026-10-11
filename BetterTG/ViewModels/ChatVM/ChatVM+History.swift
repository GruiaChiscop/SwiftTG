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
        let maximumRequestCount = initialWindowTarget == nil
            ? 1
            : (unreadBoundaryMessageId == nil ? 2 : Self.maximumUnreadCatchUpRequestCount)

        for requestIndex in 0..<maximumRequestCount {
            let limit: Int =
                if loadsAroundInitialMessage {
                    31
                } else if let initialWindowTarget, collectedIds.count < initialWindowTarget {
                    max(1, initialWindowTarget - collectedIds.count + (nextFromMessageId == 0 ? 0 : 1))
                } else {
                    // Past the bounded window and still catching up to `unreadBoundaryMessageId`: a
                    // flat page size, not the window-remainder formula above (which would otherwise go
                    // negative here and clamp to 1, turning the catch-up into one message per request).
                    50
                }
            let offset = loadsAroundInitialMessage ? -15 : 0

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

            let reachedWindowTarget = initialWindowTarget.map { collectedIds.count >= $0 } ?? true
            let reachedUnreadBoundary = unreadBoundaryMessageId.map { boundary in
                collectedMessages.contains { $0.id <= boundary }
            } ?? true
            guard requestIndex + 1 < maximumRequestCount,
                  !(reachedWindowTarget && reachedUnreadBoundary),
                  let boundaryMessage = page.last(where: { $0.id != nextFromMessageId })
            else { break }
            nextFromMessageId = boundaryMessage.id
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
