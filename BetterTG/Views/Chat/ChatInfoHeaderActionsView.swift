// ChatInfoHeaderActionsView.swift

import SwiftUI

// MARK: - ChatInfoHeaderActionsView

struct ChatInfoHeaderActionsView: View {
    let canStartAudioCall: Bool
    let canStartVideoCall: Bool
    let isMuted: Bool
    let startAudioCall: () -> Void
    let startVideoCall: () -> Void
    let search: () -> Void
    /// Mutes for the chosen duration, in seconds.
    let mute: (Int) -> Void
    let unmute: () -> Void
    /// When a timed mute ends, the Unmute button's VoiceOver value.
    let mutedUntil: Date?
    let muteUntil: () -> Void
    let isSoundEnabled: Bool
    let setSoundEnabled: (Bool) -> Void
    /// Nil until the chat's info has loaded.
    let customise: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            if canStartAudioCall {
                Button(action: startAudioCall) {
                    VStack(spacing: 4) {
                        Image(systemName: "phone.fill")
                        Text(.chatInfoCall)
                            .font(.caption2)
                    }
                    .modifier(ChatInfoHeaderButtonStyle())
                }
                .buttonStyle(.plain)
            }

            if canStartVideoCall {
                Button(action: startVideoCall) {
                    VStack(spacing: 4) {
                        Image(systemName: "video.fill")
                        Text(.chatInfoVideo)
                            .font(.caption2)
                    }
                    .modifier(ChatInfoHeaderButtonStyle())
                }
                .buttonStyle(.plain)
            }

            // Like Telegram-iOS: Unmute acts at once, Mute opens the mute menu.
            if isMuted {
                Button(action: unmute) {
                    VStack(spacing: 4) {
                        Image(systemName: "speaker.slash.fill")
                        Text(.chatInfoUnmute)
                            .font(.caption2)
                    }
                    .modifier(ChatInfoHeaderButtonStyle())
                }
                .buttonStyle(.plain)
                .modifier(MutedUntilContent(date: mutedUntil))
            } else {
                Menu {
                    TelegramMuteMenuContent(
                        onSelect: mute,
                        onMuteUntil: muteUntil,
                        isSoundEnabled: isSoundEnabled,
                        onSetSoundEnabled: setSoundEnabled,
                        onCustomise: customise,
                    )
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "speaker.wave.2.fill")
                        Text(.chatInfoMute)
                            .font(.caption2)
                    }
                    .modifier(ChatInfoHeaderButtonStyle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
            }

            Button(action: search) {
                VStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                    Text(.chatInfoSearch)
                        .font(.caption2)
                }
                .modifier(ChatInfoHeaderButtonStyle())
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - MutedUntilContent

/// "Muted until 15 Dec 2026 at 14:45" as the Unmute button's VoiceOver value.
private struct MutedUntilContent: ViewModifier {
    let date: Date?

    func body(content: Content) -> some View {
        if let date {
            content.accessibilityValue(
                Text(.chatInfoMutedUntil(date.formatted(date: .abbreviated, time: .shortened))),
            )
        } else {
            content
        }
    }
}
