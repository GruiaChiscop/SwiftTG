// MacMessageRow.swift

import AVKit
import QuickLook
import SwiftUI
import TDLibKit

private enum MacRowAction {
    case button(
        title: String,
        systemImage: String,
        isEnabled: Bool = true,
        action: @MainActor () -> Void
    )
    case reactions
}

// MARK: - MacMessageRow

struct MacMessageRow: View {
    // MARK: Internal

    @Bindable var model: MacSessionModel

    let message: Message
    let albumMessages: [Message]
    let lastReadOutboxMessageId: Int64
    let showsSenderName: Bool
    let isChannelMessage: Bool
    let accessibilityBridge: MacMessageAccessibilityBridge

    /// Type-erased at the outer level, same as iOS's `MessageView.body` - see the comment there -
    /// but that alone doesn't help: Swift still has to build this row's full nested-conditional
    /// type before boxing it into `AnyView`. The actual fix is decomposing the two big chains
    /// (`rowContentPieces`'s 13-way content switch, and the accessibility-wrapping `if`s) into
    /// pre-erased pieces below, mirroring iOS's `contentColumnPieces`/`contentSection`, so the
    /// combined type never gets built at all.
    var body: some View {
        AnyView(messageRowBody)
    }

    // MARK: Private

    private enum DocumentTransferPhase: Equatable {
        case downloading
        case paused
        case preparingPreview
    }

    @Environment(\.telegramBubbleCornerRadius) private var bubbleCornerRadius
    @State private var player = MacVoicePlayer.shared
    @State private var audioPlayer = TelegramAudioPlayer.shared
    @State private var videoNotePlayer = TelegramVideoNotePlayer.shared
    @State private var documentPath: String?
    @State private var documentPreviewURL: URL?
    @State private var documentDownloadFile: File?
    @State private var documentTransferPhase: DocumentTransferPhase?
    @State private var documentTransferID: UUID?
    @State private var documentDownloadCancellationTask: Task<Void, Never>?
    @State private var isLoadingDocument = false
    @State private var photoImage: NSImage?
    @State private var photoPath: String?
    @State private var videoThumbnailImage: NSImage?
    @State private var videoNoteThumbnailImage: NSImage?
    @State private var gifThumbnailImage: NSImage?
    @State private var voicePath: String?
    @State private var showDeleteOptions = false
    @State private var showReactionOptions = false
    @State private var showReactionDetails = false
    @State private var isLoadingComments = false
    @State private var commentsErrorMessage: String?
    @State private var showPhotoPreview = false
    @State private var showVideoPreview = false
    @State private var showGifPreview = false
    @State private var showForwardPicker = false
    @State private var selectedAlbumMessage: Message?
    @State private var selectedStickerPack: TelegramStickerPackReference?
    @State private var pendingStickerFromPack: Sticker?
    @State private var stickerToEdit: Sticker?
    @State private var isSavingGif = false

    private var capabilities: MacMessageCapabilities? {
        model.messageCapabilities[message.id]
    }

    private var audioPlaylist: [TelegramAudioPlaylistItem] {
        model.messages.orderedMessageIds.compactMap { messageId in
            guard let queuedMessage = model.messages.messages[messageId],
                  case .messageAudio(let content) = queuedMessage.content
            else { return nil }
            return TelegramAudioPlaylistItem(chatId: queuedMessage.chatId, messageId: messageId, audio: content.audio)
        }
    }

    private var presentationTaskID: String {
        "\(message.id):\(message.editDate)"
    }

    private var isVisualAlbum: Bool {
        !albumMessages.isEmpty
    }

    private var albumCaption: FormattedText? {
        albumMessages.lazy.compactMap(telegramMessageFormattedText).first
    }

    private var albumCaptionShowsAbove: Bool {
        guard let captionMessage = albumMessages.first(where: { telegramMessageFormattedText($0) != nil }) else {
            return false
        }
        switch captionMessage.content {
        case .messagePhoto(let content): return content.showCaptionAboveMedia
        case .messageVideo(let content): return content.showCaptionAboveMedia
        default: return false
        }
    }

    private var canNavigateToForwardOrigin: Bool {
        guard let origin = message.forwardInfo?.origin else { return false }
        if case .messageOriginHiddenUser = origin {
            return false
        }
        return true
    }

    private var canCopy: Bool {
        capabilities?.properties.canBeCopied == true && copyableMessageText(message) != nil
    }

    /// Unlike iOS - where every content type's caption funnels through one shared text render
    /// site - captions here are rendered inside each `Mac*MessageContent` view individually, so
    /// swapping in a translation cleanly only works for plain text messages for now. Backed by
    /// `model.messageTranslationEligibility`, loaded once via `loadTranslationEligibility(for:)`
    /// rather than computed live here (see that function's doc comment for why).
    private var canTranslate: Bool {
        model.messageTranslationEligibility[message.id] ?? false
    }

    private var showsTranslation: Bool {
        model.translationShownMessageIds.contains(message.id)
    }

    private var displayedFormattedText: FormattedText? {
        showsTranslation ? model.messageTranslations[message.id] : nil
    }

    private var canDelete: Bool {
        capabilities?.properties.canBeDeletedOnlyForSelf == true
            || capabilities?.properties.canBeDeletedForAllUsers == true
    }

    private var voiceFileId: Int? {
        guard case .messageVoiceNote(let content) = message.content else { return nil }
        return content.voiceNote.voice.id
    }

    private var audioFileId: Int? {
        guard case .messageAudio(let content) = message.content else { return nil }
        return content.audio.audio.id
    }

    private var documentFileId: Int? {
        guard case .messageDocument(let content) = message.content else { return nil }
        return content.document.document.id
    }

    private var messageContact: MessageContact? {
        guard case .messageContact(let content) = message.content else { return nil }
        return content
    }

    private var locationPresentation: TelegramLocationPresentation? {
        TelegramLocationPresentation(message.content)
    }

    private var documentTransferProgress: Double? {
        guard documentTransferPhase == .downloading else { return nil }
        return TelegramFileTransferProgress.fraction(documentDownloadFile)
    }

    private var documentTransferLabel: String? {
        switch documentTransferPhase {
        case .downloading:
            TelegramFileTransferProgress.downloadLabel(file: documentDownloadFile)
        case .paused:
            String(localized: .fileDownloadPaused)
        case .preparingPreview:
            String(localized: .messageStatePreparingPreview)
        case nil:
            nil
        }
    }

    private var hasDefaultActivation: Bool {
        voiceFileId != nil || audioFileId != nil || documentFileId != nil || photoFileId != nil
            || videoFileId != nil || videoNoteFileId != nil || gifFileId != nil || messageContact != nil
            || locationPresentation != nil
    }

