// MessageDocumentTransferStatus.swift

/// What a file message is doing, bubbled up from `MessageDocumentView` to the message row: the
/// row reads it as its VoiceOver value and turns the active states into its state prefix.
enum MessageDocumentTransferStatus: Equatable {
    /// Carries the progress text, e.g. "Downloading 1 MB of 2 MB, 50 percent".
    case downloading(String)
    case preparingPreview
    /// Not transferring; carries the file's size.
    case idle(String)

    var accessibilityValue: String {
        switch self {
        case .downloading(let label), .idle(let label): label
        case .preparingPreview: String(localized: .messageStatePreparingPreview)
        }
    }
}
