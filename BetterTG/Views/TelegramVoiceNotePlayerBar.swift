// TelegramVoiceNotePlayerBar.swift

import SwiftUI

/// Mirrors `TelegramAudioPlayerBar`'s bottom-bar pattern, but for a voice note played through
/// `Media` rather than a music track through `TelegramAudioPlayer` - the two engines are
/// independent (`MessageVoiceNoteView` stops the other one when starting its own kind), so each
/// gets its own bar rather than one trying to represent both. Skip/speed live here now instead of
/// in the message bubble, matching Telegram-iOS's own bubble (which has neither) - VoiceOver users
/// still reach them from the message itself via its accessibility actions regardless of whether
/// this bar is showing.
struct TelegramVoiceNotePlayerBar: View {
    // MARK: Internal

    var body: some View {
        if !media.savedMediaPath.isEmpty {
            VStack(spacing: 0) {
                ProgressView(
                    value: Double(media.currentTime),
                    total: Double(max(1, media.duration)),
                )
                .accessibilityLabel(Text(.voicePlayerBarPlaybackProgress))
                .accessibilityValue(
                    String(localized: .voicePlayerBarProgress(telegramClockDuration(Int(media.currentTime)), telegramClockDuration(media.duration))),
                )

                HStack(spacing: 12) {
                    Text(.voicePlayerBarVoiceMessage)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button(.voicePlayerBarSkipBackward, systemImage: "gobackward.5") {
                        media.seekBackward()
                    }
                    .labelStyle(.iconOnly)
                    .disabled(!media.allowsSeeking)

                    Button(
                        media.isPlaying ? .voicePlayerBarPause : .voicePlayerBarPlay,
                        systemImage: media.isPlaying ? "pause.fill" : "play.fill",
                    ) {
                        media.togglePlayPause()
                    }
                    .labelStyle(.iconOnly)

                    Button(.voicePlayerBarSkipForward, systemImage: "goforward.5") {
                        media.seekForward()
                    }
                    .labelStyle(.iconOnly)
                    .disabled(!media.allowsSeeking)

                    Button(TelegramVoicePlaybackRateSettings.title(for: media.playbackRate)) {
                        media.cyclePlaybackRate()
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .accessibilityLabel(Text(.voicePlayerBarPlaybackSpeed))
                    .accessibilityValue(TelegramVoicePlaybackRateSettings.title(for: media.playbackRate))

                    Button(.voicePlayerBarClosePlayer, systemImage: "xmark") {
                        media.stop()
                    }
                    .labelStyle(.iconOnly)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(.bar)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(.voicePlayerBarVoiceMessagePlayer))
        }
    }

    // MARK: Private

    @State private var media = Media.shared
}
