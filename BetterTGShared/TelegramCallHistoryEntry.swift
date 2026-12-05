// TelegramCallHistoryEntry.swift

import Foundation
import TDLibKit

/// One call/group-call message, classified for the Recent Calls list and its detail view.
struct TelegramCallHistoryEntry: Identifiable, Equatable {
    // MARK: Lifecycle

    init?(message: Message) {
        switch message.content {
        case .messageCall(let content):
            let presentation = TelegramCallMessagePresentation(
                content: content,
                isOutgoing: message.isOutgoing,
            )
            self.isConference = false
            self.isVideo = content.isVideo
            self.duration = content.duration
            self.otherParticipantIds = []
            self.isSuccessful = presentation.isSuccessful
            let missed: Bool =
                if case .callDiscardReasonMissed = content.discardReason {
                    !message.isOutgoing
                } else {
                    false
                }
            self.isMissed = missed

        case .messageGroupCall(let content):
            let presentation = TelegramGroupCallMessagePresentation(
                content: content,
                isOutgoing: message.isOutgoing,
                messageDate: message.date,
            )
            self.isConference = true
            self.isVideo = content.isVideo
            self.duration = content.duration
            self.otherParticipantIds = content.otherParticipantIds
            self.isSuccessful = presentation.isSuccessful
            self.isMissed = !message.isOutgoing && !presentation.isSuccessful

        default:
            return nil
        }

        self.message = message
        self.isOutgoing = message.isOutgoing

        let isCancelled = !isSuccessful && !isMissed
        self.status =
            if isMissed {
                .missed
            } else if isCancelled {
                .cancelled
            } else if message.isOutgoing {
                .outgoing
            } else {
                .incoming
            }
    }

    // MARK: Internal

    enum Status: Equatable {
        case missed
        case cancelled
        case outgoing
        case incoming
    }

    let message: Message
    let isOutgoing: Bool
    let isVideo: Bool
    let isConference: Bool
    let isMissed: Bool
    let isSuccessful: Bool
    let duration: Int
    let otherParticipantIds: [MessageSender]
    let status: Status

    /// One word: "Missed", "Cancelled", "Incoming", "Outgoing".
    var shortStatus: String {
        switch status {
        case .missed: String(localized: .callHistoryStatusMissed)
        case .cancelled: String(localized: .callHistoryStatusCancelled)
        case .outgoing: String(localized: .callHistoryStatusOutgoing)
        case .incoming: String(localized: .callHistoryStatusIncoming)
        }
    }

    /// The short status with " · Video" for video calls, e.g. "Missed · Video".
    var shortStatusWithVideo: String {
        guard isVideo else { return shortStatus }
        return switch status {
        case .missed: String(localized: .callHistoryStatusMissedVideo)
        case .cancelled: String(localized: .callHistoryStatusCancelledVideo)
        case .outgoing: String(localized: .callHistoryStatusOutgoingVideo)
        case .incoming: String(localized: .callHistoryStatusIncomingVideo)
        }
    }

    var id: Int64 { message.id }
    var chatId: Int64 { message.chatId }
    var date: Int { message.date }

    /// VoiceOver phrasing, e.g. "Missed video call", "Incoming group call".
    var spokenType: String {
        let resource: LocalizedStringResource =
            switch (status, isVideo, isConference) {
            case (.missed, false, false): .callHistorySpokenMissedCall
            case (.missed, true, false): .callHistorySpokenMissedVideoCall
            case (.missed, false, true): .callHistorySpokenMissedGroupCall
            case (.missed, true, true): .callHistorySpokenMissedVideoGroupCall
            case (.cancelled, false, false): .callHistorySpokenCancelledCall
            case (.cancelled, true, false): .callHistorySpokenCancelledVideoCall
            case (.cancelled, false, true): .callHistorySpokenCancelledGroupCall
            case (.cancelled, true, true): .callHistorySpokenCancelledVideoGroupCall
            case (.outgoing, false, false): .callHistorySpokenOutgoingCall
            case (.outgoing, true, false): .callHistorySpokenOutgoingVideoCall
            case (.outgoing, false, true): .callHistorySpokenOutgoingGroupCall
            case (.outgoing, true, true): .callHistorySpokenOutgoingVideoGroupCall
            case (.incoming, false, false): .callHistorySpokenIncomingCall
            case (.incoming, true, false): .callHistorySpokenIncomingVideoCall
            case (.incoming, false, true): .callHistorySpokenIncomingGroupCall
            case (.incoming, true, true): .callHistorySpokenIncomingVideoGroupCall
            }
        return String(localized: resource)
    }
}
