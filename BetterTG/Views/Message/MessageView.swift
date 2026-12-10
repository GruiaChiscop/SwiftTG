// MessageView.swift

import SwiftUI
import TDLibKit

struct MessageView: View {
    // MARK: Internal

    let customMessage: CustomMessage
    let previousMessage: CustomMessage?
    let nextMessage: CustomMessage?
    let messageAccessibilityFocused: AccessibilityFocusState<Int64?>.Binding

    @Environment(ChatVM.self) var chatVM
    @Environment(\.telegramBubbleCornerRadius) var bubbleCornerRadius
    @Environment(\.openURL) var openURL
    @Environment(\.messageAccessibilitySink) private var accessibilitySink
    @State var shownAlbum: CustomMessageAlbum?
    @State var media = Media.shared
    @State var audioPlayer = TelegramAudioPlayer.shared
    @State var videoNotePlayer = TelegramVideoNotePlayer.shared
    @State var voiceNoteLocalPath: String?
    @State var showDeleteOptions = false
    @State var showReactionOptions = false
    @State var showReactionDetails = false
    @State var showsFullMessageText = false
    @State var isLoadingComments = false
    @State var resolvedComments: TelegramResolvedCommentsThread?
    @State var commentsErrorMessage: String?
    @State var isSavingDocument = false
    @State var isSavingGif = false
    @State var isAddingContact = false
    @State var documentTransferStatus: MessageDocumentTransferStatus?
    /// How much of this message's file has uploaded while it's still sending.
    @State var uploadPercent: Int?
    @State var documentPreviewRequest = 0
    @State var selectedStickerPack: TelegramStickerPackReference?
    @State var pendingStickerFromPack: Sticker?
    @State var stickerToEdit: Sticker?
    @State var showsCameraPermissionAlert = false
    @State var showsMicrophonePermissionAlert = false
    @State var showsConferenceJoinError = false
    @State var reportRequest: TelegramReportRequest?
    @State var accessibilityPlaybackElapsed = 0
    @State var accessibilityStatePrefix: String?
    @State var freezesAccessibilityPlaybackState = false
    /// VoiceOver focus on the cell-owned message element (`MessageAccessibilityModel.onFocusChange`).
    @State var isCellMessageFocused = false

    var accessibilityDescription: String {
        let playbackState = customMessage.messageVoiceNote != nil
            ? liveAccessibilityStatePrefix
            : accessibilityStatePrefix
        var parts = [String]()
        if case .messageReplyToMessage = customMessage.message.replyTo {
            parts.append(
                customMessage.replySpokenSenderName.map { String(localized: .messageReplyingTo($0)) }
                    ?? String(localized: .messageReplyingToMessage),
            )
        }
        let translatedText = customMessage.showsTranslation ? customMessage.translatedText?.text : nil
        if let serviceMessageText = customMessage.serviceMessageText {
            parts.append(serviceMessageText)
        } else {
            let sender = accessibilitySenderPrefix
            if customMessage.album.isEmpty {
                let typed: TelegramTypedContent?
                if let voiceNote = customMessage.messageVoiceNote {
                    let presentation = TelegramVoiceNotePresentation(
                        message: customMessage.message,
                        content: voiceNote,
                    )
                    let caption = translatedText?.isEmpty == false ? translatedText! : voiceNote.caption.text
                    var details = telegramSpokenDuration(presentation.duration)
                    if presentation.isViewOnce {
                        details = String(localized: .voiceMessageViewOnce(details))
                    }
                    if !caption.isEmpty {
                        details = String(localized: .contentWithDetail(details, caption))
                    }
                    typed = TelegramTypedContent(kind: .voiceMessage, detail: details, detailStyle: .comma)
                } else if translatedText?.isEmpty == false {
                    // A translated caption replaces the whole description, read as plain text.
                    typed = nil
                } else {
                    typed = telegramTypedContent(customMessage.message.content)
                }
                if let typed {
                    parts.append(typed.description(owner: contentOwner))
                } else {
                    let content = translatedText?.isEmpty == false
                        ? translatedText!
                        : telegramMessageContentDescription(customMessage.message)
                    parts.append(sender.map { String(localized: .messageSenderAndContent($0, content)) } ?? content)
                }
            } else {
                parts.append(
                    TelegramTypedContent(kind: .album(itemCount: customMessage.album.count))
                        .description(owner: contentOwner),
                )
                let caption = translatedText?.isEmpty == false ? translatedText : customMessage.formattedText?.text
                if let caption, !caption.isEmpty {
                    parts.append(caption)
                }
            }
        }
        if let editStatus = telegramMessageEditStatus(customMessage.message) {
            parts.append(editStatus)
        }
        if translatedText?.isEmpty == false {
            parts.append(String(localized: .messageTranslated))
        }
        parts.append(contentsOf: accessibilityMessageMetadataSuffix)
        if customMessage.messageVoiceNote != nil {
            parts.append(String(localized: .messagePlayed(telegramSpokenDuration(accessibilityPlaybackElapsed))))
        }
        if let videoNote = customMessage.messageVideoNote {
            parts.append(TelegramVideoNotePresentation(
                videoNote,
                isOutgoing: customMessage.message.isOutgoing,
            ).accessibilityDetails)
        }
        if let messageAudio = customMessage.messageAudio {
            // The duration is already read near the start ("duration 2:56"); only the progress
            // is added here, as voice notes do. Buffering replaces "Playing" in the prefix.
            parts.append(String(localized: .messagePlayed(telegramSpokenDuration(accessibilityPlaybackElapsed))))
            if audioPlayer.currentFileId == messageAudio.audio.audio.id {
                if let playbackError = audioPlayer.playbackError {
                    parts.append(playbackError)
                }
            }
        }
        if let quotedMessageExcerpt {
            parts.append(String(localized: .messageQuotedMessage(quotedMessageExcerpt)))
        }
        var description = parts.joined(separator: ", ")
        if let forwardedFrom = customMessage.forwardedFrom {
            description = String(localized: .messageForwardedFrom(forwardedFrom, description))
        }
        if let playbackState {
            description = String(localized: .messageStatePrefix(playbackState, description))
        }
        return description
    }

    /// Type-erased because `body`'s real underlying type - the deeply nested chain of
    /// conditionals below (poll/checklist/document/photo/etc., each an independent `if`) -
    /// compiles to an enormous nested `_ConditionalContent<A, B>` generic type. Instruments
    /// (Time Profiler) showed the *first* evaluation of that type in a process spending over a
    /// second in `swift_buildDemanglingForMetadata`/`NodePrinter`/generic-requirement-checking
    /// machinery just resolving its metadata - a known Swift/SwiftUI cost that scales with how
    /// many conditional branches a view's body has. `AnyView` caps that: the runtime only ever
    /// needs metadata for `AnyView` itself (common, already resolved everywhere), not for this
    /// view's actual sprawling generic shape.
    var body: some View {
        AnyView(
            messageBody
                .onChange(of: accessibilitySink.map { _ in cellAccessibilityModel.signature }, initial: true) {
                    accessibilitySink?.onModel?(cellAccessibilityModel)
                }
                .background {
                    if !uploadFiles.isEmpty {
                        MessageUploadProgressObserver(messageFiles: uploadFiles, service: chatVM.service) {
                            uploadPercent = $0
                        }
                    }
                },
        )
    }

