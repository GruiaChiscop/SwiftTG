// MessageLayoutMetrics.swift

import CoreGraphics

/// Single source of truth for every spacing/size literal the precomputed message-layout pipeline
/// needs. `MessageLayoutMeasurer` (height math) and the UIKit cells built in later phases both
/// read from here, so the two can never drift the way duplicated constants would risk.
///
/// Every literal below was copied verbatim from the current SwiftUI tree it replaces - this file
/// does not introduce new spacing, it just gives the existing spacing one place to live. Update
/// the cited call site's comment if a literal here ever changes, and vice versa.
enum MessageLayoutMetrics {
    // MARK: Row chrome (ChatHistoryMessageRow.swift)

    /// `ProfileImageView` frame, `ChatHistoryMessageRow.swift:28,31`.
    static let avatarSize: CGFloat = 32
    /// Gap between the avatar column and the bubble, `ChatHistoryMessageRow.swift:33`.
    static let avatarToBubbleSpacing: CGFloat = 5
    /// Horizontal edge padding applied to the row, `ChatHistoryMessageRow.swift:53-58`.
    static let rowHorizontalEdgePadding: CGFloat = 16
    /// Vertical padding wrapping every hosted row, `ChatHistoryTableViewController.rootView(for:)`.
    static let rowVerticalPadding: CGFloat = 2.5

    // MARK: Bubble content (MessageContentView.swift)

    /// `MessageContentView.swift:85` - the content ZStack's uniform inset.
    static let contentPadding: CGFloat = 1
    /// `.frame(minWidth: 220, minHeight: 150)` clamp shared by video/GIF, `MessageContentView.swift:119,152`.
    static let mediaMinimumBoxSize = CGSize(width: 220, height: 150)
    /// `.clipShape(.rect(cornerRadius: 13))`, `MessageContentView.swift:120,153` and the album grid, `:82`.
    static let mediaCornerRadius: CGFloat = 13
    /// Telegram-iOS compact `ChatMessageItemImageLayoutConstants.maxDimensions`/`minDimensions`
    /// (`ChatMessageItemCommon.swift`) - see `MessageLayoutMeasurer.mediaBoxSize`.
    static let mediaMaximumSize = CGSize(width: 300, height: 380)
    static let mediaMinimumSize = CGSize(width: 170, height: 74)
    /// Telegram-iOS `ChatMessageItemVideoLayoutConstants`.
    static let videoMaximumLandscapeHeight: CGFloat = 250
    static let videoMaximumPortraitHeight: CGFloat = 360
    /// `MessageView.mainColumn`'s `VStack(alignment: .trailing, spacing: 1)`.
    static let contentColumnSpacing: CGFloat = 1
    /// `.padding(8)` around the message text, `MessageView.contentColumnPieces`.
    static let textHorizontalPadding: CGFloat = 8

    // MARK: Text preview (MessageTextPreview.swift, MessageTextView.swift, ChatHistoryViewport.swift)

    /// Character/newline work-limit before the preview even considers wrapping,
    /// `Text.swift:188-189` (`messageTextTruncationCharacterLimit`/`messageTextTruncationLineLimit`).
    static let textTruncationCharacterLimit = 500
    static let textTruncationLineLimit = 14

    /// The "Show more" fallback ladder `MessageTextPreview` draws from. Measured in this exact
    /// order; the first one that fits within `textPreviewMaximumHeight` wins, and the *last* one
    /// is used when none fit.
    static let textPreviewLineCountLadder = [12, 8, 4, 2, 1]
    /// Spacing between the clipped text and the "Show more" row in `MessageTextPreview`.
    static let textPreviewShowMoreSpacing: CGFloat = 4

    /// Leaves room for sender/reply metadata and neighbouring messages. The initial budget is
    /// conservative until UIKit supplies the actual bounds of the history, excluding banners.
    static func textPreviewMaximumHeight(viewportHeight: CGFloat) -> CGFloat {
        viewportHeight > 0 ? max(60, min(320, viewportHeight * 0.45)) : 180
    }
}
