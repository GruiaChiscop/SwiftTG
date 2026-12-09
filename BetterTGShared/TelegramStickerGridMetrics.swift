// TelegramStickerGridMetrics.swift

import SwiftUI

// MARK: - TelegramStickerGridMetrics

/// Telegram-iOS's sticker keyboard (`EmojiPagerContentComponent`): at least five columns on a
/// phone, each sticker up to 70pt with a little air around it, 10pt from the sides, 18pt between
/// packs. The picker sits in a panel narrower than the screen, so the columns are a bit tighter
/// than Telegram's 12pt to keep five of them.
enum TelegramStickerGridMetrics {
    /// The sticker drawn inside each cell.
    static let previewSide: CGFloat = 58
    static let columnSpacing: CGFloat = 6
    static let rowSpacing: CGFloat = 6
    static let sideInset: CGFloat = 10
    static let packSpacing: CGFloat = 18

    static let columns = [GridItem(.adaptive(minimum: 58, maximum: 70), spacing: columnSpacing)]
}
