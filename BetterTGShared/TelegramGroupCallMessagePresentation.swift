// TelegramGroupCallMessagePresentation.swift

import Foundation
import TDLibKit

// MARK: - TelegramGroupCallMessagePresentation

/// Presentation rules for standalone conference messages. Telegram keeps a new unanswered
/// conference in its incoming/outgoing state for 30 seconds, then presents it as missed.
struct TelegramGroupCallMessagePresentation: Equatable {
    // MARK: Lifecycle

    init(
        content: MessageGroupCall,
        isOutgoing: Bool,
        messageDate: Int,
        now: Foundation.Date = Foundation.Date(),
    ) {
        self.isOutgoing = isOutgoing
        self.isVideo = content.isVideo
        self.duration = content.duration
        self.participantCount = content.otherParticipantIds.isEmpty
            ? nil
            : content.otherParticipantIds.count + 1

        let hasTimedOut = content.duration == 0
            && messageDate < Int(now.timeIntervalSince1970) - Self.missedTimeout
        if content.wasMissed {
            self.title = String(localized: .groupCallMessageDeclined)
            self.isSuccessful = false
        } else if hasTimedOut {
            self.title = String(localized: .groupCallMessageMissed)
            self.isSuccessful = false
        } else {
            self.title = String(localized: isOutgoing ? .groupCallMessageOutgoing : .groupCallMessageIncoming)
            self.isSuccessful = true
        }
    }

    // MARK: Internal

    static let missedTimeout = 30

    let title: String
    let duration: Int
    let participantCount: Int?
    let isOutgoing: Bool
    let isVideo: Bool
    let isSuccessful: Bool

    var durationDescription: String? {
        guard duration > 1 else { return nil }
        return telegramCallDurationDescription(duration)
    }

    var participantDescription: String? {
        guard let participantCount else { return nil }
        return String(localized: .groupCallParticipants(String(participantCount), participants: participantCount))
    }

    var contentDescription: String {
        [title, durationDescription.map { String(localized: .groupCallMessageDuration($0)) }, participantDescription]
            .compactMap(\.self)
            .joined(separator: ", ")
    }

    var directionSystemImage: String {
        isOutgoing ? "arrow.up.right" : "arrow.down.left"
    }

    var callSystemImage: String {
        isVideo ? "video.fill" : "phone.fill"
    }
}
