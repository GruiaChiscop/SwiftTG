// MessageContentView.swift

import SwiftUI
import TDLibKit

// MARK: - MessageContentView

struct MessageContentView: View {
    let customMessage: CustomMessage
    let audioPlaylist: [TelegramAudioPlaylistItem]
    let service: any TelegramService
    let onMediaTap: (Message?) -> Void
    var onContactTap: () -> Void = {}
    var onLocationTap: () -> Void = {}
    var onVoiceNoteToggle: () -> Void = {}
    var onVoiceNoteLocalPathResolved: (String) -> Void = { _ in }
    var onDocumentTransferStatusChange: (MessageDocumentTransferStatus?) -> Void = { _ in }
    var documentPreviewRequest = 0

    /// Fixed from TDLib metadata, so the bubble is its final size before the thumbnail or full
    /// image loads - see `MessageLayoutMeasurer.mediaBoxSize`.
    var mediaBoxSize: CGSize? {
        MessageLayoutMeasurer.mediaBoxSize(for: customMessage, rowContentWidth: Utils.maxMessageContentWidth)
    }

    /// Same source as `mediaBoxSize`: each album item gets its final box up front.
    var albumLayout: MediaAlbum.AlbumLayout? {
        MessageLayoutMeasurer.albumLayout(for: customMessage, rowContentWidth: Utils.maxMessageContentWidth)
    }

