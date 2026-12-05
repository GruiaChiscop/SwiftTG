// TelegramCallMessagePresentation.swift

import Foundation
import TDLibKit

// MARK: - TelegramCallMessagePresentation

struct TelegramCallMessagePresentation: Equatable {
    // MARK: Lifecycle

    init(content: MessageCall, isOutgoing: Bool) {
        self.isOutgoing = isOutgoing
        self.isVideo = content.isVideo
        self.duration = content.duration

        let unsuccessful =
            switch content.discardReason {
            case .callDiscardReasonDeclined,
                 .callDiscardReasonDisconnected,
                 .callDiscardReasonMissed:
                true
            case .callDiscardReasonEmpty,
                 .callDiscardReasonHungUp,
                 .callDiscardReasonUpgradeToGroupCall:
                false
            }
        self.isSuccessful = !unsuccessful

        self.title =
            switch content.discardReason {
            case .callDiscardReasonDisconnected:
                Self.cancelledTitle(isVideo: content.isVideo)
            case .callDiscardReasonDeclined,
                 .callDiscardReasonMissed:
                Self.unsuccessfulTitle(isOutgoing: isOutgoing, isVideo: content.isVideo)
            case .callDiscardReasonEmpty,
                 .callDiscardReasonHungUp,
                 .callDiscardReasonUpgradeToGroupCall:
                Self.completedTitle(isOutgoing: isOutgoing, isVideo: content.isVideo)
            }
    }

    // MARK: Internal

    let title: String
    let duration: Int
    let isOutgoing: Bool
    let isVideo: Bool
    let isSuccessful: Bool

    var durationDescription: String? {
        guard duration > 1 else { return nil }
        return telegramCallDurationDescription(duration)
    }

    var contentDescription: String {
        guard let durationDescription else { return title }
        return String(localized: .callMessageWithDuration(title, durationDescription))
    }

    var directionSystemImage: String {
        isOutgoing ? "arrow.up.right" : "arrow.down.left"
    }

    var callSystemImage: String {
        isVideo ? "video.fill" : "phone.fill"
    }

    // MARK: Private

    private static func completedTitle(isOutgoing: Bool, isVideo: Bool) -> String {
        switch (isOutgoing, isVideo) {
        case (true, true): String(localized: .callMessageOutgoingVideo)
        case (true, false): String(localized: .callMessageOutgoing)
        case (false, true): String(localized: .callMessageIncomingVideo)
        case (false, false): String(localized: .callMessageIncoming)
        }
    }

    private static func cancelledTitle(isVideo: Bool) -> String {
        String(localized: isVideo ? .callMessageCancelledVideo : .callMessageCancelled)
    }

    private static func unsuccessfulTitle(isOutgoing: Bool, isVideo: Bool) -> String {
        switch (isOutgoing, isVideo) {
        case (true, true): String(localized: .callMessageCancelledVideo)
        case (true, false): String(localized: .callMessageCancelled)
        case (false, true): String(localized: .callMessageMissedVideo)
        case (false, false): String(localized: .callMessageMissed)
        }
    }
}

func telegramCallDurationDescription(_ seconds: Int) -> String {
    let value = max(1, seconds)
    if value < 60 {
        return String(localized: .callDurationSeconds(value))
    }
    if value < 3600 {
        let minutes = max(1, value / 60)
        return String(localized: .callDurationMinutes(minutes))
    }
    if value < 86400 {
        let hours = max(1, value / 3600)
        return String(localized: .callDurationHours(hours))
    }
    let days = max(1, value / 86400)
    return String(localized: .callDurationDays(days))
}