    private var photoFileId: Int? {
        guard case .messagePhoto(let content) = message.content else { return nil }
        return content.photo
            .sizes
            .max {
                $0.width * $0.height < $1.width * $1.height
            }?.photo
            .id
    }

    private var videoFileId: Int? {
        guard case .messageVideo(let content) = message.content else { return nil }
        return content.video.video.id
    }

    private var videoThumbnailFileId: Int? {
        guard case .messageVideo(let content) = message.content else { return nil }
        if let cover = content.cover {
            return cover.sizes
                .max {
                    $0.width * $0.height < $1.width * $1.height
                }?.photo
                .id
        }
        return content.video.thumbnail?.file.id
    }

    private var videoNoteFileId: Int? {
        guard case .messageVideoNote(let content) = message.content else { return nil }
        return content.videoNote.video.id
    }

    private var videoNoteThumbnailFileId: Int? {
        guard case .messageVideoNote(let content) = message.content else { return nil }
        return content.videoNote.thumbnail?.file.id
    }

    private var gifFileId: Int? {
        guard case .messageAnimation(let content) = message.content else { return nil }
        return content.animation.animation.id
    }

    private var gifThumbnailFileId: Int? {
        guard case .messageAnimation(let content) = message.content else { return nil }
        return content.animation.thumbnail?.file.id
    }

    private var accessibilityDescription: String {
        macMessageAccessibilityDescription(
            model: model,
            message: message,
            lastReadOutboxMessageId: lastReadOutboxMessageId,
            voicePlayer: player,
            audioPlayer: audioPlayer,
        )
    }

    private var messageReactions: [MessageReaction] {
        message.interactionInfo?.reactions?.reactions ?? []
    }

    /// TDLib's own gate on `getMessageAddedReactions` - channels routinely keep reactions
    /// anonymous, and calling that method anyway just returns an error instead of a reactor
    /// list. Checking this first avoids ever making the doomed call.
    private var canGetAddedReactions: Bool {
        message.interactionInfo?.reactions?.canGetAddedReactions ?? false
    }

    private var reactionChoices: [ReactionType] {
        telegramReactionChoices(
            existing: messageReactions,
            available: model.messageAvailableReactions[message.id] ?? [],
        )
    }

    private var displayedMessageText: String {
        model.messageServiceDescriptions[message.id] ?? telegramMessageContentDescription(message)
    }

    private var showsVisualSenderName: Bool {
        showsSenderName && !message.isOutgoing && !isServiceMessage
    }

    private var isServiceMessage: Bool {
        TelegramServiceMessage.isServiceMessage(message.content)
    }

    private var isStickerMessage: Bool {
        if case .messageSticker = message.content {
            true
        } else {
            false
        }
    }

    private var stickerPackReference: TelegramStickerPackReference? {
        guard case .messageSticker(let content) = message.content else { return nil }
        return TelegramStickerPackReference(messageSticker: content)
    }

    private var editableSticker: Sticker? {
        guard case .messageSticker(let content) = message.content,
              TelegramStickerPresentation(content.sticker).isEditable
        else { return nil }
        return content.sticker
    }

    private var favoriteStickerAction: TelegramStickerFavoriteAction? {
        guard case .messageSticker(let content) = message.content else { return nil }
        return model.favoriteStickers.action(for: content.sticker)
    }

    private var savableGifFileID: Int? {
        TelegramMessageGifSaving.fileID(from: message)
    }

    private var isPollMessage: Bool {
        if case .messagePoll = message.content {
            true
        } else {
            false
        }
    }

    private var isChecklistMessage: Bool {
        if case .messageChecklist = message.content {
            true
        } else {
            false
        }
    }

    private var messageLinks: [TelegramTextLink] {
        guard let formattedText = isVisualAlbum ? albumCaption : telegramMessageFormattedText(message) else {
            return []
        }
        return TelegramTextFormatting.links(in: formattedText)
    }

    private var separatePreviewAccessibilityLink: TelegramLinkPreviewPresentation? {
        guard let linkPreview = telegramMessageLinkPreview(message) else { return nil }
        let presentation = TelegramLinkPreviewPresentation(linkPreview)
        guard let destination = presentation.url,
              !messageLinks.contains(where: { telegramURLsReferToSameResource($0.url, destination) })
        else { return nil }
        return presentation
    }

    private var rowActions: [MacRowAction] {
        var items = [MacRowAction]()
        if isChannelMessage, let replyInfo = message.interactionInfo?.replyInfo {
            items.append(.button(
                title: replyInfo.replyCount > 0 ? String(localized: .messageActionViewComments) : String(localized: .messageActionAddComment),
                systemImage: "bubble.left",
            ) { openComments() })
        }
        if capabilities?.properties.canBeReplied == true {
            items.append(.button(title: String(localized: .messageActionReply), systemImage: "arrowshape.turn.up.left") {
                model.beginReply(to: message)
            })
        }
        if capabilities?.properties.canBeForwarded == true {
            items.append(.button(title: String(localized: .messageActionForward), systemImage: "arrowshape.turn.up.right") {
                showForwardPicker = true
            })
        }
        if model.messageReplyContexts[message.id]?.messageId != nil {
            items.append(.button(title: String(localized: .messageGoToRepliedMessage), systemImage: "arrow.up.left") {
                model.navigateToRepliedMessage(from: message)
            })
        }
        if let forwardedFrom = model.messageForwardedFrom[message.id], canNavigateToForwardOrigin {
            items.append(.button(title: String(localized: .messageGoTo(forwardedFrom)), systemImage: "arrow.up.right.square") {
                model.navigateToForwardOrigin(from: message)
            })
        }
        if !reactionChoices.isEmpty {
            items.append(.reactions)
        }
        if stickerPackReference != nil {
            items.append(.button(title: String(localized: .messageActionViewStickerPack), systemImage: "square.stack.3d.up") {
                selectedStickerPack = stickerPackReference
            })
        }
        if let favoriteStickerAction {
            items.append(.button(
                title: favoriteStickerAction.title,
                systemImage: favoriteStickerAction.systemImage,
            ) { toggleStickerFavorite() })
        }
        if editableSticker != nil {
            items.append(.button(title: String(localized: .messageActionEditSticker), systemImage: "pencil.and.outline") {
                stickerToEdit = editableSticker
            })
        }
        if savableGifFileID != nil {
            items.append(.button(
                title: String(localized: .messageActionSaveToGifs),
                systemImage: "photo.on.rectangle.angled",
                isEnabled: !isSavingGif,
                action: saveGif,
            ))
        }
        if canCopy {
            items.append(.button(title: String(localized: .messageActionCopy), systemImage: "doc.on.doc") { copyMessageText() })
        }
        if canTranslate {
            items.append(.button(
                title: model.translationShownMessageIds.contains(message.id)
                    ? String(localized: .messageActionShowOriginal)
                    : String(localized: .messageActionTranslate),
                systemImage: "character.bubble",
            ) { model.toggleTranslation(for: message) })
        }
        if documentFileId != nil {
            items.append(.button(title: String(localized: .messageActionSaveAs), systemImage: "square.and.arrow.down") {
                saveDocument()
            })
        }
        if !isVisualAlbum, photoImage != nil {
            items.append(.button(title: String(localized: .messageActionOpenPhoto), systemImage: "photo") { showPhotoPreview = true })
        }
        if !isVisualAlbum, videoFileId != nil {
            items.append(.button(title: String(localized: .messageActionPlayVideo), systemImage: "play.rectangle") { showVideoPreview = true })
        }
        if videoNoteFileId != nil {
            items.append(.button(title: String(localized: .messageActionPlayVideoMessage), systemImage: "video.circle") { activateMessage() })
        }
        if !isVisualAlbum, gifFileId != nil {
            items.append(.button(title: String(localized: .messageActionPlayGif), systemImage: "play.rectangle") { showGifPreview = true })
        }
        if let messageContact {
            let presentation = TelegramContactPresentation(messageContact)
            items.append(.button(
                title: presentation.hasTelegramAccount
                    ? String(localized: .contactActionMessage)
                    : String(localized: .contactActionAddToContacts),
                systemImage: presentation.hasTelegramAccount ? "message" : "person.crop.circle.badge.plus",
            ) { activateMessage() })
        }
        if locationPresentation != nil {
            items.append(.button(title: String(localized: .messageActionOpenInMaps), systemImage: "location") { activateMessage() })
        }
        if capabilities?.properties.canBeEdited == true, editableMessageText(message) != nil {
            items.append(.button(title: String(localized: .messageActionEdit), systemImage: "square.and.pencil") { model.beginEditing(message) })
        }
        if capabilities?.properties.canBePinned == true {
            items.append(.button(
                title: message.isPinned ? String(localized: .messageActionUnpin) : String(localized: .messageActionPin),
                systemImage: message.isPinned ? "pin.slash" : "pin",
            ) { model.togglePin(for: message) })
        }
        return items
    }

