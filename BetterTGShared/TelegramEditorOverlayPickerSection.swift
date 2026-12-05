// TelegramEditorOverlayPickerSection.swift

enum TelegramEditorOverlayPickerSection: String, CaseIterable, Identifiable, Sendable {
    case stickers
    case gifs

    // MARK: Internal

    var id: Self { self }

    var title: String {
        switch self {
        case .stickers: String(localized: .editorOverlayStickers)
        case .gifs: String(localized: .editorOverlayGifs)
        }
    }

    var systemImage: String {
        switch self {
        case .stickers: "face.smiling"
        case .gifs: "photo.on.rectangle"
        }
    }

    var searchPrompt: String {
        switch self {
        case .stickers: String(localized: .editorOverlaySearchStickers)
        case .gifs: String(localized: .editorOverlaySearchGifs)
        }
    }
}
