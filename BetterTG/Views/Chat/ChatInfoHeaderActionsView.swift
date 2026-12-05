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
    let onMuteButtonTapped: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if canStartAudioCall {
                Button(action: startAudioCall) {
                    VStack(spacing: 4) {
                        Image(systemName: "phone.fill")
                        Text(.chatInfoCall)
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }

            if canStartVideoCall {
                Button(action: startVideoCall) {
                    VStack(spacing: 4) {
                        Image(systemName: "video.fill")
                        Text(.chatInfoVideo)
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }

            Button(action: onMuteButtonTapped) {
                VStack(spacing: 4) {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    Text(isMuted ? .chatInfoUnmute : .chatInfoMute)
                        .font(.caption)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)

            Button(action: search) {
                VStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                    Text(.chatInfoSearch)
                        .font(.caption)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
        }
    }
}
