// ConferenceAccessibilityAnnouncer.swift

import TDLibKit
import UIKit

// MARK: - ConferenceAccessibilityAnnouncer

/// Serializes VoiceOver announcements for live conference participant changes. Initial participant
/// loading is deliberately ignored so joining an existing call doesn't read the entire roster.
@MainActor final class ConferenceAccessibilityAnnouncer {
    // MARK: Lifecycle

    init(service: any TelegramService) {
        self.service = service
    }

    // MARK: Internal

    func enableAfterInitialSnapshot() {
        reset()
        let generation = generation
        activationTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            guard let self, self.generation == generation else { return }
            isEnabled = true
            activationTask = nil
        }
    }

    func reset() {
        generation = UUID()
        isEnabled = false
        activationTask?.cancel()
        activationTask = nil
        announcementTask?.cancel()
        announcementTask = nil
        pendingAnnouncements.removeAll(keepingCapacity: false)
    }

    func participantChanged(
        previous: GroupCallParticipant?,
        current: GroupCallParticipant?,
    ) {
        guard isEnabled,
              UIAccessibility.isVoiceOverRunning,
              let participant = current ?? previous,
              !participant.isCurrentUser
        else { return }

        if previous == nil, current != nil {
            enqueue(participant.participantId, event: .joined)
            return
        }
        if previous != nil, current == nil {
            enqueue(participant.participantId, event: .left)
            return
        }
        guard let previous, let current else { return }

        if previous.isMutedForAllUsers != current.isMutedForAllUsers {
            enqueue(
                participant.participantId,
                event: current.isMutedForAllUsers ? .microphoneOff : .microphoneOn,
            )
        }
        if previous.isHandRaised != current.isHandRaised {
            enqueue(
                participant.participantId,
                event: current.isHandRaised ? .handRaised : .handLowered,
            )
        }

        let previousCamera = previous.videoInfo
        let currentCamera = current.videoInfo
        if (previousCamera == nil) != (currentCamera == nil) {
            enqueue(
                participant.participantId,
                event: currentCamera == nil ? .cameraOff : .cameraOn,
            )
        } else if let previousCamera, let currentCamera,
                  previousCamera.isPaused != currentCamera.isPaused
        {
            enqueue(
                participant.participantId,
                event: currentCamera.isPaused ? .cameraPaused : .cameraOn,
            )
        }

        let wasSharingScreen = previous.screenSharingVideoInfo != nil
        let isSharingScreen = current.screenSharingVideoInfo != nil
        if wasSharingScreen != isSharingScreen {
            enqueue(
                participant.participantId,
                event: isSharingScreen ? .screenSharingStarted : .screenSharingStopped,
            )
        }
    }

    // MARK: Private

    /// One full sentence per event, so translations can place the name anywhere.
    private enum Event {
        case joined
        case left
        case microphoneOff
        case microphoneOn
        case handRaised
        case handLowered
        case cameraOff
        case cameraOn
        case cameraPaused
        case screenSharingStarted
        case screenSharingStopped

        // MARK: Internal

        func announcement(name: String) -> String {
            switch self {
            case .joined: String(localized: .conferenceAnnounceJoined(name))
            case .left: String(localized: .conferenceAnnounceLeft(name))
            case .microphoneOff: String(localized: .conferenceAnnounceMicOff(name))
            case .microphoneOn: String(localized: .conferenceAnnounceMicOn(name))
            case .handRaised: String(localized: .conferenceAnnounceHandRaised(name))
            case .handLowered: String(localized: .conferenceAnnounceHandLowered(name))
            case .cameraOff: String(localized: .conferenceAnnounceCameraOff(name))
            case .cameraOn: String(localized: .conferenceAnnounceCameraOn(name))
            case .cameraPaused: String(localized: .conferenceAnnounceCameraPaused(name))
            case .screenSharingStarted: String(localized: .conferenceAnnounceScreenStarted(name))
            case .screenSharingStopped: String(localized: .conferenceAnnounceScreenStopped(name))
            }
        }
    }

    private let service: any TelegramService
    private var generation = UUID()
    private var isEnabled = false
    private var activationTask: Task<Void, Never>?
    private var announcementTask: Task<Void, Never>?
    private var pendingAnnouncements = [(participantId: MessageSender, event: Event)]()
    private var cachedNames = [MessageSender: String]()

    private func enqueue(
        _ participantId: MessageSender,
        event: Event,
    ) {
        pendingAnnouncements.append((participantId, event))
        guard announcementTask == nil else { return }
        let generation = generation
        announcementTask = Task { [weak self] in
            await self?.processAnnouncements(generation: generation)
        }
    }

    private func processAnnouncements(generation: UUID) async {
        while self.generation == generation, !pendingAnnouncements.isEmpty {
            let announcement = pendingAnnouncements.removeFirst()
            let name = await participantName(announcement.participantId)
            guard self.generation == generation, !Task.isCancelled else { return }

            do {
                try await Task.sleep(for: .milliseconds(300))
            } catch {
                return
            }
            guard self.generation == generation,
                  UIAccessibility.isVoiceOverRunning
            else { return }

            let text = announcement.event.announcement(name: name)
            UIAccessibility.post(notification: .announcement, argument: text)
        }
        guard self.generation == generation else { return }
        announcementTask = nil
    }

    private func participantName(_ participantId: MessageSender) async -> String {
        if let cachedName = cachedNames[participantId] {
            return cachedName
        }

        let name: String
        do {
            name =
                switch participantId {
                case .messageSenderUser(let sender):
                    try await telegramUserDisplayName(service.getUser(userId: sender.userId))
                case .messageSenderChat(let sender):
                    try await service.getChat(chatId: sender.chatId).title
                }
        } catch is CancellationError {
            return String(localized: .conferenceParticipantFallbackName)
        } catch {
            log("[GroupCall] couldn't resolve participant name for accessibility: \(error)")
            return String(localized: .conferenceParticipantFallbackName)
        }
        guard !Task.isCancelled else { return String(localized: .conferenceParticipantFallbackName) }
        cachedNames[participantId] = name
        return name
    }
}
