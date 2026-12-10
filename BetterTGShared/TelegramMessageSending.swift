// TelegramMessageSending.swift

import Foundation
import TDLibKit

enum TelegramMessageSending {
    // MARK: Internal

    static func replyTo(messageId: Int64?) -> InputMessageReplyTo? {
        guard let messageId else { return nil }
        return .inputMessageReplyToMessage(.init(
            checklistTaskId: 0,
            messageId: messageId,
            pollOptionId: "",
            quote: nil,
        ))
    }

    static func textContent(
        _ text: FormattedText,
        linkPreviewOptions: LinkPreviewOptions? = nil,
    ) -> InputMessageContent {
        .inputMessageText(.init(
            clearDraft: true,
            linkPreviewOptions: linkPreviewOptions,
            text: text,
        ))
    }

    static func documentContent(url: URL, caption: FormattedText) -> InputMessageContent {
        .inputMessageDocument(.init(
            caption: caption,
            document: InputDocument(
                disableContentTypeDetection: true,
                document: .inputFileLocal(.init(path: localFilePath(url))),
                thumbnail: nil,
            ),
        ))
    }

    static func photoContent(
        url: URL,
        caption: FormattedText,
        width: Int,
        height: Int,
    ) -> InputMessageContent {
        .inputMessagePhoto(.init(
            caption: caption,
            hasSpoiler: false,
            photo: InputPhoto(
                addedStickerFileIds: [],
                height: height,
                photo: .inputFileLocal(.init(path: localFilePath(url))),
                thumbnail: nil,
                video: nil,
                width: width,
            ),
            selfDestructType: nil,
            showCaptionAboveMedia: false,
        ))
    }

    static func videoContent(
        url: URL,
        caption: FormattedText,
        duration: Int,
        width: Int,
        height: Int,
        thumbnail: (url: URL, width: Int, height: Int)?,
    ) -> InputMessageContent {
        .inputMessageVideo(.init(
            caption: caption,
            hasSpoiler: false,
            selfDestructType: nil,
            showCaptionAboveMedia: false,
            video: InputVideo(
                addedStickerFileIds: [],
                cover: nil,
                duration: duration,
                height: height,
                startTimestamp: 0,
                supportsStreaming: true,
                thumbnail: thumbnail.map {
                    InputThumbnail(height: $0.height, thumbnail: .inputFileLocal(.init(path: localFilePath($0.url))), width: $0.width)
                },
                video: .inputFileLocal(.init(path: localFilePath(url))),
                width: width,
            ),
        ))
    }

    static func localFilePath(_ url: URL) -> String {
        url.path(percentEncoded: false)
    }

    @discardableResult static func send(
        service: any TelegramService,
        chatId: Int64,
        contents: [InputMessageContent],
        replyTo: InputMessageReplyTo?,
        uploadAction: ChatAction? = nil,
        schedulingState: MessageSchedulingState? = nil,
        disableNotification: Bool = false,
        effectId: TdInt64 = 0,
        topicId: MessageTopic? = nil,
        onAccepted: (@Sendable ([Message]) -> Void)? = nil,
    ) async throws -> [Message] {
        guard !contents.isEmpty else { return [] }
        // A scheduled send has nothing to upload yet from the recipient's perspective, and
        // shouldn't flash a "typing"/"uploading" indicator for a message that isn't being sent now.
        if let uploadAction, schedulingState == nil {
            _ = try? await service.sendChatAction(
                action: uploadAction,
                businessConnectionId: nil,
                chatId: chatId,
                topicId: topicId,
            )
        }
        let options = sendOptions(
            schedulingState: schedulingState,
            disableNotification: disableNotification,
            effectId: effectId,
        )
        var sentMessages = [Message]()
        do {
            for group in albumGroups(contents) {
                if group.count == 1, let content = group.first {
                    let message = try await service.sendMessage(
                        chatId: chatId,
                        inputMessageContent: content,
                        options: options,
                        replyMarkup: nil,
                        replyTo: replyTo,
                        topicId: topicId,
                    )
                    sentMessages.append(message)
                } else {
                    let messages = try await service.sendMessageAlbum(
                        chatId: chatId,
                        inputMessageContents: group,
                        options: options,
                        replyTo: replyTo,
                        topicId: topicId,
                    )
                    sentMessages.append(contentsOf: messages.messages ?? [])
                }
            }
            onAccepted?(sentMessages)
            await cancelChatAction(service: service, chatId: chatId, topicId: topicId)
            return sentMessages
        } catch {
            // The groups sent before the failure are already in the chat and still uploading.
            if !sentMessages.isEmpty {
                onAccepted?(sentMessages)
            }
            await cancelChatAction(service: service, chatId: chatId, topicId: topicId)
            throw error
        }
    }

    /// Telegram-iOS's grouping (`sentShareItems`, `ChatControllerOpenAttachmentMenu`): items are
    /// grouped only when they are all photos/videos, all audio or all documents - TDLib rejects
    /// documents or audio in an album with anything else - and a group holds at most ten.
    /// Otherwise each item goes as its own message.
    static func albumGroups(_ contents: [InputMessageContent]) -> [[InputMessageContent]] {
        let kinds = contents.map(albumKind)
        guard contents.count > 1, let kind = kinds.first ?? nil, kinds.allSatisfy({ $0 == kind }) else {
            return contents.map { [$0] }
        }
        return stride(from: 0, to: contents.count, by: maxAlbumSize).map {
            Array(contents[$0 ..< min($0 + maxAlbumSize, contents.count)])
        }
    }

    static func sendOptions(
        schedulingState: MessageSchedulingState? = nil,
        disableNotification: Bool = false,
        effectId: TdInt64 = 0,
    ) -> MessageSendOptions? {
        guard schedulingState != nil || disableNotification || effectId != 0 else { return nil }
        return MessageSendOptions(
            allowPaidBroadcast: false,
            disableNotification: disableNotification,
            effectId: effectId,
            fromBackground: false,
            onlyPreview: false,
            paidMessageStarCount: 0,
            protectContent: false,
            schedulingState: schedulingState,
            sendingId: 0,
            suggestedPostInfo: nil,
            updateOrderOfInstalledStickerSets: false,
        )
    }

    // MARK: Private

    private enum AlbumKind {
        case media
        case audio
        case document
    }

    private static let maxAlbumSize = 10

    private static func albumKind(_ content: InputMessageContent) -> AlbumKind? {
        switch content {
        case .inputMessagePhoto, .inputMessageVideo:
            .media
        case .inputMessageAudio:
            .audio
        case .inputMessageDocument:
            .document
        default:
            nil
        }
    }

    private static func cancelChatAction(
        service: any TelegramService,
        chatId: Int64,
        topicId: MessageTopic? = nil,
    ) async {
        _ = try? await service.sendChatAction(
            action: .chatActionCancel,
            businessConnectionId: nil,
            chatId: chatId,
            topicId: topicId,
        )
    }
}
