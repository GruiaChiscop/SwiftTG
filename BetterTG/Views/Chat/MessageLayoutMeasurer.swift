// MessageLayoutMeasurer.swift

import TDLibKit
import UIKit

// MARK: - MessageLayoutMeasurement

/// The result of measuring one message ahead of time, so the UIKit cell that renders it never has
/// to discover its own size - it draws a decision this type already made. `height` is the only
/// field the collection view's layout needs; the rest let the cell render the exact variant that
/// was measured instead of re-deciding it (e.g. which line-count rung of the "Show more" ladder).
struct MessageLayoutMeasurement: Equatable {
    struct Component: Equatable {
        let name: String
        let height: CGFloat
    }

    var height: CGFloat
    /// `nil` when the full text fits and needs no "Show more" truncation. Otherwise the line
    /// count from `MessageLayoutMetrics.textPreviewLineCountLadder` that was measured to fit.
    var textPreviewLineLimit: Int?
    var isTextPreviewShortened: Bool
    /// Per-piece breakdown that sums (with inter-piece spacing) to `height` - DEBUG logging reads
    /// it so a measured-vs-actual mismatch points at the piece that's wrong, not just the row.
    var components = [Component]()
}

// MARK: - MessageLayoutContext

/// Chat-level inputs `MessageView` reads from `ChatVM` that change what a row draws, so the
/// measurer sees the same values without depending on the view model itself.
struct MessageLayoutContext {
    static let plain = MessageLayoutContext(
        showsMessageSender: false,
        isChannel: false,
        lastReadOutboxMessageId: 0,
        dateFormatter: {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            return formatter
        }(),
    )

    var showsMessageSender: Bool
    var isChannel: Bool
    var lastReadOutboxMessageId: Int64
    var dateFormatter: DateFormatter
}

// MARK: - MessageLayoutMeasurer

/// Precomputes a message row's final height from its model and known environment, before any
/// cell exists to measure itself against. This is the Signal-iOS `CVCell` discipline the
/// UICollectionView rewrite exists to establish: height is decided once, here, not discovered by
/// Auto Layout self-sizing as async content (images, link previews) resolves.
///
/// Mirrors `MessageView.contentColumnPieces` piece by piece. Still placeholders, pending Phase C:
/// every non-media content box (voice note, audio, document, sticker, contact, location, poll,
/// checklist, call). Everything else is computed from the same fonts/paddings the SwiftUI tree uses.
@MainActor enum MessageLayoutMeasurer {
    // MARK: Internal

