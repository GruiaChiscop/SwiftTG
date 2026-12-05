// TelegramStickerEditorError.swift

import Foundation

enum TelegramStickerEditorError: LocalizedError {
    case downloadFailed
    case imageDecodingFailed
    case renderingFailed
    case videoRenderingFailed

    // MARK: Internal

    var errorDescription: String? {
        switch self {
        case .downloadFailed:
            String(localized: .stickerEditorErrorTheStickerCouldntBeDownloaded)
        case .imageDecodingFailed:
            String(localized: .stickerEditorErrorTheStickerImageCouldntBe)
        case .renderingFailed:
            String(localized: .stickerEditorErrorTheEditedStickerCouldntBe)
        case .videoRenderingFailed:
            String(localized: .stickerEditorErrorTheAnimatedStickerCouldntBe)
        }
    }
}