    func openAlbum(albumMessage: Message?) {
        if customMessage.album.isEmpty {
            shownAlbum = .init(
                photos: [customMessage.message],
                selection: customMessage.message.id,
            )
        } else if let albumMessage {
            shownAlbum = .init(photos: customMessage.album, selection: albumMessage.id)
        } else if let first = customMessage.album.first {
            shownAlbum = .init(photos: customMessage.album, selection: first.id)
        }
    }

    func plainText(from message: Message) -> String {
        telegramMessageContentDescription(message)
    }

    // MARK: Private

    // The row also contains Speed and Seek. Its focus cannot tell us whether
    // VoiceOver is reading the message description or one of those controls.
    @AccessibilityFocusState private var isVoiceDescriptionFocused: Bool

    /// Gates the Skip Back/Forward/Playback Speed/Seek accessibility children - "loaded", not
    /// "playing", matching `MessageVoiceNoteView`'s own (identically-named) property: pausing
    /// shouldn't hide these, only switching to a different note (or this one finishing) should.
    /// Also guards against seeking/adjusting whatever else happens to be loaded in the shared
    /// player when this note isn't actually the current one.
    private var isCurrentVoiceNoteActive: Bool {
        guard customMessage.messageVoiceNote != nil,
              let voiceNoteLocalPath, !voiceNoteLocalPath.isEmpty
        else { return false }
        return media.savedMediaPath == voiceNoteLocalPath
    }

    private var liveAccessibilityPlaybackElapsed: Int {
        if customMessage.messageVoiceNote != nil,
           media.savedMediaPath == voiceNoteLocalPath
        {
            return Int(media.currentTime)
        }
        if let messageAudio = customMessage.messageAudio,
           audioPlayer.currentFileId == messageAudio.audio.audio.id
        {
            return audioPlayer.currentTime
        }
        return 0
    }

    private var liveAccessibilityStatePrefix: String? {
        if customMessage.messageVoiceNote != nil {
            if media.savedMediaPath == voiceNoteLocalPath, media.isPlaying {
                return String(localized: .messageStatePlaying)
            }
            if voiceNoteLocalPath == nil {
                return String(localized: .messageStateDownloading)
            }
        }
        if let messageAudio = customMessage.messageAudio,
           audioPlayer.currentFileId == messageAudio.audio.audio.id
        {
            if audioPlayer.isDownloadingFile {
                return String(localized: .messageStateDownloading)
            }
            if audioPlayer.isBuffering {
                return String(localized: .messageStateBuffering)
            }
            if audioPlayer.isPlaying {
                return String(localized: .messageStatePlaying)
            }
        }
        if let messageVideoNote = customMessage.messageVideoNote,
           videoNotePlayer.currentFileId == messageVideoNote.videoNote.video.id
        {
            if videoNotePlayer.isPlaying {
                return String(localized: .messageStatePlaying)
            }
            if videoNotePlayer.isLoading {
                return String(localized: .messageStateDownloading)
            }
        }
        switch documentTransferStatus {
        case .downloading:
            return String(localized: .messageStateDownloading)
        case .preparingPreview:
            return String(localized: .messageStatePreparingPreview)
        case .idle, nil:
            break
        }
        return nil
    }

    /// A channel post (or an anonymous "as the group" admin post) has no `User` sender at all, so
    /// falling back straight to "Unknown" there was wrong for every such message - fall back to the
    /// sender chat's own title instead, matching how macOS resolves the same case.
    private var channelOrGroupAwareSenderName: String {
        visualSenderName ?? String(localized: .commonUnknown)
    }

    private var visualSenderName: String? {
        customMessage.senderUser.map(telegramUserDisplayName)
            ?? customMessage.senderChatTitle
    }

    private var showsVisualSenderName: Bool {
        chatVM.customChat.showsMessageSender
            && !customMessage.message.isOutgoing
            && customMessage.serviceMessageText == nil
    }

    private var isStickerMessage: Bool {
        customMessage.messageSticker != nil
    }

    /// Mirrors Telegram-iOS's own grouping rule for consecutive same-sender messages
    /// (`ChatMessageBubbleItemNode` groups by sender and calendar day before deciding neighbors).
    private func isGrouped(with other: CustomMessage?) -> Bool {
        guard let other,
              customMessage.serviceMessageText == nil,
              other.serviceMessageText == nil,
              customMessage.message.senderId == other.message.senderId
        else { return false }
        return Calendar.autoupdatingCurrent.isDate(customMessage.date, inSameDayAs: other.date)
    }

    /// Mirrors Telegram-iOS's `messageBubbleArguments` (`ChatMessageBubbleImages.swift`): a
    /// message grouped with a neighbor gets a smaller radius on the corner nearest that
    /// neighbor, on this bubble's outer edge (the avatar side for an incoming message, the
    /// trailing edge for an outgoing one) - so a consecutive run reads as one connected shape
    /// instead of separate pills. Telegram's own default ratio (16pt main / 8pt auxiliary) is
    /// exactly half; below 10pt it skips the reduction entirely rather than shrinking further.
    private var bubbleCornerShape: UnevenRoundedRectangle {
        let minRadius = bubbleCornerRadius >= 10 ? bubbleCornerRadius / 2 : bubbleCornerRadius
        let outerTop = isGrouped(with: previousMessage) ? minRadius : bubbleCornerRadius
        let outerBottom = isGrouped(with: nextMessage) ? minRadius : bubbleCornerRadius
        let isOutgoing = customMessage.message.isOutgoing
        return .rect(
            topLeadingRadius: isOutgoing ? bubbleCornerRadius : outerTop,
            bottomLeadingRadius: isOutgoing ? bubbleCornerRadius : outerBottom,
            bottomTrailingRadius: isOutgoing ? outerBottom : bubbleCornerRadius,
            topTrailingRadius: isOutgoing ? outerTop : bubbleCornerRadius,
        )
    }

    private var isPollMessage: Bool {
        customMessage.messagePoll != nil
    }

    private var isChecklistMessage: Bool {
        customMessage.messageChecklist != nil
    }

    /// This device's own live-location message while it's still being updated. It renders its own
    /// "Stop Sharing" button, so - like a poll's option buttons - it must stay out of the flattened
    /// message accessibility element or VoiceOver can't reach that button.
    private var isActiveOutgoingLiveLocation: Bool {
        guard case .messageLiveLocation = customMessage.message.content else { return false }
        return TelegramLiveLocationManager.shared.activeShares[customMessage.id] != nil
    }

    private var hasInlineVisualMetadata: Bool {
        if customMessage.messageCall != nil || customMessage.messageGroupCall != nil {
            return true
        }
        guard let formattedText = customMessage.formattedText else { return false }
        return !formattedText.text.isEmpty
    }

    private var displayedFormattedText: FormattedText? {
        customMessage.showsTranslation
            ? (customMessage.translatedText ?? customMessage.formattedText)
            : customMessage.formattedText
    }

    private var messageBubbleColor: Color {
        if chatVM.highlightedMessageId == customMessage.id {
            return Color.white.opacity(0.5)
        }
        if customMessage.serviceMessageText != nil {
            return Color.gray6.opacity(0.75)
        }
        return customMessage.message.isOutgoing
            ? Color.accentColor.opacity(0.85)
            : Color.gray6
    }

