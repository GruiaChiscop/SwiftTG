// MessageLayoutMetrics.swift

import CoreGraphics
import UIKit

/// Single source of truth for every spacing/size literal the precomputed message-layout pipeline
/// needs. `MessageLayoutMeasurer` (height math) and the UIKit cells built in later phases both
/// read from here, so the two can never drift the way duplicated constants would risk.
///
/// Every literal below was copied verbatim from the current SwiftUI tree it replaces - this file
/// does not introduce new spacing, it just gives the existing spacing one place to live. Update
/// the cited call site's comment if a literal here ever changes, and vice versa.
enum MessageLayoutMetrics {
    // MARK: Row chrome (ChatHistoryMessageRow.swift)

    // Telegram-iOS compact layout constants (`ChatMessageItemCommon.swift`): bubbles sit 3pt from
    // the edge plus a 6pt tail column, a group avatar is 34pt at x = 7 and the bubble starts at 47.

    /// `ProfileImageView` frame in `ChatHistoryMessageRow`.
    static let avatarSize: CGFloat = 34
    /// Gap between the avatar column and the bubble.
    static let avatarToBubbleSpacing: CGFloat = 6
    /// Edge padding beside the bubble.
    static let rowHorizontalEdgePadding: CGFloat = 9
    /// Edge padding before the avatar column.
    static let avatarRowEdgePadding: CGFloat = 7
    /// Width the avatar column takes from the bubble's maximum width (Telegram's `avatarInset`).
    static let avatarColumnInset: CGFloat = 38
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
    /// Around the message text, `MessageView.contentColumnPieces`: Telegram's 11pt sides and
    /// ~6pt top and bottom.
    static let textHorizontalPadding: CGFloat = 11
    static let textVerticalPadding: CGFloat = 6

    /// Telegram's file layout (`ChatMessageInteractiveFileNode`): a 44pt circle, 8pt before the
    /// title, 9pt from the bubble's top and leading edges.
    static let documentIconSize: CGFloat = 44
    static let documentIconSpacing: CGFloat = 8
    static let documentTopPadding: CGFloat = 9

    /// Reaction chips inside the bubble: `TelegramMessageReactionsView.chipHeight`.
    static let reactionChipHeight: CGFloat = 30
    static let reactionsTopPadding: CGFloat = 4
    static let reactionsBottomPadding: CGFloat = 6

    /// Below the time when it has a row of its own (documents, voice notes...).
    static let metadataBottomPadding: CGFloat = 5
    /// The time pill drawn over a picture or sticker: Telegram's 7pt sides, 2pt top and bottom,
    /// 6pt in from the picture's corner.
    static let mediaMetadataHorizontalPadding: CGFloat = 7
    static let mediaMetadataVerticalPadding: CGFloat = 2
    static let mediaMetadataInset: CGFloat = 6

    /// The time and delivery checks: Telegram's 11pt at the default text size, scaled with it.
    static var metadataFont: UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 11))
    }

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
