// TelegramGifEditorError.swift

import Foundation

// MARK: - TelegramGifEditorError

enum TelegramGifEditorError: LocalizedError {
    case downloadFailed
    case animatedStickerRenderingFailed
    case cutoutProcessingFailed
    case exportUnavailable
    case invalidCutoutImage
    case invalidDuration
    case overlayRenderingFailed
    case stickerRenderingFailed

    // MARK: Internal

    var errorDescription: String? {
        switch self {
        case .animatedStickerRenderingFailed:
            String(localized: .gifEditorErrorAnAnimatedStickerCouldntBe)
        case .cutoutProcessingFailed:
            String(localized: .gifEditorErrorTheSubjectCouldntBePrepared)
        case .downloadFailed:
            String(localized: .gifEditorErrorTheGifCouldntBeDownloaded)
        case .exportUnavailable:
            String(localized: .gifEditorErrorThisGifCantBeEdited)
        case .invalidDuration:
            String(localized: .gifEditorErrorThisGifIsTooShort)
        case .invalidCutoutImage:
            String(localized: .gifEditorErrorTheSelectedPhotoCouldntBe)
        case .overlayRenderingFailed:
            String(localized: .gifEditorErrorTheDrawingAndOverlaysCouldnt)
        case .stickerRenderingFailed:
            String(localized: .gifEditorErrorOneOfTheStickerOverlays)
        }
    }
}