    private var textLinks: [TelegramTextLink] {
        guard let formattedText = customMessage.formattedText else { return [] }
        return TelegramTextFormatting.links(in: formattedText)
    }

    private var linkPreview: LinkPreview? {
        telegramMessageLinkPreview(customMessage.message)
    }

    private var linkPreviewPresentation: TelegramLinkPreviewPresentation? {
        linkPreview.map(TelegramLinkPreviewPresentation.init)
    }

    /// The text link the link preview card belongs to, so the two share one accessibility action.
    /// Telegram's preview URL can differ cosmetically from the URL in the text (http vs https,
    /// "www.", a trailing slash, a fragment), which used to leave one action for the text link and
    /// a second one for the card.
    private var previewTextLinkID: TelegramTextLink.ID? {
        guard let destination = linkPreviewPresentation?.url else { return nil }
        return textLinks.first { accessibilityURLsMatch($0.url, destination) }?.id
    }

    /// The link preview card when no link in the text points to it, so it needs its own action.
    private var separatePreviewAccessibilityLink: TelegramLinkPreviewPresentation? {
        guard let presentation = linkPreviewPresentation, presentation.url != nil, previewTextLinkID == nil
        else { return nil }
        return presentation
    }

    /// Looser than `telegramURLsReferToSameResource` (which the composer relies on): only decides
    /// whether a text link and the preview card are the same link for VoiceOver's actions.
    private func accessibilityURLsMatch(_ lhs: URL, _ rhs: URL) -> Bool {
        func normalized(_ url: URL) -> String? {
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  var host = components.host?.lowercased()
            else { return nil }
            if host.hasPrefix("www.") {
                host.removeFirst(4)
            }
            var path = components.path
            while path.hasSuffix("/") {
                path.removeLast()
            }
            return host + path + (components.query.map { "?\($0)" } ?? "")
        }
        guard let lhs = normalized(lhs), let rhs = normalized(rhs) else { return false }
        return lhs == rhs
    }

    /// True only for voice notes, which are the one case that genuinely needs sibling accessibility
    /// elements (Playback Speed, Seek) alongside the message description - VoiceOver's adjustable
    /// seek gesture and the Speed button's own displayed value both require a distinct element, not
    /// just an action. Links and reactions used to force this same grouped/virtual-children
    /// treatment just to stay reachable, but `messageAccessibilityElement`'s `.accessibilityActions`
    /// reaches them just as well without adding extra swipe stops - see its call sites.
    ///
    /// Stays `true` for the whole message lifetime, not just while playing - so the message stays
    /// `.contain` (several children possible) throughout rather than flipping between that and
    /// `.ignore` (one flat element) whenever playback starts/stops. Only the *count* of children
    /// changes (Speed/Seek appear/disappear, still gated on `isCurrentVoiceNoteActive` below), never
    /// the container type itself - VoiceOver was landing on the last child instead of keeping focus
    /// on the row whenever that type itself flipped.
    private var hasAccessibilityGroup: Bool {
        customMessage.messageVoiceNote != nil
    }

    private var audioPlaylist: [TelegramAudioPlaylistItem] {
        chatVM.audioPlaylist
    }

    /// Photos, videos and albums open from the message's default activation.
    private var hasOpenableMedia: Bool {
        customMessage.messagePhoto != nil || customMessage.messageVideo != nil || !customMessage.album.isEmpty
    }

    /// Includes the real destination host when it differs from the displayed text - the same
    /// anti-phishing cue `TelegramTextFormatting.accessibilityDestination` gives sighted users. The
    /// link preview card's title follows when the card belongs to this link.
    private func accessibilityLinkActionTitle(for link: TelegramTextLink) -> String {
        var title = link.displayedText
        if let destination = TelegramTextFormatting.accessibilityDestination(for: link) {
            title = String(localized: .messageLinkWithDestination(title, destination))
        }
        if link.id == previewTextLinkID, let previewTitle = linkPreviewPresentation?.spokenTitle,
           !previewTitle.isEmpty
        {
            title = String(localized: .messageLinkWithPreview(title, previewTitle))
        }
        return title
    }

    private var quotedMessageExcerpt: String? {
        guard case .messageReplyToMessage(let reply) = customMessage.message.replyTo else { return nil }
        if let quote = reply.quote?.text.text, !quote.isEmpty {
            return telegramQuotedMessageExcerpt(quote)
        }
        if let replyToMessage = customMessage.replyToMessage {
            return telegramQuotedMessageExcerpt(plainText(from: replyToMessage))
        }
        if let content = reply.content {
            return telegramQuotedMessageExcerpt(telegramMessageContentDescription(content))
        }
        return nil
    }

    private var canNavigateToForwardOrigin: Bool {
        guard let origin = customMessage.message.forwardInfo?.origin else { return false }
        if case .messageOriginHiddenUser = origin {
            return false
        }
        return true
    }

    private var hasNavigableReply: Bool {
        guard case .messageReplyToMessage(let reply) = customMessage.message.replyTo else { return false }
        return reply.messageId != 0
    }

    /// Shared by every accessibility description below so there's one place to change. Channel
    /// posts other than your own get no prefix: they're all posted as the channel.
    private var accessibilitySenderPrefix: String? {
        if customMessage.message.isOutgoing {
            return String(localized: .messageYours)
        }
        switch chatVM.customChat.kind {
        case .privateChat, .bot:
            return String(localized: .messageFromSomeone)
        case .group:
            return String(localized: .messageFrom(channelOrGroupAwareSenderName))
        case .channel:
            return nil
        }
    }

    /// Whose typed content this is, for `TelegramTypedContent`: mirrors
    /// `accessibilitySenderPrefix` (channel posts other than yours have no owner either).
    private var contentOwner: TelegramContentOwner {
        if customMessage.message.isOutgoing {
            return .own
        }
        if case .group = chatVM.customChat.kind {
            return .sender(channelOrGroupAwareSenderName)
        }
        return .none
    }

    /// The date/delivery-status/view-count tail every accessibility description ends with. Pulled
    /// out so `accessibilityDescription`, `pollAccessibilityContextDescription`, and
    /// `checklistAccessibilityContextDescription` compute it identically instead of each keeping
    /// its own copy that could quietly drift out of sync.
    private var accessibilityMessageMetadataSuffix: [String] {
        var parts = [telegramMessageDateDescription(customMessage.message.date)]
        if let status = telegramMessageDeliveryStatus(
            customMessage.message,
            lastReadOutboxMessageId: chatVM.customChat.lastReadOutboxMessageId,
            uploadPercent: uploadFiles.isEmpty ? nil : uploadPercent,
        ) {
            parts.append(status)
        }
        if let viewCount = telegramMessageViewCountDescription(customMessage.message) {
            parts.append(viewCount)
        }
        return parts
    }

    private var pollAccessibilityContextDescription: String {
        var parts = [String]()
        if let messagePoll = customMessage.messagePoll {
            let poll = messagePoll.poll
            parts.append(TelegramTypedContent(kind: poll.type.isQuiz ? .quiz : .poll).description(owner: contentOwner))
            parts += TelegramPollPresentation(messagePoll).typeQualifiers
            parts.append(poll.question.text)
        }
        parts.append(contentsOf: accessibilityMessageMetadataSuffix)
        return parts.joined(separator: ", ")
    }