    static func measure(
        _ message: CustomMessage,
        previous _: CustomMessage?,
        next _: CustomMessage?,
        contentWidth rowContentWidth: CGFloat,
        viewportHeight: CGFloat,
        context: MessageLayoutContext,
    ) -> MessageLayoutMeasurement {
        let contentWidth = rowContentWidth
        guard contentWidth > 0 else { return MessageLayoutMeasurement(
            height: 0,
            textPreviewLineLimit: nil,
            isTextPreviewShortened: false,
        ) }

        // `MessageView.mainColumn`'s VStack, one entry per non-empty piece in the same order.
        var pieces = [MessageLayoutMeasurement.Component]()
        var lineLimit: Int?
        var isShortened = false

        let hasReplyPreview = message.replySenderName != nil && message.replyToMessage != nil

        if context.showsMessageSender, !message.message.isOutgoing, message.serviceMessageText == nil,
           message.senderUser != nil || message.senderChatTitle != nil
        {
            pieces.append(.init(name: "sender", height: lineHeight(.caption1) + 6))
        }

        if message.forwardedFrom != nil {
            // `ForwardedFromView`: two single-line body-font rows, `.padding(.top, 5)`.
            let bodyLineHeight = UIFont.preferredFont(forTextStyle: .body).lineHeight
            pieces.append(.init(name: "forward", height: ceil(bodyLineHeight * 2) + 5))
        }

        if hasReplyPreview {
            // `ReplyMessageView`: 30pt capsule beside two one-line subheadline texts, `.padding(5)`.
            pieces.append(.init(name: "reply", height: max(30, lineHeight(.subheadline) * 2) + 10))
        }

        if let (name, contentHeight) = measureContentBox(message, contentWidth: contentWidth) {
            pieces.append(.init(name: name, height: contentHeight + MessageLayoutMetrics.contentPadding * 2))
        }

        let linkPreview = telegramMessageLinkPreview(message.message)
        if let linkPreview, linkPreview.showAboveText {
            pieces.append(.init(name: "link", height: measureLinkPreview(linkPreview, contentWidth: contentWidth) + 8))
        }

        let displayedText = message.showsTranslation
            ? (message.translatedText ?? message.formattedText)
            : message.formattedText
        if let displayedText, !displayedText.text.isEmpty {
            let measurement = measureText(
                displayedText,
                trailingText: metadataText(message, context: context),
                width: contentWidth - MessageLayoutMetrics.textHorizontalPadding * 2,
                viewportHeight: viewportHeight,
            )
            var height = measurement.height + MessageLayoutMetrics.textVerticalPadding * 2
            if message.showsTranslation {
                height += 2 + lineHeight(.caption2)
            }
            if hasReplyPreview || message.forwardedFrom != nil {
                height -= MessageLayoutMetrics.textVerticalPadding
            }
            pieces.append(.init(name: "text", height: height))
            lineLimit = measurement.lineLimit
            isShortened = measurement.isShortened
        }

        if let linkPreview, !linkPreview.showAboveText {
            pieces.append(.init(name: "link", height: measureLinkPreview(linkPreview, contentWidth: contentWidth) + 8))
        }

        if context.isChannel, message.message.interactionInfo?.replyInfo != nil {
            // `TelegramCommentsBar`: body-size symbol beside a footnote label, `.padding(.vertical, 6)`.
            let symbolHeight = UIImage(
                systemName: "bubble.left",
                withConfiguration: UIImage.SymbolConfiguration(textStyle: .body),
            )?.size
                .height ?? lineHeight(.body)
            pieces.append(.init(name: "comments", height: max(symbolHeight, lineHeight(.footnote)) + 12))
        }

        // `MessageView.reactionsPiece`: one row of 30pt chips (more rows when they wrap).
        if message.message.interactionInfo?.reactions?.reactions.isEmpty == false {
            pieces.append(.init(
                name: "reactions",
                height: MessageLayoutMetrics.reactionChipHeight + MessageLayoutMetrics.reactionsTopPadding
                    + MessageLayoutMetrics.reactionsBottomPadding,
            ))
        }

        // `MessageView.hasInlineVisualMetadata` - otherwise `standaloneVisualMessageMetadata`.
        let hasInlineMetadata = message.messageCall != nil || message.messageGroupCall != nil
            || message.formattedText?.text.isEmpty == false
        // With reactions, a time without a row of its own sits beside them instead.
        let hasReactions = message.message.interactionInfo?.reactions?.reactions.isEmpty == false
        if !hasInlineMetadata, !hasReactions || showsMetadataOverMedia(message) {
            // Over media the time is drawn on the picture and takes no height of its own.
            let height = showsMetadataOverMedia(message)
                ? 0
                : ceil(MessageLayoutMetrics.metadataFont.lineHeight) + MessageLayoutMetrics.metadataBottomPadding
            pieces.append(.init(name: "metadata", height: height))
        }

        let spacing = CGFloat(max(0, pieces.count - 1)) * MessageLayoutMetrics.contentColumnSpacing
        let rowPadding = MessageLayoutMetrics.rowVerticalPadding * 2
        let height = ceil(pieces.reduce(0) { $0 + $1.height } + spacing + rowPadding)
        return MessageLayoutMeasurement(
            height: max(height, 1),
            textPreviewLineLimit: lineLimit,
            isTextPreviewShortened: isShortened,
            components: pieces + [.init(name: "spacing+row", height: spacing + rowPadding)],
        )
    }

    /// The fixed photo/video/GIF box `MessageContentView` draws, from the same rule `measure`
    /// uses - so the live view and the precomputed height can't disagree, and the box never
    /// changes size as the thumbnail or full image loads. `nil` for anything else, and for albums.
    static func mediaBoxSize(for message: CustomMessage, rowContentWidth: CGFloat) -> CGSize? {
        mediaBoxSize(for: message, bubbleWidth: rowContentWidth)
    }

