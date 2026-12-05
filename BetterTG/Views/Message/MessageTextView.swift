// MessageTextView.swift

import SwiftUI
import TDLibKit

struct MessageTextView: View {
    // MARK: Internal

    let customMessage: CustomMessage
    let formattedText: FormattedText
    var trailingText: NSAttributedString?
    let showFullText: () -> Void

    var body: some View {
        let fullText = getAttributedString(from: formattedText)
        let shortenedText = truncatedMessageDisplayText(fullText)
        MessageTextPreview(
            text: shortenedText ?? fullText,
            lineLimit: MessageLayoutMeasurer.textPreviewLineLimit(
                for: customMessage,
                displayedText: formattedText,
                trailingText: trailingText ?? NSAttributedString(),
                viewportHeight: viewport.height,
            ),
            trailingText: trailingText.map(telegramAttributedString(from:)),
            showFullText: showFullText,
        )
    }

    // MARK: Private

    @Environment(ChatHistoryViewport.self) private var viewport
}
