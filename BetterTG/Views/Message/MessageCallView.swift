// MessageCallView.swift

import SwiftUI

// MARK: - MessageCallView

struct MessageCallView: View {
    // MARK: Internal

    let presentation: TelegramCallMessagePresentation
    let dateText: String

    var body: some View {
        // Telegram sizes the bubble to the text and keeps room for the call button. Fixed spacing,
        // not a `Spacer`: the bubble's column proposes its full width, which a spacer would take.
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(presentation.title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)

                HStack(spacing: 4) {
                    Image(systemName: presentation.directionSystemImage)
                        .font(.caption2.bold())
                        .foregroundStyle(presentation.isSuccessful ? .green : .red)

                    Text(statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Image(systemName: presentation.callSystemImage)
                .font(.title3)
                .foregroundStyle(presentation.isOutgoing ? Color.white : Color.accentColor)
                .frame(width: 30, height: 30)
        }
        .padding(.leading, MessageLayoutMetrics.textHorizontalPadding)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
        .contentShape(.rect)
    }

    // MARK: Private

    private var statusText: String {
        guard let duration = presentation.durationDescription else { return dateText }
        return "\(dateText), \(duration)"
    }
}
