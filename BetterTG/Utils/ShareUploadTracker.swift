// ShareUploadTracker.swift

import Combine
import Foundation
import Observation
import TDLibKit
import UIKit

// MARK: - ShareUploadTracker

/// Follows what the share extension handed over until TDLib has really sent it - `sendMessage`
/// returns as soon as the message is queued, long before a photo or video has uploaded. Drives
/// `ShareUploadBar`, and announces the result to VoiceOver only once it's known.
@MainActor @Observable final class ShareUploadTracker {
    // MARK: Internal

    static let shared = ShareUploadTracker()

    /// Uploads still in flight, for the bar. Text-only messages go too fast to be worth showing.
    var isUploading: Bool {
        items.contains { $0.state == .pending && $0.fileId != nil }
    }

    /// Bytes uploaded over bytes to upload, across every pending file.
    var fraction: Double {
        let files = items.filter { $0.fileId != nil }
        let total = files.reduce(Int64(0)) { $0 + $1.totalSize }
        guard total > 0 else { return 0 }
        let uploaded = files.reduce(Int64(0)) { $0 + ($1.state == .pending ? $1.uploadedSize : $1.totalSize) }
        return min(1, Double(uploaded) / Double(total))
    }

    /// Call before sending, so a send that completes before `track` still counts.
    func begin(service: any TelegramService, accountId: UUID) {
        // Another share is starting while the last one still uploads: announce them together.
        isTrackingComplete = false
        isCancelled = false
        self.service = service
        self.accountId = accountId
        guard subscription == nil else { return }
        subscription = service.updatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] update in
                self?.handle(update)
            }
    }

    func track(_ messages: [Message]) {
        // Handed over after Cancel, while the share was still being sent: cancel these too.
        guard !isCancelled else {
            delete(messages.map { Key(chatId: $0.chatId, messageId: $0.id) })
            return
        }
        for message in messages {
            var item = Item(chatId: message.chatId, messageId: message.id, fileId: Self.uploadFile(of: message.content)?.id)
            if let file = Self.uploadFile(of: message.content) {
                item.update(with: file)
            }
            if let state = earlyResults.removeValue(forKey: item.key) {
                item.state = state
            }
            items.append(item)
        }
        persist()
    }

    /// Picks up, once per launch and account, what was still uploading when the app was last
    /// closed: TDLib resends unsent messages by itself after a restart, but the bar and the
    /// announcement only knew about them in memory.
    func resumeAfterRelaunch(service: any TelegramService, accountId: UUID) async {
        guard resumedAccountIds.insert(accountId).inserted else { return }
        let entries = Self.storedEntries().filter { $0.accountId == accountId }
        guard !entries.isEmpty else { return }
        begin(service: service, accountId: accountId)
        var messages = [Message]()
        for entry in entries {
            // Gone means TDLib already sent it under its final id, or it was deleted.
            guard let message = try? await service.getMessage(chatId: entry.chatId, messageId: entry.messageId),
                  case .messageSendingStatePending = message.sendingState
            else { continue }
            messages.append(message)
        }
        guard !messages.isEmpty else {
            reset()
            return
        }
        track(messages)
        finishTracking()
    }

    /// A chat that couldn't even be sent to; counted in the final announcement.
    func noteFailure() {
        hadFailures = true
    }

    /// Stops every upload still in flight. Deleting a message TDLib hasn't sent yet cancels it,
    /// upload included. Nothing is announced: the result is what was asked for.
    func cancel() {
        delete(items.filter { $0.state == .pending }.map(\.key))
        isCancelled = !isTrackingComplete
        reset()
    }

    /// Everything for this share has been handed to TDLib; announce once it has all gone.
    func finishTracking() {
        guard !isCancelled else {
            isCancelled = false
            return
        }
        isTrackingComplete = true
        finishIfDone()
    }

    // MARK: Private

    private enum State {
        case pending
        case sent
        case failed
    }

    private struct Key: Hashable {
        let chatId: Int64
        let messageId: Int64
    }

    private struct Item {
        let chatId: Int64
        let messageId: Int64
        let fileId: Int?
        var uploadedSize: Int64 = 0
        var totalSize: Int64 = 0
        var state = State.pending

        var key: Key {
            Key(chatId: chatId, messageId: messageId)
        }

        mutating func update(with file: File) {
            uploadedSize = file.remote.uploadedSize
            totalSize = max(file.size, file.expectedSize)
        }
    }

    private var items = [Item]()
    private var earlyResults = [Key: State]()
    private var hadFailures = false
    private var isTrackingComplete = false
    private var isCancelled = false
    @ObservationIgnored private var service: (any TelegramService)?
    @ObservationIgnored private var accountId: UUID?
    @ObservationIgnored private var resumedAccountIds = Set<UUID>()

    private struct StoredEntry: Codable {
        let accountId: UUID
        let chatId: Int64
        let messageId: Int64
    }

    private static let storageKey = "ShareUploadTracker.pending.v1"

    private static func storedEntries() -> [StoredEntry] {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([StoredEntry].self, from: data)) ?? []
    }

    /// Saves this account's pending messages, keeping other accounts' entries as they are.
    private func persist() {
        guard let accountId else { return }
        let others = Self.storedEntries().filter { $0.accountId != accountId }
        let pending = items.filter { $0.state == .pending }.map {
            StoredEntry(accountId: accountId, chatId: $0.chatId, messageId: $0.messageId)
        }
        let entries = others + pending
        if entries.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.storageKey)
        } else if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
    @ObservationIgnored private var subscription: AnyCancellable?

    private static func uploadFile(of content: MessageContent) -> File? {
        switch content {
        case .messagePhoto(let photo):
            photo.photo.sizes.max { $0.width * $0.height < $1.width * $1.height }?.photo
        case .messageVideo(let video):
            video.video.video
        case .messageDocument(let document):
            document.document.document
        default:
            nil
        }
    }

    private func handle(_ update: Update) {
        switch update {
        case .updateFile(let value):
            for index in items.indices where items[index].fileId == value.file.id {
                items[index].update(with: value.file)
            }
        case .updateMessageSendSucceeded(let value):
            resolve(Key(chatId: value.message.chatId, messageId: value.oldMessageId), as: .sent)
        case .updateMessageSendFailed(let value):
            resolve(Key(chatId: value.message.chatId, messageId: value.oldMessageId), as: .failed)
        default:
            break
        }
    }

    private func resolve(_ key: Key, as state: State) {
        guard let index = items.firstIndex(where: { $0.key == key }) else {
            // Not tracked yet: `sendMessage` hasn't returned it. Only while a share is underway.
            if !isTrackingComplete {
                earlyResults[key] = state
            }
            return
        }
        items[index].state = state
        persist()
        finishIfDone()
    }

    private func finishIfDone() {
        guard isTrackingComplete, !items.contains(where: { $0.state == .pending }) else { return }
        let sent = items.filter { $0.state == .sent }.count
        let failed = items.count - sent
        let message: LocalizedStringResource =
            if sent == 0 {
                .shareSendFailed
            } else if failed > 0 || hadFailures {
                .shareSentToSome
            } else {
                .shareSent
            }
        UIAccessibility.post(notification: .announcement, argument: String(localized: message))
        reset()
    }

    private func reset() {
        items.removeAll()
        persist()
        earlyResults.removeAll()
        hadFailures = false
        isTrackingComplete = false
        subscription = nil
    }

    private func delete(_ keys: [Key]) {
        guard let service, !keys.isEmpty else { return }
        let byChat = Dictionary(grouping: keys, by: \.chatId)
        Task {
            for (chatId, chatKeys) in byChat {
                _ = try? await service.deleteMessages(
                    chatId: chatId,
                    messageIds: chatKeys.map(\.messageId),
                    revoke: true,
                )
            }
        }
    }
}
