// MessageGroupCallView.swift

import SwiftUI
import TDLibKit

// MARK: - MessageGroupCallView

struct MessageGroupCallView: View {
    // MARK: Internal

    let content: MessageGroupCall
    let isOutgoing: Bool
    let messageDate: Int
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

                if let participantDescription = presentation.participantDescription {
                    Text(participantDescription)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Image(systemName: presentation.callSystemImage)
                .font(.title3)
                .foregroundStyle(isOutgoing ? Color.white : Color.accentColor)
                .frame(width: 30, height: 30)
        }
        .padding(.leading, MessageLayoutMetrics.textHorizontalPadding)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
        .contentShape(.rect)
        .task(id: messageDate) {
            guard content.duration == 0, !content.wasMissed else { return }
            let deadline = Foundation.Date(
                timeIntervalSince1970: TimeInterval(messageDate + TelegramGroupCallMessagePresentation.missedTimeout),
            )
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { return }
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled else { return }
            now = Foundation.Date()
        }
    }

    // MARK: Private

    @State private var now = Foundation.Date()

    private var presentation: TelegramGroupCallMessagePresentation {
        TelegramGroupCallMessagePresentation(
            content: content,
            isOutgoing: isOutgoing,
            messageDate: messageDate,
            now: now,
        )
    }

    private var statusText: String {
        guard let duration = presentation.durationDescription else { return dateText }
        return "\(dateText), \(duration)"
    }
}
