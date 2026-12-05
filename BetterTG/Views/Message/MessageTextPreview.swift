// MessageTextPreview.swift

import SwiftUI

/// Draws the preview variant `MessageLayoutMeasurer.textPreviewLineLimit` chose: the full text
/// with its inline timestamp, or a clipped rung with "Show more" and the timestamp on their own
/// row. The choice is made once from the content, never by trial layout, so the row's height
/// can't change between layout passes.
struct MessageTextPreview: View {
    let text: AttributedString
    let lineLimit: Int?
    let trailingText: AttributedString?
    let showFullText: () -> Void

    var body: some View {
        if let lineLimit {
            VStack(alignment: .leading, spacing: MessageLayoutMetrics.textPreviewShowMoreSpacing) {
                Text(text)
                    .lineLimit(lineLimit)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(.messageShowMore, action: showFullText)
                        .font(.footnote.weight(.semibold))
                    if let trailingText {
                        Spacer(minLength: 4)
                        Text(trailingText)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(text + (trailingText ?? AttributedString()))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