    private var pollAccessibilityContextDescription: String {
        var parts = [message.isOutgoing ? String(localized: .messageSenderYou) : model.cachedSenderName(for: message) ?? String(localized: .messageUnknownSender)]
        if case .messagePoll(let content) = message.content {
            parts.append(TelegramTypedContent(kind: content.poll.type.isQuiz ? .quiz : .poll).description(owner: .none))
            parts += TelegramPollPresentation(content).typeQualifiers
            parts.append(content.poll.question.text)
        }
        parts.append(telegramMessageDateDescription(message.date))
        if let status = telegramMessageDeliveryStatus(
            message,
            lastReadOutboxMessageId: lastReadOutboxMessageId,
        ) {
            parts.append(status)
        }
        if let viewCount = telegramMessageViewCountDescription(message) {
            parts.append(viewCount)
        }
        return parts.joined(separator: ", ")
    }

    private var checklistAccessibilityContextDescription: String {
        var parts = [message.isOutgoing ? String(localized: .messageSenderYou) : model.cachedSenderName(for: message) ?? String(localized: .messageUnknownSender)]
        if case .messageChecklist(let content) = message.content {
            parts.append(TelegramChecklistPresentation(content).contentDescription)
        }
        parts.append(telegramMessageDateDescription(message.date))
        if let status = telegramMessageDeliveryStatus(
            message,
            lastReadOutboxMessageId: lastReadOutboxMessageId,
        ) {
            parts.append(status)
        }
        if let viewCount = telegramMessageViewCountDescription(message) {
            parts.append(viewCount)
        }
        return parts.joined(separator: ", ")
    }

    private var albumAccessibilityDescription: String {
        var parts = [message.isOutgoing ? String(localized: .messageSenderYou) : model.cachedSenderName(for: message) ?? String(localized: .messageUnknownSender)]
        parts.append(telegramMediaAlbumAccessibilityDescription(itemCount: albumMessages.count))
        if let albumCaption {
            parts.append(albumCaption.text)
        }
        parts.append(telegramMessageDateDescription(message.date))
        if let status = telegramMessageDeliveryStatus(
            message,
            lastReadOutboxMessageId: lastReadOutboxMessageId,
        ) {
            parts.append(status)
        }
        if let viewCount = telegramMessageViewCountDescription(message) {
            parts.append(viewCount)
        }
        return parts.joined(separator: ", ")
    }