    private var checklistAccessibilityContextDescription: String {
        var parts = [String]()
        if let messageChecklist = customMessage.messageChecklist {
            parts.append(TelegramChecklistPresentation(messageChecklist).typedContent.description(owner: contentOwner))
        }
        parts.append(contentsOf: accessibilityMessageMetadataSuffix)
        return parts.joined(separator: ", ")
    }

    private var visualMessageMetadataText: AttributedString {
        telegramAttributedString(from: visualMessageMetadataNSText)
    }

    /// Also handed to `MessageTextView` as-is, so the preview decision measures the exact string
    /// it draws.
    private var visualMessageMetadataNSText: NSAttributedString {
        var value = " "
        if telegramMessageEditStatus(customMessage.message) != nil {
            value += String(localized: .messageMetadataEdited) + " "
        }
        if let viewCount = telegramMessageViewCountDescription(customMessage.message) {
            value += "\(viewCount) "
        }
        value += chatVM.dateFormatter.string(from: customMessage.date)
        if let visualDeliveryStatusGlyph {
            value += " \(visualDeliveryStatusGlyph)"
        }
        return NSAttributedString(
            string: value,
            attributes: [
                .font: MessageLayoutMetrics.metadataFont,
                // Readable on both bubbles in light and dark mode: incoming bubbles are gray6.
                .foregroundColor: customMessage.message.isOutgoing
                    ? UIColor.white.withAlphaComponent(0.7)
                    : UIColor.secondaryLabel,
            ],
        )
    }

    /// The files being uploaded for this message while it's still sending - only then is their
    /// progress followed. An album uploads all its photos and videos before any of them is sent,
    /// so its progress covers every one of them.
    private var uploadFiles: [File] {
        guard customMessage.message.isOutgoing,
              case .messageSendingStatePending = customMessage.message.sendingState
        else { return [] }
        let messages = customMessage.album.isEmpty ? [customMessage.message] : customMessage.album
        return messages.compactMap { telegramUploadFile(of: $0.content) }
    }

    private var visualDeliveryStatusGlyph: String? {
        guard customMessage.message.isOutgoing else { return nil }
        switch customMessage.message.sendingState {
        case .messageSendingStatePending:
            if let uploadPercent {
                return "◷ " + (Double(uploadPercent) / 100).formatted(.percent)
            }
            return "◷"
        case .messageSendingStateFailed:
            return "⚠︎"
        case nil:
            return customMessage.id <= chatVM.customChat.lastReadOutboxMessageId ? "✓✓" : "✓"
        }
    }

