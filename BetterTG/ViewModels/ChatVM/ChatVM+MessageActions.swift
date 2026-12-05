// ChatVM+MessageActions.swift

import SwiftUI
@preconcurrency import TDLibKit

extension ChatVM {
    func deleteMessage(id: Int64, deleteForBoth: Bool) {
        guard let customMessage = messages.first(where: { $0.message.id == id }) else { return }
        let messageIds = customMessage.album.isEmpty ? [id] : customMessage.album.map(\.id)
        performMessageAction(failureMessage: { .chatMessageDeleteFailed($0) }) {
            try await TelegramMessageActions.delete(
                service: self.service,
                chatId: self.customChat.chat.id,
                messageIds: messageIds,
                forEveryone: deleteForBoth,
            )
        }
    }

    func reply(to message: CustomMessage?) {
        withAnimation { replyMessage = message }
    }

    func edit(_ message: CustomMessage?) {
        if message != nil {
            displayedImages.removeAll()
            composer.discardDisplayedDocuments()
        }
        setEditMessageText(from: message?.message)
        withAnimation { editCustomMessage = message }
    }

    func togglePinnedMessage(_ message: Message) {
        let isPinned = message.isPinned
        performMessageAction(failureMessage: { isPinned ? .chatMessageUnpinFailed($0) : .chatMessagePinFailed($0) }) {
            try await TelegramMessageActions.togglePinned(service: self.service, message: message)
        }
    }

    func forward(_ message: CustomMessage) {
        messagePendingForward = message
    }

    @discardableResult func forwardMessage(_ message: CustomMessage, to chat: CustomChat) async -> Bool {
        let messageIds = message.album.isEmpty ? [message.id] : message.album.map(\.id)
        do {
            try await TelegramMessageActions.forward(
                service: service,
                messageIds: messageIds,
                fromChatId: customChat.chat.id,
                toChatId: chat.chat.id,
            )
            return true
        } catch {
            return false
        }
    }

    /// Forwards to every chat concurrently rather than one at a time, so picking several
    /// destinations doesn't make the last one wait on all the earlier round trips. Passes plain
    /// ids into each child task rather than `self.forwardMessage(_:to:)` directly - `TaskGroup.
    /// addTask` requires a `@Sendable` closure, and neither `ChatVM` nor `CustomChat`/`CustomMessage`
    /// are (they're `@MainActor`-only types), but the ids they wrap are.
    @discardableResult func forwardMessage(_ message: CustomMessage, to chats: [CustomChat]) async -> Bool {
        let messageIds = message.album.isEmpty ? [message.id] : message.album.map(\.id)
        let fromChatId = customChat.chat.id
        let toChatIds = chats.map(\.chat.id)
        let succeededCount = await withTaskGroup(of: Bool.self) { group in
            for toChatId in toChatIds {
                group.addTask { [service] in
                    await (try? TelegramMessageActions.forward(
                        service: service,
                        messageIds: messageIds,
                        fromChatId: fromChatId,
                        toChatId: toChatId,
                    )) != nil
                }
            }
            var count = 0
            for await succeeded in group where succeeded {
                count += 1
            }
            return count
        }
        if succeededCount < chats.count {
            await main {
                self.navigationError = succeededCount == 0
                    ? String(localized: .chatForwardFailed)
                    : String(localized: .chatForwardPartiallyFailed)
            }
        }
        return succeededCount == chats.count
    }

    @MainActor func toggleTranslation(_ customMessage: CustomMessage) {
        if customMessage.showsTranslation {
            withAnimation { customMessage.showsTranslation = false }
            return
        }
        ensureMessageTranslated(customMessage)
    }

    func toggleReaction(_ reaction: ReactionType, on message: Message) {
        performMessageAction(failureMessage: { .chatReactionUpdateFailed($0) }) {
            try await TelegramMessageActions.toggleReaction(
                service: self.service,
                message: message,
                reaction: reaction,
            )
        }
    }

    func performMessageAction(
        failureMessage: @escaping @Sendable (String) -> LocalizedStringResource,
        _ action: @escaping @Sendable () async throws -> Void,
    ) {
        messageActionError = nil
        Task.background {
            do {
                try await action()
            } catch {
                guard !Task.isCancelled else { return }
                await main {
                    self.messageActionError = String(localized: failureMessage(telegramErrorDescription(error)))
                }
            }
        }
    }
}