    private var commentsErrorIsPresented: Binding<Bool> {
        Binding(
            get: { commentsErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    commentsErrorMessage = nil
                }
            },
        )
    }

    /// One pre-erased piece per row of the leading content column - mirrors iOS's
    /// `contentColumnPieces`, combined via `ForEach` in `messageRowBody` instead of a chain of
    /// `if`/`else if` statements, so the runtime never needs metadata for the combined type.
    private var rowContentPieces: [AnyView] {
        var pieces = [AnyView]()

        if showsVisualSenderName, let senderName = model.cachedSenderName(for: message) {
            pieces.append(AnyView(
                Text(senderName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                    .lineLimit(1)
                    .accessibilityHidden(true),
            ))
        }

        if let forwardedFrom = model.messageForwardedFrom[message.id] {
            if canNavigateToForwardOrigin {
                pieces.append(AnyView(
                    Button {
                        model.navigateToForwardOrigin(from: message)
                    } label: {
                        Text(.messageForwardedFromName(forwardedFrom))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain),
                ))
            } else {
                pieces.append(AnyView(
                    Text(.messageForwardedFromName(forwardedFrom))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary),
                ))
            }
        }

        if let replyContext = model.messageReplyContexts[message.id] {
            pieces.append(AnyView(
                Button {
                    model.navigateToRepliedMessage(from: message)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(.messageReplyingTo(replyContext.senderName))
                            .font(.caption.weight(.semibold))
                        Text(replyContext.quotedText)
                            .lineLimit(2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(.messageGoToRepliedMessage)),
            ))
        }

        pieces.append(contentSection)

        pieces.append(AnyView(
            HStack(spacing: 5) {
                if let editStatus = telegramMessageEditStatus(message) {
                    Text(editStatus)
                }
                if let viewCount = telegramMessageViewCountDescription(message) {
                    Text(viewCount)
                }
                Text(Date(timeIntervalSince1970: TimeInterval(message.date)), format: .dateTime.hour().minute())
                if let status = telegramMessageDeliveryStatus(
                    message,
                    lastReadOutboxMessageId: lastReadOutboxMessageId,
                ) {
                    Text(status)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true),
        ))

        if isChannelMessage, let replyInfo = message.interactionInfo?.replyInfo {
            pieces.append(AnyView(
                TelegramCommentsBar(replyCount: replyInfo.replyCount, isLoading: isLoadingComments) {
                    openComments()
                },
            ))
        }

        return pieces
    }

    /// The album/document/photo/video/.../text switch, pre-erased - see `rowContentPieces`. This
    /// was the row's biggest branch count (13 mutually exclusive cases), so it's the piece most
    /// responsible for the combined-type cost the outer `AnyView` alone never eliminated.
    private var contentSection: AnyView {
        if isVisualAlbum {
            return AnyView(
                VStack(alignment: .leading, spacing: 4) {
                    if albumCaptionShowsAbove, let albumCaption {
                        MacFormattedTextView(formattedText: albumCaption)
                    }
                    MacMediaAlbumView(model: model, messages: albumMessages) { albumMessage in
                        selectedAlbumMessage = albumMessage
                    }
                    if !albumCaptionShowsAbove, let albumCaption {
                        MacFormattedTextView(formattedText: albumCaption)
                    }
                },
            )
        }
        if case .messageDocument(let content) = message.content {
            return AnyView(
                MacDocumentMessageContent(
                    content: content,
                    isDownloaded: documentPath != nil,
                    isLoading: isLoadingDocument,
                    isPaused: documentTransferPhase == .paused,
                    interactionIsDisabled: documentTransferPhase == .preparingPreview,
                    transferProgress: documentTransferProgress,
                    transferStatus: documentTransferLabel,
                    onOpen: openDocument,
                ),
            )
        }
        if case .messagePhoto(let content) = message.content {
            return AnyView(
                MacPhotoMessageContent(
                    content: content,
                    image: photoImage,
                    onOpen: { showPhotoPreview = true },
                ),
            )
        }
        if case .messageVideo(let content) = message.content {
            return AnyView(
                MacVideoMessageContent(
                    content: content,
                    thumbnail: videoThumbnailImage,
                    onOpen: { showVideoPreview = true },
                ),
            )
        }
        if case .messageVideoNote(let content) = message.content {
            return AnyView(
                MacVideoNoteMessageContent(
                    message: message,
                    content: content,
                    thumbnail: videoNoteThumbnailImage,
                    service: model.service,
                    player: videoNotePlayer,
                ),
            )
        }
        if case .messageAnimation(let content) = message.content {
            return AnyView(
                MacGifMessageContent(
                    content: content,
                    thumbnail: gifThumbnailImage,
                    onOpen: { showGifPreview = true },
                ),
            )
        }
        if case .messageVoiceNote(let content) = message.content {
            return AnyView(
                MacVoiceMessageContent(
                    caption: content.caption,
                    voiceNote: content.voiceNote,
                    isViewOnce: message.selfDestructType == .messageSelfDestructTypeImmediately,
                    path: voicePath,
                    onPlaybackToggle: {
                        guard let voicePath else { return }
                        Task { await activateVoiceMessage(content: content, path: voicePath) }
                    },
                    player: player,
                ),
            )
        }
        if case .messageAudio(let content) = message.content {
            return AnyView(
                MacAudioMessageContent(
                    audio: content.audio,
                    messageId: message.id,
                    chatId: message.chatId,
                    caption: content.caption,
                    playlist: audioPlaylist,
                    service: model.service,
                    player: audioPlayer,
                ),
            )
        }
        if case .messageSticker(let content) = message.content {
            return AnyView(
                MacStickerView(
                    model: model,
                    content: content,
                    playsAnimation: message.sendingState == nil,
                ),
            )
        }
        if case .messageContact(let content) = message.content {
            return AnyView(MacContactMessageContent(content: content, onOpen: activateMessage))
        }
        if let locationPresentation {
            return AnyView(MacLocationMessageContent(presentation: locationPresentation, onOpen: activateMessage))
        }
        if case .messagePoll(let content) = message.content {
            return AnyView(
                TelegramPollView(content: content, message: message, service: model.service) {
                    Text(content.poll.question.text)
                        .accessibilityIdentifier("message-\(message.id)")
                        .accessibilityLabel(pollAccessibilityContextDescription)
                        .accessibilityActions { messageAccessibilityActions }
                },
            )
        }
        if case .messageChecklist(let content) = message.content {
            return AnyView(
                TelegramChecklistView(
                    content: content,
                    message: message,
                    canMarkTasksAsDone: capabilities?.properties.canMarkTasksAsDone ?? false,
                    service: model.service,
                ) {
                    Text(content.list.title.text)
                        .accessibilityIdentifier("message-\(message.id)")
                        .accessibilityLabel(checklistAccessibilityContextDescription)
                        .accessibilityActions { messageAccessibilityActions }
                },
            )
        }
        if case .messageText(let content) = message.content {
            return AnyView(
                VStack(alignment: .leading, spacing: 4) {
                    if let linkPreview = content.linkPreview, linkPreview.showAboveText {
                        MacLinkPreviewView(model: model, preview: linkPreview)
                    }
                    if !content.text.text.isEmpty {
                        MacFormattedTextView(formattedText: displayedFormattedText ?? content.text)
                        if showsTranslation {
                            Text(.messageTranslated)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                    if let linkPreview = content.linkPreview, !linkPreview.showAboveText {
                        MacLinkPreviewView(model: model, preview: linkPreview)
                    }
                },
            )
        }
        if let formattedText = telegramMessageFormattedText(message) {
            return AnyView(MacFormattedTextView(formattedText: formattedText))
        }
        return AnyView(
            Text(displayedMessageText)
                .textSelection(.enabled),
        )
    }

    /// Poll and checklist bubbles keep their existing SwiftUI-native accessibility untouched - their
    /// per-option vote/task elements are real interactive controls (see `TelegramPollView`/
    /// `TelegramChecklistView`) that already work as direct children, and nothing about them was
    /// reported broken. Every other message type instead gets hidden from SwiftUI's own AX tree and
    /// re-exposed through `accessibilityBridge`/`HostedMessageCell.accessibilityChildren()` - see
    /// `MacMessageAccessibilityBridge` for why.
    private func bubbleAccessibilityRepresentation(_ content: some View) -> AnyView {
        if isPollMessage || isChecklistMessage {
            return AnyView(content)
        }
        return AnyView(content.accessibilityHidden(true))
    }

    private var messageRowBody: some View {
        HStack {
            if isServiceMessage || message.isOutgoing {
                Spacer(minLength: 80)
            }
            HStack(alignment: .bottom, spacing: 5) {
                if message.isOutgoing, !messageReactions.isEmpty {
                    reactionsButton
                }
                bubbleAccessibilityRepresentation(
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(rowContentPieces.enumerated()), id: \.offset) { _, piece in
                            piece
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background {
                        if !isStickerMessage {
                            RoundedRectangle(cornerRadius: bubbleCornerRadius)
                                .fill(
                                    isServiceMessage
                                        ? Color.secondary.opacity(0.12)
                                        : (message.isOutgoing
                                            ? Color.accentColor.opacity(0.18)
                                            : Color.secondary.opacity(0.12)),
                                )
                        }
                    },
                )
                .contextMenu { messageActions }
                if !message.isOutgoing, !messageReactions.isEmpty {
                    reactionsButton
                }
            }
            if isServiceMessage || !message.isOutgoing {
                Spacer(minLength: 80)
            }
        }
        .contentShape(Rectangle())
        .contextMenu { messageActions }
        .task(id: presentationTaskID) {
            guard let voiceFileId else { return }
            voicePath = await model.localVoiceNotePath(fileId: voiceFileId)
        }
        .task(id: presentationTaskID) {
            guard !isVisualAlbum,
                  let photoFileId,
                  let path = await model.localPhotoPath(fileId: photoFileId)
            else {
                photoPath = nil
                photoImage = nil
                return
            }
            photoPath = path
            photoImage = await Self.decodedImage(atPath: path)
        }
        .task(id: presentationTaskID) {
            guard !isVisualAlbum,
                  let videoThumbnailFileId,
                  let path = await model.localPhotoPath(fileId: videoThumbnailFileId)
            else {
                videoThumbnailImage = nil
                return
            }
            videoThumbnailImage = await Self.decodedImage(atPath: path)
        }
        .task(id: presentationTaskID) {
            guard let videoNoteThumbnailFileId,
                  let path = await model.localPhotoPath(fileId: videoNoteThumbnailFileId)
            else {
                videoNoteThumbnailImage = nil
                return
            }
            videoNoteThumbnailImage = await Self.decodedImage(atPath: path)
        }
        .task(id: presentationTaskID) {
            guard !isVisualAlbum,
                  let gifThumbnailFileId,
                  let path = await model.localPhotoPath(fileId: gifThumbnailFileId)
            else {
                gifThumbnailImage = nil
                return
            }
            gifThumbnailImage = await Self.decodedImage(atPath: path)
        }
        .task(id: presentationTaskID) {
            await model.loadCapabilities(for: message)
        }
        .task(id: presentationTaskID) {
            await model.loadReplyContext(for: message)
        }
        .task(id: presentationTaskID) {
            await model.loadForwardedFrom(for: message)
        }
        .task(id: presentationTaskID) {
            await model.loadSenderName(for: message)
        }
        .task(id: presentationTaskID) {
            await model.loadServiceDescription(for: message)
        }
        .task(id: presentationTaskID) {
            model.loadTranslationEligibility(for: message)
        }
        .onReceive(model.service.filePublisher(fileId: documentFileId ?? 0)) { file in
            guard file.id == documentFileId else { return }
            documentDownloadFile = file
        }
        .alert(Text(.messageDeleteTitle), isPresented: $showDeleteOptions) {
            Button(.commonCancel, role: .cancel) {}
            if capabilities?.properties.canBeDeletedOnlyForSelf == true {
                Button(.messageDeleteForMe, role: .destructive) {
                    model.delete(message, forEveryone: false)
                }
            }
            if capabilities?.properties.canBeDeletedForAllUsers == true {
                Button(.messageDeleteForEveryone, role: .destructive) {
                    model.delete(message, forEveryone: true)
                }
            }
        }
        .alert(Text(.messageActionReact), isPresented: $showReactionOptions) {
            Button(.commonCancel, role: .cancel) {}
            ForEach(reactionChoices, id: \.self) { reaction in
                Button(telegramReactionActionTitle(reaction, existing: messageReactions)) {
                    model.toggleReaction(reaction, on: message)
                }
            }
        }
        .sheet(isPresented: $showPhotoPreview) {
            if case .messagePhoto(let content) = message.content,
               let photoImage,
               let photoPath
            {
                MacPhotoPreview(
                    image: photoImage,
                    caption: content.caption.text,
                    fileURL: URL(filePath: photoPath),
                )
            }
        }
        .sheet(isPresented: $showGifPreview) {
            if case .messageAnimation(let content) = message.content {
                MacGifPreview(
                    model: model,
                    fileId: content.animation.animation.id,
                    caption: content.caption.text,
                )
            }
        }
        .sheet(isPresented: $showVideoPreview) {
            if case .messageVideo(let content) = message.content {
                MacVideoPreview(
                    model: model,
                    fileId: content.video.video.id,
                    caption: content.caption.text,
                    duration: content.video.duration,
                    startTimestamp: content.startTimestamp,
                )
            }
        }
        .sheet(item: $selectedAlbumMessage) { albumMessage in
            MacAlbumMediaPreview(model: model, message: albumMessage)
        }
        .sheet(item: $selectedStickerPack) { reference in
            TelegramStickerPackPreview(
                reference: reference,
                service: model.service,
                chatId: message.chatId,
                onSelect: { pendingStickerFromPack = $0 },
                preview: { sticker in
                    MacStickerView(
                        model: model,
                        sticker: sticker,
                        maxSide: 76,
                        playsAnimation: false,
                    )
                },
            )
        }
        .sheet(item: $stickerToEdit) { sticker in
            TelegramStickerEditor(
                sticker: sticker,
                service: model.service,
                chatId: message.chatId,
                actionTitle: String(localized: .messageStickerSend),
                onSave: { output, emojis in
                    try await TelegramStickerEditing.sendEditedSticker(
                        output: output,
                        emojis: emojis,
                        service: model.service,
                        chatId: message.chatId,
                        topicId: model.openedTopic,
                    )
                },
            )
        }
        .task(id: pendingStickerFromPack?.sticker.id) { await sendPendingStickerFromPack() }
        .sheet(isPresented: $showReactionDetails) {
            TelegramReactionDetailsView(
                service: model.service,
                chatId: message.chatId,
                messageId: message.id,
                canGetAddedReactions: canGetAddedReactions,
            )
        }
        .alert(Text(.messageCommentsErrorTitle), isPresented: commentsErrorIsPresented) {
            Button(.commonOK) {}
        } message: {
            Text(commentsErrorMessage ?? "")
        }
        .sheet(isPresented: $showForwardPicker) {
            MacForwardChatPicker(model: model, message: message)
        }
        .quickLookPreview($documentPreviewURL)
        .task(id: accessibilityBridgeKey) {
            if isPollMessage || isChecklistMessage {
                accessibilityBridge.reset()
            } else {
                let descriptors = accessibilityDescriptors
                accessibilityBridge.update(primary: descriptors.first, children: Array(descriptors.dropFirst()))
            }
        }
    }

    @ViewBuilder private var messageActions: some View {
        ForEach(Array(rowActions.enumerated()), id: \.offset) { _, item in
            switch item {
            case .button(let title, let systemImage, let isEnabled, let action):
                Button(title, systemImage: systemImage, action: action)
                    .disabled(!isEnabled)
            case .reactions:
                Menu("React", systemImage: "face.smiling") {
                    ForEach(reactionChoices, id: \.self) { reaction in
                        Button(telegramReactionActionTitle(reaction, existing: messageReactions)) {
                            model.toggleReaction(reaction, on: message)
                        }
                    }
                }
            }
        }
        if canDelete {
            Divider()
            Button(.messageActionDelete, systemImage: "trash", role: .destructive) {
                showDeleteOptions = true
            }
        }
    }

    @ViewBuilder private var messageAccessibilityActions: some View {
        // SwiftUI presents .accessibilityActions in reverse declaration order, so the combined
        // list (row actions, then Delete) is reversed as a whole here to have VoiceOver announce
        // them in the intended order, ending with Delete.
        let items = rowActions + (canDelete
            ? [.button(title: String(localized: .messageActionDelete), systemImage: "trash") { showDeleteOptions = true }]
            : [])
        ForEach(Array(items.reversed().enumerated()), id: \.offset) { _, item in
            switch item {
            case .button(let title, _, let isEnabled, let action):
                Button(title, action: action)
                    .disabled(!isEnabled)
            case .reactions:
                Button(.messageActionReact) { showReactionOptions = true }
            }
        }
        if !messageReactions.isEmpty {
            Button(.reactionsTitle) { showReactionDetails = true }
        }
        if let preview = separatePreviewAccessibilityLink, let destination = preview.url {
            Button(.messageActionOpenLink(preview.accessibilityLinkLabel)) {
                NSWorkspace.shared.open(destination)
            }
        }
        ForEach(Array(albumMessages.enumerated()).reversed(), id: \.offset) { index, albumMessage in
            Button(albumItemAccessibilityLabel(albumMessage, index: index)) {
                selectedAlbumMessage = albumMessage
            }
        }
        ForEach(messageLinks.reversed()) { link in
            Button(.messageActionOpenLink(link.displayedText)) {
                NSWorkspace.shared.open(link.url)
            }
        }
    }

    private var reactionsButton: some View {
        TelegramMessageReactionsView(reactions: messageReactions) {
            showReactionDetails = true
        }
        .accessibilityHidden(!isPollMessage && !isChecklistMessage)
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(2)
        .contextMenu { messageActions }
    }

    private var primaryAccessibilityLabel: String {
        isVisualAlbum ? albumAccessibilityDescription : accessibilityDescription
    }

    /// Same title/action pairs `messageActions`/`messageAccessibilityActions` already build from -
    /// kept as plain data here (rather than reusing those `@ViewBuilder`s) so it can be handed to
    /// `MacMessageAccessibilityChildElement.accessibilityCustomActions()`, which needs closures, not
    /// SwiftUI views.
    private var accessibilityCustomActionItems: [(title: String, action: @MainActor () -> Void)] {
        var items = [(title: String, action: @MainActor () -> Void)]()
        for item in rowActions {
            switch item {
            case .button(let title, _, let isEnabled, let action):
                guard isEnabled else { continue }
                items.append((title, action))
            case .reactions:
                items.append((String(localized: .messageActionReact), { showReactionOptions = true }))
            }
        }
        if canDelete {
            items.append((String(localized: .messageActionDelete), { showDeleteOptions = true }))
        }
        for (index, albumMessage) in albumMessages.enumerated() {
            items.append((albumItemAccessibilityLabel(albumMessage, index: index), {
                selectedAlbumMessage = albumMessage
            }))
        }
        for link in messageLinks {
            items.append((String(localized: .messageActionOpenLink(link.displayedText)), { NSWorkspace.shared.open(link.url) }))
        }
        return items
    }

    /// The three pieces `HostedMessageCell.accessibilityChildren()` turns into real VoiceOver
    /// stops: the message itself, and - when present - its reactions and link preview as separate
    /// elements. See `MacMessageAccessibilityBridge`.
    private var accessibilityDescriptors: [MacMessageAccessibilityDescriptor] {
        let primaryRole: NSAccessibility.Role = hasDefaultActivation ? .button : .staticText
        var primaryActivate: (@MainActor () -> Void)?
        if hasDefaultActivation {
            primaryActivate = activateMessage
        }
        let primary = MacMessageAccessibilityDescriptor(
            role: primaryRole,
            label: primaryAccessibilityLabel,
            value: documentTransferLabel ?? "",
            activate: primaryActivate,
            customActions: accessibilityCustomActionItems,
        )
        var descriptors = [primary]
        if !messageReactions.isEmpty {
            descriptors.append(MacMessageAccessibilityDescriptor(
                role: .button,
                label: telegramReactionDescription(messageReactions) ?? String(localized: .reactionsTitle),
                activate: { showReactionDetails = true },
            ))
        }
        if let preview = separatePreviewAccessibilityLink, let destination = preview.url {
            descriptors.append(MacMessageAccessibilityDescriptor(
                role: .link,
                label: preview.accessibilityDescription,
                activate: { NSWorkspace.shared.open(destination) },
            ))
        }
        return descriptors
    }

    /// Cheap, comparable summary of everything `accessibilityDescriptors` depends on, so the
    /// `.task(id:)` that pushes into `accessibilityBridge` only recomputes when something a
    /// VoiceOver user would actually hear has changed.
    private var accessibilityBridgeKey: String {
        [
            primaryAccessibilityLabel,
            documentTransferLabel ?? "",
            String(hasDefaultActivation),
            String(accessibilityCustomActionItems.count),
            telegramReactionDescription(messageReactions) ?? "",
            separatePreviewAccessibilityLink?.accessibilityDescription ?? "",
        ].joined(separator: "\u{1}")
    }

    /// Cold-opening a chat reveals dozens of rows at once, whose photo/thumbnail loads (already
    /// cached, so they resolve almost together) previously each called `NSImage(contentsOfFile:)`
    /// synchronously on the MainActor with no yield point in between - decoding ~30 images
    /// back-to-back that way is enough by itself to freeze the UI for several seconds. Decoding
    /// off the main actor and only handing back the finished `NSImage` avoids that pile-up.
    private static func decodedImage(atPath path: String) async -> NSImage? {
        await Task.detached(priority: .userInitiated) {
            NSImage(contentsOfFile: path)
        }.value
    }

    private func albumItemAccessibilityLabel(_ albumMessage: Message, index: Int) -> String {
        String(localized: .messageAlbumItem(index + 1, albumMessages.count, telegramMessageContentDescription(albumMessage)))
    }

    private func copyMessageText() {
        guard let text = copyableMessageText(message) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func toggleStickerFavorite() {
        guard case .messageSticker(let content) = message.content,
              favoriteStickerAction != nil
        else { return }
        model.messageActionError = nil
        Task { @MainActor in
            do {
                try await model.favoriteStickers.toggle(content.sticker)
            } catch is CancellationError {
                return
            } catch {
                model.messageActionError = String(localized: .gifFavouritesFailed(telegramErrorDescription(error)))
            }
        }
    }

    private func saveGif() {
        guard let fileID = savableGifFileID, !isSavingGif else { return }
        isSavingGif = true
        model.messageActionError = nil
        Task { @MainActor in
            defer { isSavingGif = false }
            do {
                try await TelegramMessageGifSaving.save(fileID: fileID, service: model.service)
            } catch is CancellationError {
                return
            } catch {
                model.messageActionError = String(localized: .gifSaveFailed(telegramErrorDescription(error)))
            }
        }
    }

    @MainActor private func sendPendingStickerFromPack() async {
        guard let sticker = pendingStickerFromPack else { return }
        defer { pendingStickerFromPack = nil }
        model.messageActionError = nil
        do {
            try await TelegramStickerSending.send(
                sticker,
                service: model.service,
                chatId: message.chatId,
                replyToMessageId: nil,
                topicId: model.openedTopic,
            )
        } catch is CancellationError {
            return
        } catch {
            model.messageActionError = String(localized: .stickerSendFailed(telegramErrorDescription(error)))
        }
    }

    private func openDocument() {
        guard let documentFileId,
              case .messageDocument(let content) = message.content
        else { return }

        if documentTransferPhase == .downloading {
            pauseDocumentDownload(fileId: documentFileId)
            return
        }
        guard documentTransferPhase != .preparingPreview else { return }

        let transferID = UUID()
        let pendingCancellation = documentDownloadCancellationTask
        documentDownloadCancellationTask = nil
        documentTransferID = transferID
        isLoadingDocument = true
        model.messageActionError = nil
        documentTransferPhase = documentPath == nil ? .downloading : .preparingPreview
        Task { @MainActor in
            defer {
                if documentTransferID == transferID {
                    documentTransferID = nil
                    isLoadingDocument = false
                    documentTransferPhase = nil
                }
            }
            do {
                await pendingCancellation?.value
                guard documentTransferID == transferID else { return }
                let resolvedPath: String
                if let documentPath {
                    resolvedPath = documentPath
                } else if let path = await model.localDocumentPath(
                    file: content.document.document,
                    suggestedFileName: content.document.fileName,
                ) {
                    guard documentTransferID == transferID else { return }
                    resolvedPath = path
                    documentPath = path
                } else {
                    guard documentTransferID == transferID else { return }
                    throw TelegramFileTransferError.sourceUnavailable
                }
                if documentTransferPhase != .preparingPreview {
                    documentTransferPhase = .preparingPreview
                }
                documentPreviewURL = try await TelegramDocumentExport.previewURL(
                    sourceURL: URL(filePath: resolvedPath),
                    suggestedFileName: content.document.fileName,
                    mimeType: content.document.mimeType,
                    identifier: String(documentFileId),
                )
            } catch {
                guard !Task.isCancelled, documentTransferID == transferID else { return }
                model.messageActionError = String(localized: .filePreviewFailed(telegramErrorDescription(error)))
            }
        }
    }

    private func pauseDocumentDownload(fileId: Int) {
        documentTransferID = nil
        isLoadingDocument = false
        documentTransferPhase = .paused
        let service = model.service
        documentDownloadCancellationTask = Task {
            _ = try? await service.cancelDownloadFile(
                fileId: fileId,
                onlyIfPending: false,
            )
        }
    }

    private func saveDocument() {
        guard !isLoadingDocument,
              case .messageDocument(let content) = message.content
        else { return }

        let panel = NSSavePanel()
        panel.title = String(localized: .saveFilePanelTitle)
        panel.prompt = String(localized: .saveFilePanelPrompt)
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = TelegramDocumentExport.fileName(content.document.fileName)
        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }

        isLoadingDocument = true
        model.messageActionError = nil
        Task { @MainActor in
            defer { isLoadingDocument = false }
            let resolvedPath: String? =
                if let documentPath {
                    documentPath
                } else {
                    await model.localDocumentCachePath(fileId: content.document.document.id)
                }
            guard let path = resolvedPath else {
                model.messageActionError = String(localized: .fileDownloadFailed)
                return
            }

            do {
                try await TelegramDocumentExport.copyFile(
                    from: URL(filePath: path),
                    to: destinationURL,
                )
            } catch {
                model.messageActionError = String(localized: .fileSaveFailed(telegramErrorDescription(error)))
            }
        }
    }

    /// Resolves the comment thread's discussion group/`messageThreadId` before switching to it -
    /// mirrors iOS's `openComments()`, so there's no empty screen that fills in after the fact.
    private func openComments() {
        guard !isLoadingComments else { return }
        isLoadingComments = true
        commentsErrorMessage = nil

        Task {
            defer { isLoadingComments = false }
            do {
                let thread = try await model.service.getMessageThread(
                    chatId: message.chatId,
                    messageId: message.id,
                )
                let replyCount = message.interactionInfo?.replyInfo?.replyCount ?? 0
                let title = replyCount > 0 ? String(localized: .commentsCount(replyCount)) : String(localized: .commentsTitle)
                await model.openCommentThread(
                    discussionChatId: thread.chatId,
                    messageThreadId: thread.messageThreadId,
                    title: title,
                )
            } catch {
                guard !Task.isCancelled else { return }
                commentsErrorMessage = telegramErrorDescription(error)
            }
        }
    }

    private func activateMessage() {
        if case .messageVideoNote(let content) = message.content {
            player.stop()
            audioPlayer.stop()
            videoNotePlayer.toggle(message: message, content: content, service: model.service)
        } else if case .messageVoiceNote(let content) = message.content, let voicePath {
            Task { await activateVoiceMessage(content: content, path: voicePath) }
        } else if case .messageAudio(let content) = message.content {
            videoNotePlayer.stop()
            player.stop()
            audioPlayer.toggle(
                audio: content.audio,
                messageId: message.id,
                chatId: message.chatId,
                service: model.service,
                playlist: audioPlaylist,
            )
        } else if case .messageDocument = message.content {
            openDocument()
        } else if case .messagePhoto = message.content, photoImage != nil {
            showPhotoPreview = true
        } else if case .messageVideo = message.content {
            videoNotePlayer.stop()
            showVideoPreview = true
        } else if case .messageAnimation = message.content {
            videoNotePlayer.stop()
            showGifPreview = true
        } else if let messageContact {
            let presentation = TelegramContactPresentation(messageContact)
            if presentation.hasTelegramAccount {
                model.navigateToContact(userId: presentation.userId)
            } else {
                model.addContact(presentation)
            }
        } else if let locationPresentation {
            let latitude = locationPresentation.location.latitude
            let longitude = locationPresentation.location.longitude
            guard let url = URL(string: "http://maps.apple.com/?ll=\(latitude),\(longitude)") else { return }
            NSWorkspace.shared.open(url)
        }
    }

    private func activateVoiceMessage(content: MessageVoiceNote, path: String) async {
        let presentation = TelegramVoiceNotePresentation(message: message, content: content)
        if presentation.shouldOpenMessageContent {
            if model.openedViewOnceVoiceNoteMessageIds.contains(message.id) {
                guard player.currentFileId == content.voiceNote.voice.id else { return }
            } else {
                guard model.openingViewOnceVoiceNoteMessageIds.insert(message.id).inserted else { return }
                defer { model.openingViewOnceVoiceNoteMessageIds.remove(message.id) }
                do {
                    _ = try await model.service.openMessageContent(chatId: message.chatId, messageId: message.id)
                    guard !Task.isCancelled else { return }
                    model.openedViewOnceVoiceNoteMessageIds.insert(message.id)
                } catch {
                    guard !Task.isCancelled else { return }
                    model.messageActionError =
                        String(localized: .voiceMessageOpenFailed(telegramErrorDescription(error)))
                    return
                }
            }
        }
        videoNotePlayer.stop()
        audioPlayer.stop()
        player.toggle(
            fileId: content.voiceNote.voice.id,
            path: path,
            duration: content.voiceNote.duration,
            allowsSeeking: presentation.allowsSeeking,
        )
    }
}

@MainActor func macMessageAccessibilityDescription(
    model: MacSessionModel,
    message: Message,
    lastReadOutboxMessageId: Int64,
    voicePlayer: MacVoicePlayer,
    audioPlayer: TelegramAudioPlayer,
) -> String {
    var parts = [String]()
    if let forwardedFrom = model.messageForwardedFrom[message.id] {
        parts.append(String(localized: .messageForwardedFromName(forwardedFrom)))
    }
    if let replyContext = model.messageReplyContexts[message.id] {
        parts.append(String(localized: .messageReplyingTo(replyContext.senderName)))
    }

    let translatedText = model.translationShownMessageIds.contains(message.id)
        ? model.messageTranslations[message.id]?.text
        : nil
    let contentDescription = translatedText?.isEmpty == false
        ? translatedText!
        : telegramMessageContentDescription(message)
    let displayedText = model.messageServiceDescriptions[message.id] ?? contentDescription
    if TelegramServiceMessage.isServiceMessage(message.content) {
        parts.append(displayedText)
    } else {
        if message.isOutgoing {
            parts.append(String(localized: .messageSenderYou))
        } else if let senderName = model.cachedSenderName(for: message) {
            parts.append(senderName)
        }
        parts.append(displayedText)
    }

    if let editStatus = telegramMessageEditStatus(message) {
        parts.append(editStatus)
    }
    if translatedText?.isEmpty == false {
        parts.append(String(localized: .messageTranslated))
    }
    parts.append(telegramMessageDateDescription(message.date))
    if let status = telegramMessageDeliveryStatus(
        message,
        lastReadOutboxMessageId: lastReadOutboxMessageId,
    ) {
        parts.append(status)
    }
    if let viewCount = telegramMessageViewCountDescription(message) {
        parts.append(viewCount)
    }
    if case .messageVoiceNote(let content) = message.content {
        if message.selfDestructType == .messageSelfDestructTypeImmediately {
            parts.append(String(localized: .videoMessageViewOnce))
        }
        let elapsed = voicePlayer.currentFileId == content.voiceNote.voice.id
            ? voicePlayer.currentTime
            : 0
        parts.append(telegramVoicePlaybackDescription(
            duration: content.voiceNote.duration,
            elapsed: elapsed,
        ))
    }
    if case .messageVideoNote(let content) = message.content {
        parts.append(TelegramVideoNotePresentation(
            content,
            isOutgoing: message.isOutgoing,
        ).accessibilityDetails)
    }
    if case .messageAudio(let content) = message.content {
        let elapsed = audioPlayer.currentFileId == content.audio.audio.id
            ? audioPlayer.currentTime
            : 0
        // The duration is already in the content description ("duration 2:56").
        parts.append(String(localized: .messagePlayed(telegramSpokenDuration(elapsed))))
        if audioPlayer.currentFileId == content.audio.audio.id {
            if audioPlayer.isDownloadingFile {
                parts.append(String(localized: .messageStateDownloading))
            } else if audioPlayer.isBuffering {
                parts.append(String(localized: .messageStateBuffering))
            }
            if let playbackError = audioPlayer.playbackError {
                parts.append(playbackError)
            }
        }
    }
    if let replyContext = model.messageReplyContexts[message.id] {
        parts.append(String(localized: .messageQuotedMessage(replyContext.quotedText)))
    }
    return parts.joined(separator: ", ")
}

private extension View {
    func macModified(
        @ViewBuilder _ transform: (Self) -> some View,
    ) -> some View {
        transform(self)
    }
}

func macMessageText(_ message: Message) -> String {
    telegramMessageContentDescription(message)
}

func copyableMessageText(_ message: Message) -> String? {
    switch message.content {
    case .messageText(let content): content.text.text.isEmpty ? nil : content.text.text
    case .messagePhoto(let content): content.caption.text.isEmpty ? nil : content.caption.text
    case .messageVideo(let content): content.caption.text.isEmpty ? nil : content.caption.text
    case .messageAnimation(let content): content.caption.text.isEmpty ? nil : content.caption.text
    case .messageVoiceNote(let content): content.caption.text.isEmpty ? nil : content.caption.text
    case .messageAudio(let content): content.caption.text.isEmpty ? nil : content.caption.text
    case .messageDocument(let content): content.caption.text.isEmpty ? nil : content.caption.text
    default: nil
    }
}

func editableMessageText(_ message: Message) -> String? {
    switch message.content {
    case .messageText(let content): content.text.text
    case .messagePhoto(let content): content.caption.text
    case .messageVideo(let content): content.caption.text
    case .messageAnimation(let content): content.caption.text
    case .messageVoiceNote(let content): content.caption.text
    case .messageAudio(let content): content.caption.text
    case .messageDocument(let content): content.caption.text
    default: nil
    }
}