    /// The album items `MessageContentView` draws, in order - photos and videos only.
    static func albumMediaMessages(_ message: CustomMessage) -> [Message] {
        message.album.filter { albumMessage in
            switch albumMessage.content {
            case .messagePhoto, .messageVideo: true
            default: false
            }
        }
    }

    /// The album mosaic `MessageContentView` draws, from the same rule `measure` uses. Built like
    /// Telegram-iOS's `ChatMessageBubbleItemNode`: item sizes come from TDLib's media dimensions
    /// (256x256 when a dimension is missing), and the mosaic is bounded by the single-photo
    /// maximum fitted to the bubble's width - so it's fixed before any thumbnail loads.
    static func albumLayout(for message: CustomMessage, rowContentWidth: CGFloat) -> MediaAlbum.AlbumLayout? {
        albumLayout(for: message, bubbleWidth: rowContentWidth)
    }

    /// The variant `MessageTextPreview` draws: `nil` for the full text, otherwise the line count
    /// of the "Show more" rung - the same decision `measure` makes. `ViewThatFits` used to make it
    /// by trial layout, and could pick different rungs on successive self-sizing passes for the
    /// same message, so the row's height never settled.
    static func textPreviewLineLimit(
        for message: CustomMessage,
        displayedText: FormattedText,
        trailingText: NSAttributedString,
        viewportHeight: CGFloat,
    ) -> Int? {
        textPreviewLineLimit(
            displayedText,
            trailingText: trailingText,
            width: Utils.maxMessageContentWidth - MessageLayoutMetrics.textHorizontalPadding * 2,
            viewportHeight: viewportHeight,
        )
    }

    static func textPreviewLineLimit(
        _ formattedText: FormattedText,
        trailingText: NSAttributedString,
        width: CGFloat,
        viewportHeight: CGFloat,
    ) -> Int? {
        // Body evaluations are frequent and TextKit isn't free, so decisions are cached. The body
        // point size stands in for the Dynamic Type setting every font here derives from.
        let key = TextPreviewKey(
            text: formattedText,
            trailingText: trailingText.string,
            width: width,
            maximumHeight: MessageLayoutMetrics.textPreviewMaximumHeight(viewportHeight: viewportHeight),
            bodyPointSize: UIFont.preferredFont(forTextStyle: .body).pointSize,
        )
        if let cached = textPreviewLineLimits[key] {
            return cached
        }
        let lineLimit = measureText(
            formattedText,
            trailingText: trailingText,
            width: width,
            viewportHeight: viewportHeight,
        ).lineLimit
        if textPreviewLineLimits.count >= 1000 {
            textPreviewLineLimits.removeAll(keepingCapacity: true)
        }
        textPreviewLineLimits[key] = lineLimit
        return lineLimit
    }

    // MARK: Private

    private struct TextPreviewKey: Hashable {
        let text: FormattedText
        let trailingText: String
        let width: CGFloat
        let maximumHeight: CGFloat
        let bodyPointSize: CGFloat
    }

    private struct TextMeasurement {
        var height: CGFloat
        var lineLimit: Int?
        var isShortened: Bool
    }

    private static var textPreviewLineLimits = [TextPreviewKey: Int?]()

    private static let placeholderOtherContentHeight: CGFloat = 56

    /// Photos, videos, GIFs, video notes and stickers without a caption show their time as a pill
    /// over the bottom-right of the picture, like Telegram, instead of on a row below it.
    static func showsMetadataOverMedia(_ message: CustomMessage) -> Bool {
        if !message.album.isEmpty {
            return true
        }
        switch message.message.content {
        case .messagePhoto, .messageVideo, .messageAnimation, .messageVideoNote, .messageSticker:
            return true
        default:
            return false
        }
    }


    // MARK: Text - the preview decision `MessageTextPreview` draws

