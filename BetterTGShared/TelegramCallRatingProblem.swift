// TelegramCallRatingProblem.swift

import Foundation

/// Sendable app-level representation of TDLib's generated `CallProblem`, which itself does not
/// declare concurrency conformance.
enum TelegramCallRatingProblem: String, CaseIterable, Identifiable, Sendable {
    case distortedSpeech
    case distortedVideo
    case dropped
    case echo
    case interruptions
    case noise
    case pixelatedVideo
    case silentLocal
    case silentRemote

    // MARK: Internal

    var id: String { rawValue }

    var isVideoRelated: Bool {
        switch self {
        case .distortedVideo, .pixelatedVideo:
            true
        default:
            false
        }
    }

    var title: String {
        switch self {
        case .distortedSpeech:
            String(localized: .callRatingDistortedSpeech)
        case .distortedVideo:
            String(localized: .callRatingDistortedVideo)
        case .dropped:
            String(localized: .callRatingDropped)
        case .echo:
            String(localized: .callRatingEcho)
        case .interruptions:
            String(localized: .callRatingInterruptions)
        case .noise:
            String(localized: .callRatingNoise)
        case .pixelatedVideo:
            String(localized: .callRatingPixelatedVideo)
        case .silentLocal:
            String(localized: .callRatingSilentLocal)
        case .silentRemote:
            String(localized: .callRatingSilentRemote)
        }
    }

    var hashtag: String {
        switch self {
        case .distortedSpeech: "distorted_speech"
        case .distortedVideo: "distorted_video"
        case .dropped: "dropped"
        case .echo: "echo"
        case .interruptions: "interruptions"
        case .noise: "noise"
        case .pixelatedVideo: "pixelated_video"
        case .silentLocal: "silent_local"
        case .silentRemote: "silent_remote"
        }
    }
}