    /// One pre-erased `AnyView` per piece of the message's leading content column, combined via
    /// `ForEach` in `messageBody` instead of a chain of `if`/`else if` statements - see that
    /// property's doc comment for why.
    private var contentColumnPieces: [AnyView] {
        var pieces = [AnyView]()

        if showsVisualSenderName, let visualSenderName {
            pieces.append(AnyView(
                Text(visualSenderName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                    .lineLimit(1)
                    .padding(.horizontal, MessageLayoutMetrics.textHorizontalPadding)
                    .padding(.top, 6)
                    .accessibilityHidden(true),
            ))
        }

        if let forwardedFrom = customMessage.forwardedFrom {
            pieces.append(AnyView(
                ForwardedFromView(
                    name: forwardedFrom,
                    onTap: canNavigateToForwardOrigin
                        ? { chatVM.navigateToForwardOrigin(from: customMessage.message) }
                        : nil,
                ),
            ))
        }

        if customMessage.replySenderName != nil, customMessage.replyToMessage != nil {
            pieces.append(AnyView(
                ReplyMessageView(
                    customMessage: customMessage,
                    type: .replied,
                    onTap: { chatVM.navigateToRepliedMessage(from: customMessage.message) },
                ),
            ))
        }

        pieces.append(contentSection)

        if let linkPreview, linkPreview.showAboveText {
            pieces.append(AnyView(
                TelegramLinkPreviewView(preview: linkPreview, service: chatVM.service)
                    .padding(.horizontal, 8)
                    .padding(.top, 8),
            ))
        }

        if let formattedText = displayedFormattedText, !formattedText.text.isEmpty {
            pieces.append(AnyView(
                VStack(alignment: .leading, spacing: 2) {
                    MessageTextView(
                        customMessage: customMessage,
                        formattedText: formattedText,
                        trailingText: visualMessageMetadataNSText,
                        showFullText: { showsFullMessageText = true },
                    )
                    if customMessage.showsTranslation {
                        Text(.messageTranslated)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, MessageLayoutMetrics.textHorizontalPadding)
                .padding(.vertical, MessageLayoutMetrics.textVerticalPadding)
                .padding(
                    .top,
                    customMessage.replySenderName != nil && customMessage.replyToMessage != nil
                        || customMessage.forwardedFrom != nil ? -MessageLayoutMetrics.textVerticalPadding : 0,
                ),
            ))
        }

        if let linkPreview, !linkPreview.showAboveText {
            pieces.append(AnyView(
                TelegramLinkPreviewView(preview: linkPreview, service: chatVM.service)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8),
            ))
        }

        if chatVM.customChat.kind == .channel, let replyInfo = customMessage.message.interactionInfo?.replyInfo {
            pieces.append(AnyView(
                TelegramCommentsBar(replyCount: replyInfo.replyCount, isLoading: isLoadingComments) {
                    openComments()
                },
            ))
        }

        return pieces
    }

    /// The poll/checklist/media-or-document switch, pre-erased - see `contentColumnPieces`.
    private var contentSection: AnyView {
        if let messageCall = customMessage.messageCall {
            return AnyView(
                MessageCallView(
                    presentation: TelegramCallMessagePresentation(
                        content: messageCall,
                        isOutgoing: customMessage.message.isOutgoing,
                    ),
                    dateText: chatVM.dateFormatter.string(from: customMessage.date),
                ),
            )
        }
        if let messageGroupCall = customMessage.messageGroupCall {
            return AnyView(
                MessageGroupCallView(
                    content: messageGroupCall,
                    isOutgoing: customMessage.message.isOutgoing,
                    messageDate: customMessage.message.date,
                    dateText: chatVM.dateFormatter.string(from: customMessage.date),
                ),
            )
        }
        if let messagePoll = customMessage.messagePoll {
            return AnyView(
                TelegramPollView(
                    content: messagePoll,
                    message: customMessage.message,
                    service: chatVM.service,
                ) {
                    cellOwnableHeader(
                        Text(messagePoll.poll.question.text)
                            .accessibilityIdentifier("message-\(customMessage.id)")
                            .accessibilityLabel(pollAccessibilityContextDescription)
                            .accessibilityActions {
                                messageAccessibilityActions
                            },
                    )
                },
            )
        }
        if let messageChecklist = customMessage.messageChecklist {
            return AnyView(
                TelegramChecklistView(
                    content: messageChecklist,
                    message: customMessage.message,
                    canMarkTasksAsDone: customMessage.properties.canMarkTasksAsDone,
                    service: chatVM.service,
                ) {
                    cellOwnableHeader(
                        Text(messageChecklist.list.title.text)
                            .accessibilityIdentifier("message-\(customMessage.id)")
                            .accessibilityLabel(checklistAccessibilityContextDescription)
                            .accessibilityActions {
                                messageAccessibilityActions
                            },
                    )
                },
            )
        }
        if isActiveOutgoingLiveLocation, let presentation = customMessage.locationPresentation {
            return AnyView(
                MessageLocationView(
                    presentation: presentation,
                    messageId: customMessage.id,
                    accessibilityContext: accessibilityDescription,
                    onTap: activateLocation,
                    accessibilityActions: { messageAccessibilityActions },
                    hidesMessageElement: accessibilitySink != nil,
                    onMessageElementFrame: { accessibilitySink?.onMessageFrame?($0) },
                ),
            )
        }
        if customMessage.messageDocument != nil
            || customMessage.messagePhoto != nil
            || customMessage.messageVideo != nil
            || customMessage.messageVideoNote != nil
            || customMessage.messageVoiceNote != nil
            || customMessage.messageAudio != nil
            || customMessage.messageSticker != nil
            || customMessage.messageContact != nil
            || customMessage.locationPresentation != nil
            || !customMessage.album.isEmpty
        {
            return AnyView(
                MessageContentView(
                    customMessage: customMessage,
                    audioPlaylist: audioPlaylist,
                    service: chatVM.service,
                    onMediaTap: openAlbum,
                    onContactTap: activateContact,
                    onLocationTap: activateLocation,
                    onVoiceNoteToggle: {
                        guard let content = customMessage.messageVoiceNote else { return }
                        toggleVoiceMessage(content)
                    },
                    onVoiceNoteLocalPathResolved: { voiceNoteLocalPath = $0 },
                    onDocumentTransferStatusChange: { documentTransferStatus = $0 },
                    documentPreviewRequest: documentPreviewRequest,
                ),
            )
        }
        return AnyView(EmptyView())
    }

    /// Pre-erased for the same reason as `contentColumnPieces` - `.modify { if hasAccessibilityGroup
    /// { ... } else { $0 } }` would otherwise wrap the *entire* row (already simple now, but a real
    /// type) in another `_ConditionalContent`, which is exactly the pattern that made `body` slow
    /// to begin with.
    private var accessibilityGroupedRow: AnyView {
        guard customMessage.messageVoiceNote != nil else { return AnyView(row) }
        return AnyView(row.accessibilityRepresentation {
            VStack {
                if accessibilitySink == nil {
                    messageAccessibilityGroupContents
                } else {
                    // The cell owns the description and reactions; only the playback controls
                    // stay here.
                    voiceNotePlaybackControls
                }
            }
            .accessibilityElement(children: .contain)
        })
    }

    /// Pre-erased for the same reason as `accessibilityGroupedRow`.
    private var mainColumn: AnyView {
        let column = MessageColumnLayout(spacing: 1) {
            ForEach(Array(contentColumnPieces.enumerated()), id: \.offset) { _, piece in
                piece
            }

            // Telegram keeps the time on the bubble's last row: beside the reactions when the time
            // would otherwise have a row of its own, and reactions below a time drawn in the text
            // or over a picture.
            let timeHasOwnRow = !hasInlineVisualMetadata
                && !MessageLayoutMeasurer.showsMetadataOverMedia(customMessage)
            if !messageReactions.isEmpty, timeHasOwnRow {
                reactionsPiece(reservesMetadata: true)
                metadataBesideReactions
            } else {
                if !hasInlineVisualMetadata {
                    standaloneVisualMessageMetadata
                }
                if !messageReactions.isEmpty {
                    reactionsPiece(reservesMetadata: false)
                }
            }
        }
        .background {
            if !isStickerMessage {
                messageBubbleColor
            }
        }
        // A sticker has no bubble; clipping it would cut its corners.
        .clipShape(isStickerMessage ? AnyShape(.rect) : AnyShape(bubbleCornerShape))
        .contextMenu {
            messageContextMenu
        }
        // No `.accessibilityHidden(hasAccessibilityGroup)` here: `false` on this container
        // overrode every `.accessibilityHidden(true)` inside the bubble (the poll's type line and
        // the visual date were read). Voice notes don't need it - `accessibilityGroupedRow`'s
        // representation already replaces the whole row's accessibility tree.

        if customMessage.messageCall != nil, callPeer != nil {
            return AnyView(messageAccessibilityElement(
                Button(action: startCallBack) {
                    column
                }
                .buttonStyle(.plain),
            ))
        }
        if customMessage.messageGroupCall != nil {
            return AnyView(messageAccessibilityElement(
                Button(action: openConferenceCall) {
                    column
                }
                .buttonStyle(.plain),
            ))
        }
        if isPollMessage || isChecklistMessage || isActiveOutgoingLiveLocation {
            return AnyView(column)
        }
        return AnyView(messageAccessibilityElement(column))
    }

    private var callPeer: (id: Int64, displayName: String)? {
        guard case .user(let user) = chatVM.customChat.type else { return nil }
        let name = telegramUserDisplayName(user)
        return (id: user.id, displayName: name.isEmpty ? chatVM.customChat.displayTitle : name)
    }

    /// Each top-level piece below is individually type-erased into `AnyView` and combined via
    /// `ForEach` over a plain array, instead of a chain of `if`/`else if` statements. A sequential
    /// `if`/`else` chain here would still hit the same demangling cost `body` does (see its doc
    /// comment) - `@ViewBuilder` nests each conditional's continuation into the combined type, so
    /// wrapping only the *outer* result in `AnyView` doesn't help (that value still has to be
    /// constructed, in full, before it can be erased). Pre-erasing each branch individually, then
    /// combining already-simple `AnyView`s through `ForEach`/`Array`, means the runtime never needs
    /// to build the sprawling combined type at all.
    private var messageBody: some View {
        accessibilityGroupedRow
            .sheet(isPresented: $showsFullMessageText) {
                if let formattedText = displayedFormattedText {
                    FullMessageTextView(formattedText: formattedText)
                }
            }
            .sheet(item: $shownAlbum) { album in
                ChatViewAlbum(album: album.photos, selection: album.selection)
            }
            .sheet(isPresented: $showReactionDetails) {
                TelegramReactionDetailsView(
                    service: chatVM.service,
                    chatId: customMessage.message.chatId,
                    messageId: customMessage.id,
                    canGetAddedReactions: canGetAddedReactions,
                )
            }
            .sheet(item: $resolvedComments) { resolvedThread in
                TelegramCommentsChatView(resolvedThread: resolvedThread)
            }
            .sheet(item: $selectedStickerPack) { reference in
                TelegramStickerPackPreview(
                    reference: reference,
                    service: chatVM.service,
                    chatId: customMessage.message.chatId,
                    onSelect: { pendingStickerFromPack = $0 },
                    preview: { sticker in
                        TelegramStickerView(
                            sticker: sticker,
                            service: chatVM.service,
                            maxSide: 76,
                            playsAnimation: false,
                        )
                    },
                )
            }
            .sheet(item: $reportRequest) { request in
                TelegramReportView(service: chatVM.service, request: request)
            }
            .sheet(item: $stickerToEdit) { sticker in
                TelegramStickerEditor(
                    sticker: sticker,
                    service: chatVM.service,
                    chatId: customMessage.message.chatId,
                    actionTitle: String(localized: .messageStickerSend),
                    onSave: { output, emojis in
                        try await TelegramStickerEditing.sendEditedSticker(
                            output: output,
                            emojis: emojis,
                            service: chatVM.service,
                            chatId: customMessage.message.chatId,
                            topicId: chatVM.messageTopic,
                        )
                    },
                )
            }
            .task(id: pendingStickerFromPack?.sticker.id) { await sendPendingStickerFromPack() }
            .alert(Text(.messageCommentsErrorTitle), isPresented: commentsErrorIsPresented) {
                Button(.commonOK) {}
            } message: {
                Text(commentsErrorMessage ?? "")
            }
            .alert(Text(.callMicrophoneRequiredTitle), isPresented: $showsMicrophonePermissionAlert) {
                Button(.commonOpenSettings, action: openSettings)
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(.callMicrophoneRequiredMessage)
            }
            .alert(Text(.callCameraRequiredTitle), isPresented: $showsCameraPermissionAlert) {
                Button(.commonOpenSettings, action: openSettings)
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(.callCameraRequiredMessage)
            }
            .alert(Text(.groupCallOpenFailedTitle), isPresented: $showsConferenceJoinError) {
                Button(.commonOK) {}
            } message: {
                Text(.groupCallOpenFailedMessage)
            }
            .alert(Text(.messageDeleteTitle), isPresented: $showDeleteOptions) {
                if customMessage.properties.canBeDeletedOnlyForSelf {
                    Button(.messageDeleteForMe, role: .destructive) {
                        chatVM.deleteMessage(id: customMessage.id, deleteForBoth: false)
                    }
                }
                if customMessage.properties.canBeDeletedForAllUsers {
                    Button(.messageDeleteForEveryone, role: .destructive) {
                        chatVM.deleteMessage(id: customMessage.id, deleteForBoth: true)
                    }
                }
                Button(.commonCancel, role: .cancel) {}
            }
            .popover(
                isPresented: $showReactionOptions,
                attachmentAnchor: .rect(.bounds),
                arrowEdge: .bottom,
            ) {
                reactionPicker
                    .presentationCompactAdaptation(.popover)
            }
            .onAppear {
                synchronizeAccessibilityPlaybackState()
            }
            .onChange(of: liveAccessibilityPlaybackElapsed) { _, _ in
                if customMessage.messageVoiceNote != nil {
                    guard !isVoiceDescriptionFocused, !isCellMessageFocused else { return }
                    accessibilityPlaybackElapsed = liveAccessibilityPlaybackElapsed
                    return
                }
                guard !freezesAccessibilityPlaybackState else { return }
                synchronizeAccessibilityPlaybackState()
            }
            .onChange(of: liveAccessibilityStatePrefix) { _, _ in
                // Voice descriptions read the player state directly; only other
                // message types still use the cached prefix.
                guard customMessage.messageVoiceNote == nil, !freezesAccessibilityPlaybackState else { return }
                synchronizeAccessibilityPlaybackState()
            }
            .onChange(of: isVoiceDescriptionFocused) { _, _ in
                accessibilityPlaybackElapsed = liveAccessibilityPlaybackElapsed
            }
            .onChange(of: isCellMessageFocused) { _, isFocused in
                // Same freezing as the SwiftUI focus paths below, for the cell-owned element.
                if customMessage.messageVoiceNote != nil {
                    accessibilityPlaybackElapsed = liveAccessibilityPlaybackElapsed
                } else if isFocused {
                    synchronizeAccessibilityPlaybackState()
                    freezesAccessibilityPlaybackState = true
                } else {
                    freezesAccessibilityPlaybackState = false
                    synchronizeAccessibilityPlaybackState()
                }
            }
            .onChange(of: messageAccessibilityFocused.wrappedValue) { _, focusedMessageId in
                guard customMessage.messageVoiceNote == nil else { return }
                if focusedMessageId == customMessage.id {
                    synchronizeAccessibilityPlaybackState()
                    freezesAccessibilityPlaybackState = true
                } else if focusedMessageId != nil {
                    freezesAccessibilityPlaybackState = false
                    synchronizeAccessibilityPlaybackState()
                }
            }
            .modify {
                if customMessage.messageVoiceNote != nil {
                    $0.onChange(of: isCurrentVoiceNoteActive) { oldValue, newValue in
                        chatScrollTrace(
                            "voice note isCurrentVoiceNoteActive transition messageId=\(customMessage.id) "
                                + "\(oldValue) -> \(newValue) hasAccessibilityGroup=\(hasAccessibilityGroup)",
                        )
                    }
                }
            }
    }

    private var row: some View {
        HStack(alignment: .bottom, spacing: 5) {
            mainColumn
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named(MessageAccessibilitySink.coordinateSpace))
                } action: { frame in
                    // Polls, checklists and live-location shares report their own header's
                    // frame, so the message element doesn't cover the controls below it.
                    guard !hasHostedControlsBelowHeader else { return }
                    accessibilitySink?.onMessageFrame?(frame)
                }
        }
    }

    /// Telegram's two styles: a pill over the bottom-right of a picture or sticker, otherwise
    /// plain text at the bottom-right of the bubble.
    @ViewBuilder private var standaloneVisualMessageMetadata: some View {
        if MessageLayoutMeasurer.showsMetadataOverMedia(customMessage) {
            let pillHeight = ceil(MessageLayoutMetrics.metadataFont.lineHeight)
                + MessageLayoutMetrics.mediaMetadataVerticalPadding * 2
            Text(mediaMetadataText)
                .lineLimit(1)
                .padding(.horizontal, MessageLayoutMetrics.mediaMetadataHorizontalPadding)
                .padding(.vertical, MessageLayoutMetrics.mediaMetadataVerticalPadding)
                .background(.black.opacity(0.4), in: .capsule)
                .fixedSize()
                .padding(.trailing, MessageLayoutMetrics.mediaMetadataInset)
                // Pulled up over the picture, so it adds no height below it.
                .padding(.top, -(pillHeight + MessageLayoutMetrics.mediaMetadataInset))
                .accessibilityHidden(true)
                .messageColumnAlignment(.trailing)
        } else {
            Text(visualMessageMetadataText)
                .lineLimit(1)
                .fixedSize()
                .padding(.trailing, MessageLayoutMetrics.textHorizontalPadding)
                .padding(.bottom, MessageLayoutMetrics.metadataBottomPadding)
                .accessibilityHidden(true)
                .messageColumnAlignment(.trailing)
        }
    }

    private var mediaMetadataText: AttributedString {
        var text = visualMessageMetadataText
        text.foregroundColor = .white
        text.uiKit.foregroundColor = .white
        return text
    }

    /// The reaction chips inside the bubble. With `reservesMetadata`, an invisible copy of the time
    /// keeps room beside the last row for `metadataBesideReactions`.
    private func reactionsPiece(reservesMetadata: Bool) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            reactionsButton
            if reservesMetadata {
                Text(visualMessageMetadataText)
                    .lineLimit(1)
                    .fixedSize()
                    .hidden()
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, isStickerMessage ? 0 : MessageLayoutMetrics.textHorizontalPadding)
        .padding(.top, MessageLayoutMetrics.reactionsTopPadding)
        .padding(.bottom, MessageLayoutMetrics.reactionsBottomPadding)
    }

    /// The time at the bubble's trailing edge, pulled up onto the reactions' last row - into the
    /// room `reactionsPiece(reservesMetadata: true)` kept - so it adds no height.
    private var metadataBesideReactions: some View {
        let lineHeight = ceil(MessageLayoutMetrics.metadataFont.lineHeight)
        return Text(visualMessageMetadataText)
            .lineLimit(1)
            .fixedSize()
            .padding(.trailing, MessageLayoutMetrics.textHorizontalPadding)
            .padding(.bottom, MessageLayoutMetrics.reactionsBottomPadding)
            .padding(.top, -(lineHeight + MessageLayoutMetrics.reactionsBottomPadding + 1))
            .accessibilityHidden(true)
            .messageColumnAlignment(.trailing)
    }

    private var reactionsButton: some View {
        TelegramMessageReactionsView(reactions: messageReactions, isOutgoing: customMessage.message.isOutgoing) {
            showReactionDetails = true
        }
        .accessibilitySortPriority(-1)
        // The cell's own reactions element stands in for this one.
        .accessibilityHidden(accessibilitySink != nil)
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(MessageAccessibilitySink.coordinateSpace))
        } action: { frame in
            accessibilitySink?.onReactionsFrame?(frame)
        }
    }

    @ViewBuilder
    private var messageAccessibilityGroupContents: some View {
        // Only reached for voice notes (see `hasAccessibilityGroup`) - this replaces `row`'s entire
        // accessibility tree, including the real `reactionsButton` sibling, so a voice note with
        // reactions needs its own copy here too. Priority highest to lowest: description, reactions,
        // then the two playback controls. Links, if this voice note has a caption with any, still
        // reach VoiceOver through `messageAccessibilityElement`'s `.accessibilityActions` rather than
        // a virtual child each.
        messageAccessibilityElement(Text(accessibilityDescription))
            .accessibilityFocused($isVoiceDescriptionFocused)
            .accessibilitySortPriority(4)
        if !messageReactions.isEmpty {
            reactionsButton
                .accessibilitySortPriority(3)
        }
        voiceNotePlaybackControls
    }

    @ViewBuilder
    private var voiceNotePlaybackControls: some View {
        if let voiceNote = customMessage.messageVoiceNote {
            // Keep the controls' identity across playback changes. Only their
            // accessibility visibility changes when the note is loaded or released.
            Button(.messagePlaybackSpeed) {
                guard isCurrentVoiceNoteActive else { return }
                media.cyclePlaybackRate()
            }
            .accessibilityValue(TelegramVoicePlaybackRateSettings.title(for: media.playbackRate))
            .accessibilitySortPriority(2)
            .accessibilityHidden(!isCurrentVoiceNoteActive)
            MessageVoiceSeekAccessibilityView(
                localPath: voiceNoteLocalPath,
                duration: voiceNote.voiceNote.duration,
            )
            .accessibilitySortPriority(1)
            .accessibilityHidden(!isCurrentVoiceNoteActive || !TelegramVoiceNotePresentation(
                message: customMessage.message,
                content: voiceNote,
            ).allowsSeeking)
        }
    }

    /// Polls, checklists and this device's active live-location share keep controls VoiceOver
    /// reaches through SwiftUI below a header that is the message element itself.
    private var hasHostedControlsBelowHeader: Bool {
        isPollMessage || isChecklistMessage || isActiveOutgoingLiveLocation
    }

    /// A poll or checklist header: the message element, unless the cell owns it - then only its
    /// frame is reported, for the cell's element to stand over.
    private func cellOwnableHeader(_ header: some View) -> some View {
        header
            .accessibilityHidden(accessibilitySink != nil)
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(MessageAccessibilitySink.coordinateSpace))
            } action: { frame in
                accessibilitySink?.onMessageFrame?(frame)
            }
    }

    private func messageAccessibilityElement(_ content: some View) -> some View {
        // Keep the message stable while playback controls and elapsed time update.
        content
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("message-\(customMessage.id)")
            .accessibilityLabel(accessibilityDescription)
            .accessibilityValue(documentTransferStatus?.accessibilityValue ?? "")
            .modify {
                if let messageVideoNote = customMessage.messageVideoNote {
                    $0
                        .onTapGesture { toggleVideoMessage(messageVideoNote) }
                        .accessibilityAddTraits(.startsMediaSession)
                }
            }
            .modify {
                if let messageVoiceNote = customMessage.messageVoiceNote {
                    $0
                        .onTapGesture { toggleVoiceMessage(messageVoiceNote) }
                        // A virtual accessibility child cannot rely on a synthesized tap:
                        // it can hit the waveform underneath and seek instead of pausing.
                        .accessibilityAction { toggleVoiceMessage(messageVoiceNote) }
                        .accessibilityAddTraits(.startsMediaSession)
                }
            }
            .modify {
                if let messageAudio = customMessage.messageAudio {
                    $0
                        .onTapGesture { toggleAudioMessage(messageAudio) }
                        .accessibilityAddTraits(.startsMediaSession)
                }
            }
            .modify {
                if customMessage.messageDocument != nil {
                    $0.accessibilityAction { documentPreviewRequest &+= 1 }
                } else if hasOpenableMedia {
                    $0.accessibilityAction { openAlbum(albumMessage: nil) }
                } else if case .messageText = customMessage.message.content {
                    $0.accessibilityAction { dismissKeyboard() }
                } else {
                    $0
                }
            }
            .accessibilityActions {
                // VoiceOver announces these in reverse declaration order: links, Go to Quoted
                // Message, Backward, Reply and the other message actions, then Forward. Keep
                // navigation actions in this same list so neither skip action ends up between them.
                if customMessage.messageVoiceNote != nil {
                    Button(.messageSkipForward) {
                        guard isCurrentVoiceNoteActive else { return }
                        media.seekForward()
                    }
                }
                if let forwardedFrom = customMessage.forwardedFrom, canNavigateToForwardOrigin {
                    Button(.messageGoTo(forwardedFrom)) {
                        chatVM.navigateToForwardOrigin(from: customMessage.message)
                    }
                }
                if customMessage.messageContact != nil {
                    Button(contactActionTitle) {
                        activateContact()
                    }
                }
                messageAccessibilityActions
                if customMessage.messageVoiceNote != nil {
                    Button(.messageSkipBackward) {
                        guard isCurrentVoiceNoteActive else { return }
                        media.seekBackward()
                    }
                }
                if hasNavigableReply {
                    Button(.messageGoToQuotedMessage) {
                        chatVM.navigateToRepliedMessage(from: customMessage.message)
                    }
                }
                if let preview = separatePreviewAccessibilityLink, let destination = preview.url {
                    Button(preview.accessibilityLinkLabel) { openURL(destination) }
                }
                // Reversed so they're announced in the order they appear in the text.
                ForEach(textLinks.reversed()) { link in
                    Button(accessibilityLinkActionTitle(for: link)) { openURL(link.url) }
                }
            }
    }

    /// What `ChatHistoryTableCell` exposes for this message when it owns the VoiceOver elements:
    /// the same readout, activation and actions (in spoken order) as `messageAccessibilityElement`.
    private var cellAccessibilityModel: MessageAccessibilityModel {
        if hasHostedControlsBelowHeader {
            return headerCellAccessibilityModel
        }
        var actions = [MessageAccessibilityAction]()
        for link in textLinks {
            actions.append(.init(name: accessibilityLinkActionTitle(for: link)) { openURL(link.url) })
        }
        if let preview = separatePreviewAccessibilityLink, let destination = preview.url {
            actions.append(.init(name: preview.accessibilityLinkLabel) { openURL(destination) })
        }
        if hasNavigableReply {
            actions.append(.init(name: String(localized: .messageGoToQuotedMessage)) {
                chatVM.navigateToRepliedMessage(from: customMessage.message)
            })
        }
        if customMessage.messageVoiceNote != nil {
            actions.append(.init(name: String(localized: .messageSkipBackward)) {
                guard isCurrentVoiceNoteActive else { return }
                media.seekBackward()
            })
        } else if let messageAudio = customMessage.messageAudio {
            // Same 5-second skips the audio row draws as buttons (hidden from VoiceOver).
            actions.append(.init(name: String(localized: .messageSkipBackward)) {
                guard audioPlayer.currentFileId == messageAudio.audio.audio.id else { return }
                audioPlayer.seekBackward()
            })
        }
        actions += messageAccessibilityActionItems
        if customMessage.messageContact != nil {
            actions.append(.init(name: contactActionTitle, handler: activateContact))
        }
        if let forwardedFrom = customMessage.forwardedFrom, canNavigateToForwardOrigin {
            actions.append(.init(name: String(localized: .messageGoTo(forwardedFrom))) {
                chatVM.navigateToForwardOrigin(from: customMessage.message)
            })
        }
        if customMessage.messageVoiceNote != nil {
            actions.append(.init(name: String(localized: .messageSkipForward)) {
                guard isCurrentVoiceNoteActive else { return }
                media.seekForward()
            })
        } else if let messageAudio = customMessage.messageAudio {
            actions.append(.init(name: String(localized: .messageSkipForward)) {
                guard audioPlayer.currentFileId == messageAudio.audio.audio.id else { return }
                audioPlayer.seekForward()
            })
        }

        var traits: UIAccessibilityTraits = []
        let activate: (@MainActor () -> Void)?
        if let messageVoiceNote = customMessage.messageVoiceNote {
            traits.insert(.startsMediaSession)
            activate = { toggleVoiceMessage(messageVoiceNote) }
        } else if let messageVideoNote = customMessage.messageVideoNote {
            traits.insert(.startsMediaSession)
            activate = { toggleVideoMessage(messageVideoNote) }
        } else if let messageAudio = customMessage.messageAudio {
            traits.insert(.startsMediaSession)
            activate = { toggleAudioMessage(messageAudio) }
        } else if customMessage.messageDocument != nil {
            activate = { documentPreviewRequest &+= 1 }
        } else if hasOpenableMedia {
            activate = { openAlbum(albumMessage: nil) }
        } else if customMessage.messageCall != nil, callPeer != nil {
            traits.insert(.button)
            activate = startCallBack
        } else if customMessage.messageGroupCall != nil {
            traits.insert(.button)
            activate = openConferenceCall
        } else if case .messageText = customMessage.message.content {
            activate = dismissKeyboard
        } else {
            activate = nil
        }

        return MessageAccessibilityModel(
            identifier: "message-\(customMessage.id)",
            label: accessibilityDescription,
            value: documentTransferStatus?.accessibilityValue ?? "",
            traits: traits,
            activate: activate,
            actions: actions,
            reactions: cellReactions,
            hostedControls: customMessage.messageVoiceNote == nil ? .none : .afterReactions,
            onFocusChange: { isCellMessageFocused = $0 },
        )
    }

    /// Polls, checklists and active live-location shares: the header readout and the message
    /// actions only, as their SwiftUI header element had; their controls stay SwiftUI's.
    private var headerCellAccessibilityModel: MessageAccessibilityModel {
        let label: String
        var traits: UIAccessibilityTraits = []
        var activate: (@MainActor () -> Void)?
        if isPollMessage {
            label = pollAccessibilityContextDescription
        } else if isChecklistMessage {
            label = checklistAccessibilityContextDescription
        } else {
            label = accessibilityDescription
            traits.insert(.button)
            activate = activateLocation
        }
        return MessageAccessibilityModel(
            identifier: "message-\(customMessage.id)",
            label: label,
            value: "",
            traits: traits,
            activate: activate,
            actions: messageAccessibilityActionItems,
            reactions: cellReactions,
            hostedControls: .beforeReactions,
            onFocusChange: { isCellMessageFocused = $0 },
        )
    }

    private var cellReactions: MessageAccessibilityModel.Reactions? {
        messageReactions.isEmpty ? nil : .init(
            label: telegramReactionDescription(messageReactions) ?? String(localized: .messageReactions),
            activate: { showReactionDetails = true },
        )
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func synchronizeAccessibilityPlaybackState() {
        accessibilityPlaybackElapsed = liveAccessibilityPlaybackElapsed
        accessibilityStatePrefix = liveAccessibilityStatePrefix
    }

    private func toggleAudioMessage(_ messageAudio: MessageAudio) {
        Media.shared.stop()
        audioPlayer.toggle(
            audio: messageAudio.audio,
            messageId: customMessage.id,
            chatId: customMessage.message.chatId,
            service: chatVM.service,
            playlist: audioPlaylist,
        )
    }

    private func toggleVoiceMessage(_ messageVoiceNote: MessageVoiceNote) {
        Task { @MainActor in
            if let resolvedPath = await chatVM.toggleVoiceMessage(
                message: customMessage.message,
                content: messageVoiceNote,
                knownLocalPath: voiceNoteLocalPath,
            ) {
                voiceNoteLocalPath = resolvedPath
            }
        }
    }

    private func toggleVideoMessage(_ messageVideoNote: MessageVideoNote) {
        Media.shared.stop()
        audioPlayer.stop()
        videoNotePlayer.toggle(
            message: customMessage.message,
            content: messageVideoNote,
            service: chatVM.service,
        )
    }

    private func startCallBack() {
        guard let callPeer, let messageCall = customMessage.messageCall else { return }
        CallKitManager.shared.startOutgoingCall(
            userId: callPeer.id,
            displayName: callPeer.displayName,
            isVideo: messageCall.isVideo,
            onMicrophonePermissionDenied: {
                showsMicrophonePermissionAlert = true
            },
            onCameraPermissionDenied: {
                showsCameraPermissionAlert = true
            },
        )
    }

    private func openConferenceCall() {
        let message = customMessage.message
        let session = TelegramCallSession.shared
        if session.groupCallCoordinator != nil {
            session.restoreCallView()
            return
        }
        Task { @MainActor in
            let joined = await session.joinConference(
                chatId: message.chatId,
                messageId: message.id,
                isMuted: false,
            )
            if !joined {
                showsConferenceJoinError = true
            }
        }
    }

    private func openSettings() {
        guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(settingsURL)
    }
}