    /// Mirrors `MessageTextView.body` + `MessageTextPreview.body`: the same `getAttributedString`
    /// and `truncatedMessageDisplayText` inputs, measured with TextKit. The full-text candidate only exists when the
    /// text wasn't shortened, and includes
    /// the inline metadata; ladder candidates put "Show more" and the metadata on their own row.
    private static func measureText(
        _ formattedText: FormattedText,
        trailingText: NSAttributedString,
        width: CGFloat,
        viewportHeight: CGFloat,
    ) -> TextMeasurement {
        let fullText = getAttributedString(from: formattedText)
        let shortenedText = truncatedMessageDisplayText(fullText)
        let isShortened = shortenedText != nil
        let nsText = withDefaultFont(telegramNSAttributedString(from: shortenedText ?? fullText))
        let maximumHeight = MessageLayoutMetrics.textPreviewMaximumHeight(viewportHeight: viewportHeight)

        if !isShortened {
            let combined = NSMutableAttributedString(attributedString: nsText)
            combined.append(trailingText)
            let fullHeight = textHeight(combined, width: width, maximumNumberOfLines: 0)
            if fullHeight <= maximumHeight {
                return TextMeasurement(height: fullHeight, lineLimit: nil, isShortened: false)
            }
        }

        let showMoreFont = UIFont.preferredFont(forTextStyle: .footnote)
        let showMoreRowHeight = max(showMoreFont.lineHeight, MessageLayoutMetrics.metadataFont.lineHeight)
            + MessageLayoutMetrics.textPreviewShowMoreSpacing
        var candidateHeight: CGFloat = 0
        var candidateLineCount = MessageLayoutMetrics.textPreviewLineCountLadder.last ?? 1
        for lineCount in MessageLayoutMetrics.textPreviewLineCountLadder {
            candidateLineCount = lineCount
            candidateHeight = textHeight(nsText, width: width, maximumNumberOfLines: lineCount) + showMoreRowHeight
            if candidateHeight <= maximumHeight {
                break
            }
        }
        // Falling out of the loop leaves the last rung, used when nothing fits.
        return TextMeasurement(height: candidateHeight, lineLimit: candidateLineCount, isShortened: isShortened)
    }

    /// `MessageView.visualMessageMetadataText`, as the measurer needs the same string to know
    /// whether it wraps onto an extra line after the text.
    private static func metadataText(_ message: CustomMessage, context: MessageLayoutContext) -> NSAttributedString {
        var value = " "
        if telegramMessageEditStatus(message.message) != nil {
            value += String(localized: .messageMetadataEdited) + " "
        }
        if let viewCount = telegramMessageViewCountDescription(message.message) {
            value += "\(viewCount) "
        }
        value += context.dateFormatter.string(from: message.date)
        if message.message.isOutgoing {
            switch message.message.sendingState {
            case .messageSendingStatePending:
                value += " ◷"
            case .messageSendingStateFailed:
                value += " ⚠︎"
            case nil:
                value += message.id <= context.lastReadOutboxMessageId ? " ✓✓" : " ✓"
            }
        }
        return NSAttributedString(string: value, attributes: [.font: MessageLayoutMetrics.metadataFont])
    }

    /// SwiftUI renders runs with no font in the environment's body font; TextKit would fall back
    /// to 12pt Helvetica instead, so fill those runs explicitly before measuring.
    private static func withDefaultFont(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        let bodyFont = UIFont.preferredFont(forTextStyle: .body)
        result.enumerateAttribute(.font, in: NSRange(location: 0, length: result.length)) { value, range, _ in
            if value == nil {
                result.addAttribute(.font, value: bodyFont, range: range)
            }
        }
        return result
    }

