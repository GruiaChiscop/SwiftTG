// LastOrDraftMessageView.swift

import SwiftUI
import TDLibKit

// MARK: - LastOrDraftMessageView

struct LastOrDraftMessageView: View {
    @State var customChat: CustomChat
    
    var body: some View {
        ZStack {
            if let draftMessage = customChat.draftMessage {
                DraftMessageView(draftMessage: draftMessage)
            } else if let lastMessage = customChat.lastMessage {
                HStack(spacing: 3) {
                    if customChat.showsLastMessageSender,
                       let senderName = customChat.lastMessageSenderName
                    {
                        Text(.chatListSenderPrefix(senderName))
                            .foregroundStyle(.tint)
                    }

                    if lastMessage.forwardInfo != nil {
                        Image(systemName: "arrowshape.turn.up.right.fill")
                            .accessibilityHidden(true)
                    }
                    
                    LastMesssageView(lastMessage: lastMessage)
                }
            }
        }
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .allowsHitTesting(false)
    }
}

// MARK: - DraftMessageView

private struct DraftMessageView: View {
    let draftMessage: DraftMessage
    
    var body: some View {
        // The draft text keeps its own formatting, so the localised sentence is split around it:
        // "Draft: " stays red and "reply " primary, as before.
        let draft = LocalizedTextSplit(String(localized: .chatListDraft(LocalizedTextSplit.marker)))
        let reply = draftMessage.replyTo == nil
            ? LocalizedTextSplit(LocalizedTextSplit.marker)
            : LocalizedTextSplit(String(localized: .chatListDraftReply(LocalizedTextSplit.marker)))
        HStack(alignment: .bottom, spacing: 0) {
            Text(draft.before)
                .foregroundStyle(.red)

            Text(reply.before)
                .foregroundStyle(.primary)

            if case .draftMessageContentText(let draftMessageContentText) = draftMessage.content {
                Text(getAttributedString(from: draftMessageContentText.text, .gray))
            }

            Text(reply.after)
                .foregroundStyle(.primary)

            Text(draft.after)
                .foregroundStyle(.red)
        }
    }
}

// MARK: - LastMesssageView

private struct LastMesssageView: View {
    // MARK: Internal

    let lastMessage: Message
    
    var body: some View {
        if lastMessage.mediaAlbumId != 0, telegramMessageSupportsVisualAlbum(lastMessage) {
            albumPreview
        } else {
            messagePreview
        }
    }

    // MARK: Private

    @ViewBuilder private var albumPreview: some View {
        switch lastMessage.content {
        case .messagePhoto(let messagePhoto):
            HStack(alignment: .center, spacing: 3) {
                TdImage(photo: messagePhoto.photo, size: .sBox, contentMode: .fit)
                    .frame(width: 20, height: 20)

                if messagePhoto.caption.text.isEmpty {
                    Text(.chatListPreviewAlbum)
                } else {
                    Text(getAttributedString(from: messagePhoto.caption, .gray))
                }
            }
        case .messageVideo(let messageVideo):
            HStack(alignment: .center, spacing: 3) {
                TdVideoThumbnail(messageVideo: messageVideo, contentMode: .fit)
                    .frame(width: 20, height: 20)

                if messageVideo.caption.text.isEmpty {
                    Text(.chatListPreviewAlbum)
                } else {
                    Text(getAttributedString(from: messageVideo.caption, .gray))
                }
            }
        default:
            Text(telegramChatListMessageDescription(lastMessage))
        }
    }

    @ViewBuilder private var messagePreview: some View {
        switch lastMessage.content {
        case .messagePhoto(let messagePhoto):
            HStack(alignment: .center, spacing: 3) {
                TdImage(photo: messagePhoto.photo, size: .sBox, contentMode: .fit)
                    .frame(width: 20, height: 20)
                    
                if messagePhoto.caption.text.isEmpty {
                    Text(.chatListPreviewPhoto)
                } else {
                    Text(getAttributedString(from: messagePhoto.caption, .gray))
                }
            }
        case .messageVideo(let messageVideo):
            HStack(alignment: .center, spacing: 3) {
                TdVideoThumbnail(messageVideo: messageVideo, contentMode: .fit)
                    .frame(width: 20, height: 20)

                if messageVideo.caption.text.isEmpty {
                    Text(.chatListPreviewVideo)
                } else {
                    Text(getAttributedString(from: messageVideo.caption, .gray))
                }
            }
        case .messageVideoNote:
            Label(.chatListPreviewVideoMessage, systemImage: "video.circle")
        case .messageVoiceNote(let messageVoiceNote):
            if messageVoiceNote.caption.text.isEmpty {
                Text(.chatListPreviewVoice)
                    .foregroundStyle(.primary)
            } else {
                // Split around the caption so it keeps its own formatting.
                let voice = LocalizedTextSplit(String(localized: .chatListPreviewVoiceCaption(LocalizedTextSplit.marker)))
                HStack(alignment: .bottom, spacing: 0) {
                    Text(voice.before)
                        .foregroundStyle(.primary)

                    Text(getAttributedString(from: messageVoiceNote.caption, .gray))

                    Text(voice.after)
                        .foregroundStyle(.primary)
                }
            }
        case .messageAudio(let messageAudio):
            Text(telegramAudioDescription(messageAudio))
        case .messageDocument(let messageDocument):
            if messageDocument.caption.text.isEmpty {
                Text(.chatListPreviewFile(messageDocument.document.fileName))
            } else {
                Text(getAttributedString(from: messageDocument.caption, .gray))
            }
        case .messageText(let messageText):
            Text(getAttributedString(from: messageText.text, .gray))
        case .messagePoll(let messagePoll):
            Text(messagePoll.poll.type.isQuiz
                ? .chatListPreviewQuiz(messagePoll.poll.question.text)
                : .chatListPreviewPoll(messagePoll.poll.question.text))
        default:
            Text(telegramMessageContentDescription(lastMessage))
        }
    }
}