    var body: some View {
        ZStack {
            if customMessage.album.isEmpty {
                switch customMessage.message.content {
                case .messageDocument(let messageDocument):
                    MessageDocumentView(
                        document: messageDocument.document,
                        service: service,
                        previewRequest: documentPreviewRequest,
                        isOutgoing: customMessage.message.isOutgoing,
                        onTransferStatusChange: onDocumentTransferStatusChange,
                    )
                case .messagePhoto(let messagePhoto):
                    makeMessagePhoto(from: messagePhoto, boxSize: mediaBoxSize)
                        .modifier(ScaledToFitWithoutBox(hasBox: mediaBoxSize != nil))
                case .messageVideo(let messageVideo):
                    makeMessageVideo(from: messageVideo, boxSize: mediaBoxSize)
                case .messageVideoNote(let messageVideoNote):
                    MessageVideoNoteView(
                        message: customMessage.message,
                        content: messageVideoNote,
                        service: service,
                        player: .shared,
                    )
                case .messageAnimation(let messageAnimation):
                    makeMessageAnimation(from: messageAnimation, boxSize: mediaBoxSize)
                case .messageVoiceNote(let messageVoiceNote):
                    MessageVoiceNoteView(
                        voiceNote: messageVoiceNote.voiceNote,
                        isViewOnce: customMessage.message.selfDestructType == .messageSelfDestructTypeImmediately,
                        onPlaybackToggle: onVoiceNoteToggle,
                        onLocalPathResolved: onVoiceNoteLocalPathResolved,
                    )
                case .messageAudio(let messageAudio):
                    MessageAudioView(
                        audio: messageAudio.audio,
                        messageId: customMessage.id,
                        chatId: customMessage.message.chatId,
                        playlist: audioPlaylist,
                    )
                case .messageSticker(let messageSticker):
                    TelegramStickerView(
                        content: messageSticker,
                        service: service,
                        maxSide: TelegramStickerPresentation(messageSticker).messageMaxSide,
                        playsAnimation: customMessage.message.sendingState == nil,
                    )
                case .messageContact(let messageContact):
                    MessageContactView(content: messageContact, onTap: onContactTap)
                case .messageLiveLocation, .messageLocation, .messageVenue:
                    if let presentation = customMessage.locationPresentation {
                        MessageLocationView(
                            presentation: presentation,
                            messageId: customMessage.id,
                            onTap: onLocationTap,
                            accessibilityActions: { EmptyView() },
                        )
                    }
                default:
                    EmptyView()
                }
            } else if let albumLayout {
                MediaAlbum(layout: albumLayout) {
                    let items = MessageLayoutMeasurer.albumMediaMessages(customMessage)
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, albumMessage in
                        let boxSize = albumLayout.0[safe: index]?.0.size
                        if case .messagePhoto(let messagePhoto) = albumMessage.content {
                            makeMessagePhoto(from: messagePhoto, albumMessage: albumMessage, boxSize: boxSize)
                        } else if case .messageVideo(let messageVideo) = albumMessage.content {
                            makeMessageVideo(from: messageVideo, albumMessage: albumMessage, boxSize: boxSize)
                        }
                    }
                }
                .clipShape(.rect(cornerRadius: 13))
            }
        }
        .padding(1)
    }

    func makeMessagePhoto(
        from messagePhoto: MessagePhoto,
        albumMessage: Message? = nil,
        boxSize: CGSize? = nil,
    ) -> some View {
        TdImage(
            photo: messagePhoto.photo,
            size: .yBox,
            contentMode: .fill,
            autoDownloads: autoDownloadsPhoto(messagePhoto),
        )
        .modifier(MediaBoxFrame(size: boxSize))
        .onTapGesture { onMediaTap(albumMessage) }
        .accessibilityLabel(TelegramTypedContent(kind: .photo, detail: messagePhoto.caption.text).description(owner: .none))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onMediaTap(albumMessage) }
    }

    func makeMessageVideo(
        from messageVideo: MessageVideo,
        albumMessage: Message? = nil,
        boxSize: CGSize? = nil,
    ) -> some View {
        ZStack {
            TdVideoThumbnail(messageVideo: messageVideo, contentMode: .fill)
                .modifier(MediaBoxFrame(size: boxSize))

            Image(systemName: "play.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.white)
                .shadow(radius: 3)

            Text(telegramClockDuration(messageVideo.video.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.black.opacity(0.7), in: Capsule())
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(8)
        }
        // An album slot is already sized by the mosaic; the standalone minimum would overflow it.
        .frame(
            minWidth: albumMessage == nil ? 220 : nil,
            minHeight: albumMessage == nil ? 150 : nil,
        )
        .clipShape(.rect(cornerRadius: 13))
        .contentShape(.rect)
        .onTapGesture { onMediaTap(albumMessage) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(.contentVideoWithDuration(telegramClockDuration(messageVideo.video.duration))))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onMediaTap(albumMessage) }
    }

    func makeMessageAnimation(from messageAnimation: MessageAnimation, boxSize: CGSize? = nil) -> some View {
        ZStack {
            Group {
                if let thumbnail = messageAnimation.animation.thumbnail {
                    AsyncTdImage(id: thumbnail.file.id) { image, _ in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Rectangle().fill(.black.opacity(0.35))
                    }
                } else {
                    Rectangle().fill(.black.opacity(0.35))
                }
            }
            .modifier(MediaBoxFrame(size: boxSize))

            Text(.contentTypeGif)
                .font(.caption.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.black.opacity(0.7), in: Capsule())
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(8)
        }
        .frame(minWidth: 220, minHeight: 150)
        .clipShape(.rect(cornerRadius: 13))
        .contentShape(.rect)
        .onTapGesture { onMediaTap(nil) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            TelegramTypedContent(kind: .gif, detail: messageAnimation.caption.text).description(owner: .none),
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onMediaTap(nil) }
    }

    /// Mirrors Telegram-iOS's "photo" auto-download category: gated by size/network settings when
    /// the row is just passively visible. Opening the full-screen viewer (`onMediaTap`) always
    /// downloads regardless, matching an explicit tap-to-view request.
    func autoDownloadsPhoto(_ messagePhoto: MessagePhoto) -> Bool {
        guard let file = messagePhoto.photo.sizes.getSize(.yBox)?.photo else { return true }
        let settings = TelegramAutoDownloadStore.effectiveSettings(for: TelegramNetworkTypeMonitor.shared.current)
        return TelegramAutoDownloadPolicy.shouldAutoDownload(
            kind: .photo,
            fileSize: max(file.size, file.expectedSize),
            settings: settings,
        )
    }
}

// MARK: - MediaBoxFrame

/// Pins a single photo/video/GIF's image layer to its precomputed box, cropping (aspect-fill)
/// like Telegram does instead of letting the loaded image's own aspect ratio pick the height.
/// Applied to the image layer itself, before any overlay badge or tap gesture, so badges align to
/// the visible box and the tap area doesn't extend over the cropped-away overflow.
private struct MediaBoxFrame: ViewModifier {
    let size: CGSize?

    func body(content: Content) -> some View {
        if let size {
            content
                .frame(width: size.width, height: size.height)
                .clipped()
                .contentShape(.rect)
        } else {
            content
        }
    }
}

// MARK: - ScaledToFitWithoutBox

/// The photo's previous sizing, kept only for a photo TDLib gave no dimensions for.
private struct ScaledToFitWithoutBox: ViewModifier {
    let hasBox: Bool

    func body(content: Content) -> some View {
        if hasBox {
            content
        } else {
            content
                .scaledToFit()
        }
    }
}