    private static func textHeight(_ text: NSAttributedString, width: CGFloat, maximumNumberOfLines: Int) -> CGFloat {
        guard width > 0, text.length > 0 else { return 0 }
        let textStorage = NSTextStorage(attributedString: text)
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)
        let textContainer = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        textContainer.lineFragmentPadding = 0
        textContainer.maximumNumberOfLines = maximumNumberOfLines
        textContainer.lineBreakMode = maximumNumberOfLines == 0 ? .byWordWrapping : .byTruncatingTail
        layoutManager.addTextContainer(textContainer)
        layoutManager.ensureLayout(for: textContainer)
        return ceil(layoutManager.usedRect(for: textContainer).height)
    }

    private static func lineHeight(_ style: UIFont.TextStyle) -> CGFloat {
        ceil(UIFont.preferredFont(forTextStyle: style).lineHeight)
    }

    // MARK: Link preview - `TelegramLinkPreviewView`, sized from TDLib metadata

    /// Card height only; the caller adds the 8pt outer top/bottom padding `MessageView` applies.
    private static func measureLinkPreview(_ preview: LinkPreview, contentWidth: CGFloat) -> CGFloat {
        let presentation = TelegramLinkPreviewPresentation(preview)
        // `.padding(.horizontal, 8)` outside, `.frame(maxWidth: 320)`, `.padding(8)` inside, then
        // the 3pt accent bar and its 8pt HStack spacing.
        let cardWidth = min(320, contentWidth - 16)
        let innerWidth = cardWidth - 16 - 3 - 8

        let contentHeight: CGFloat
        if presentation.media != nil, !presentation.showLargeMedia {
            let textHeight = linkPreviewTextHeight(presentation, width: innerWidth - 8 - 72)
            contentHeight = max(textHeight, 72)
        } else if let media = presentation.media {
            let aspectRatio = media.aspectRatio ?? 16 / 9
            let mediaHeight = min(220, max(120, 280 / aspectRatio))
            contentHeight = mediaHeight + 6 + linkPreviewTextHeight(presentation, width: innerWidth)
        } else {
            contentHeight = linkPreviewTextHeight(presentation, width: innerWidth)
        }
        return contentHeight + 16
    }

    private static func linkPreviewTextHeight(
        _ presentation: TelegramLinkPreviewPresentation,
        width: CGFloat,
    ) -> CGFloat {
        let caption = UIFont.preferredFont(forTextStyle: .caption1)
        let subheadline = UIFont.preferredFont(forTextStyle: .subheadline)
        let semiboldSubheadline = UIFont.systemFont(ofSize: subheadline.pointSize, weight: .semibold)
        var lines = [ceil(caption.lineHeight)]
        if !presentation.title.isEmpty {
            lines.append(textHeight(
                NSAttributedString(string: presentation.title, attributes: [.font: semiboldSubheadline]),
                width: width,
                maximumNumberOfLines: 2,
            ))
        }
        if !presentation.author.isEmpty {
            lines.append(ceil(caption.lineHeight))
        }
        if !presentation.summary.isEmpty {
            lines.append(textHeight(
                NSAttributedString(string: presentation.summary, attributes: [.font: subheadline]),
                width: width,
                maximumNumberOfLines: 3,
            ))
        }
        return lines.reduce(0, +) + CGFloat(lines.count - 1) * 2
    }

    // MARK: Media - sized from TDLib metadata, never from the loaded file

    /// Dimensions are present on the `Message` synchronously, independent of whether the file
    /// itself has downloaded - so the box is sized once, correctly, up front; swapping the decoded
    /// image/thumbnail in later never touches this height. This is the key lever for eliminating
    /// the self-sizing relayout churn that caused the original rollback (`fa9a99d4`).
    private static func measureContentBox(_ message: CustomMessage, contentWidth: CGFloat) -> (String, CGFloat)? {
        if let size = mediaBoxSize(for: message, bubbleWidth: contentWidth) {
            return ("media", size.height)
        }
        if let layout = albumLayout(for: message, bubbleWidth: contentWidth) {
            return ("album", layout.1.height)
        }
        // Voice note, audio, document, sticker, contact, location, poll, checklist, call,
        // group call: Phase C fills these in as each one's UIKit cell is built. A fixed
        // placeholder here deliberately avoids guessing at per-type chrome this early.
        if message.messageDocument != nil {
            return ("document", MessageLayoutMetrics.documentTopPadding + MessageLayoutMetrics.documentIconSize)
        }
        if let sticker = message.messageSticker {
            let presentation = TelegramStickerPresentation(sticker)
            return ("sticker", presentation.displaySize(maxSide: presentation.messageMaxSide).height)
        }
        if message.messageVoiceNote != nil || message.messageAudio != nil
            || message.messageContact != nil
            || message.locationPresentation != nil || message.messagePoll != nil
            || message.messageChecklist != nil || message.messageCall != nil || message.messageGroupCall != nil
            || message.messageVideoNote != nil
        {
            return ("content(placeholder)", placeholderOtherContentHeight)
        }
        return nil
    }

    private static func albumLayout(for message: CustomMessage, bubbleWidth: CGFloat) -> MediaAlbum.AlbumLayout? {
        let items = albumMediaMessages(message)
        let available = bubbleWidth - MessageLayoutMetrics.contentPadding * 2
        guard !items.isEmpty, available > 0 else { return nil }
        let itemSizes = items.map { albumMessage -> CGSize in
            let size: CGSize =
                switch albumMessage.content {
                case .messagePhoto(let content):
                    content.photo
                        .sizes
                        .max(by: { $0.width * $0.height < $1.width * $1.height })
                        .map { CGSize(width: CGFloat($0.width), height: CGFloat($0.height)) } ?? .zero
                case .messageVideo(let content):
                    CGSize(width: CGFloat(content.video.width), height: CGFloat(content.video.height))
                default:
                    .zero
                }
            return size.width > 0 && size.height > 0 ? size : CGSize(width: 256, height: 256)
        }
        // Telegram's `fittedToWidthOrSmaller`.
        var maxSize = MessageLayoutMetrics.mediaMaximumSize
        if maxSize.width > available {
            maxSize = CGSize(width: available, height: floor(maxSize.height * available / maxSize.width))
        }
        return MediaAlbum.makeLayout(itemSizes: itemSizes, maxSize: maxSize)
    }


    /// Port of Telegram-iOS's `ChatMessageInteractiveMediaNode` sizing for a single photo, video,
    /// or GIF, using its compact (phone) constants: the media's native size is half its pixel
    /// dimensions, the box is never wider than that (or 300pt), never narrower than 170pt, and its
    /// height is the aspect-filled height at that width, clamped to 74...380pt (videos: 250pt
    /// landscape / 360pt portrait). With a caption the box spans the bubble, as Telegram's does
    /// once the caption is the widest piece. Deviation: video/GIF keep this app's existing
    /// 220x150 minimum, which their SwiftUI views still enforce internally.
    private static func mediaBoxSize(for message: CustomMessage, bubbleWidth: CGFloat) -> CGSize? {
        guard message.album.isEmpty else { return nil }
        let available = bubbleWidth - MessageLayoutMetrics.contentPadding * 2
        var maximumSize = MessageLayoutMetrics.mediaMaximumSize
        var minimumSize = MessageLayoutMetrics.mediaMinimumSize
        var native: CGSize
        switch message.message.content {
        case .messagePhoto(let content):
            guard let largest = content.photo.sizes.max(by: { $0.width * $0.height < $1.width * $1.height })
            else { return nil }
            native = CGSize(width: CGFloat(largest.width) / 2, height: CGFloat(largest.height) / 2)
        case .messageVideo(let content):
            native = CGSize(width: CGFloat(content.video.width) / 2, height: CGFloat(content.video.height) / 2)
            maximumSize = CGSize(
                width: available,
                height: native.width > native.height
                    ? MessageLayoutMetrics.videoMaximumLandscapeHeight
                    : MessageLayoutMetrics.videoMaximumPortraitHeight,
            )
            minimumSize = MessageLayoutMetrics.mediaMinimumBoxSize
        case .messageAnimation(let content):
            native = CGSize(width: CGFloat(content.animation.width), height: CGFloat(content.animation.height))
            // Telegram aspect-fills GIFs into 480x480 before the shared fitting below.
            if native.width > 0, native.height > 0 {
                let scale = max(480 / native.width, 480 / native.height)
                native = CGSize(width: native.width * scale, height: native.height * scale)
            }
            minimumSize = MessageLayoutMetrics.mediaMinimumBoxSize
        default:
            return nil
        }
        guard available > 0 else { return nil }
        if native.width <= 0 || native.height <= 0 {
            // No metadata to size from: a fixed box, so loading still can't move the row.
            native = minimumSize
        }

        let fitScale = min(maximumSize.width / native.width, maximumSize.height / native.height)
        var width = min(native.width, native.width * fitScale, available, maximumSize.width)
        width = max(width, minimumSize.width)
        if message.formattedText?.text.isEmpty == false {
            width = available
        }
        width = min(width, available)
        let height = min(max(native.height * width / native.width, minimumSize.height), maximumSize.height)
        return CGSize(width: floor(width), height: ceil(height))
    }
}
