// CallControlsView.swift

import SwiftUI

// MARK: - CallControlsView

struct CallControlsView: View {
    let session: TelegramCallSession
    let isCompact: Bool
    let showConferenceMessages: () -> Void
    let endCall: () -> Void

    @Binding var showsConferenceEndConfirmation: Bool
    @Binding var showsConferenceLeaveConfirmation: Bool

    var body: some View {
        let controlsLayout = isCompact
            ? AnyLayout(VStackLayout(spacing: 20))
            : AnyLayout(HStackLayout(spacing: 0))

        controlsLayout {
            if session.isLocalVideoEnabled, !session.isScreenSharing {
                CallControlButton(
                    systemImage: "arrow.triangle.2.circlepath.camera",
                    label: String(localized: .callControlFlip),
                    showsLabel: !isCompact,
                    action: session.flipCamera,
                )
                .frame(maxWidth: isCompact ? nil : .infinity)
            } else {
                CallAudioRouteControl(
                    routes: session.availableAudioRoutes,
                    selectedRoute: session.selectedAudioRoute,
                    showsLabel: !isCompact,
                    select: session.selectAudioRoute,
                )
                .frame(maxWidth: isCompact ? nil : .infinity)
            }

            CallControlButton(
                systemImage: session.isScreenSharing ? "rectangle.on.rectangle.slash" : "video.fill",
                label: String(localized: session.isScreenSharing ? .callControlStopSharing : .callControlVideo),
                isActive: session.isLocalVideoEnabled,
                isEnabled: session.canToggleVideo,
                showsLabel: !isCompact,
                action: session.toggleVideo,
            )
            .frame(maxWidth: isCompact ? nil : .infinity)

            if session.shouldShowConferenceRaiseHandControl {
                CallControlButton(
                    systemImage: "hand.raised.fill",
                    label: String(localized: .callControlRaiseHand),
                    isActive: session.isConferenceHandRaised,
                    isEnabled: session.canRaiseConferenceHand,
                    showsLabel: !isCompact,
                    action: session.raiseConferenceHand,
                )
                .frame(maxWidth: isCompact ? nil : .infinity)
            } else {
                CallControlButton(
                    systemImage: session.isMuted ? "mic.slash.fill" : "mic.fill",
                    label: String(localized: .callControlMute),
                    isActive: session.isMuted,
                    isEnabled: session.canToggleMute,
                    showsLabel: !isCompact,
                    action: session.toggleMute,
                )
                .frame(maxWidth: isCompact ? nil : .infinity)
            }

            if session.showsConferenceCallUI, session.areConferenceMessagesAvailable {
                CallControlButton(
                    systemImage: "message.fill",
                    label: String(localized: .callControlMessage),
                    showsLabel: !isCompact,
                    action: showConferenceMessages,
                )
                .frame(maxWidth: isCompact ? nil : .infinity)
            }

            CallControlButton(
                systemImage: "phone.down.fill",
                label: String(localized: .callControlEnd),
                isDestructive: true,
                showsLabel: !isCompact,
                action: endCall,
            )
            .frame(maxWidth: isCompact ? nil : .infinity)
        }
        .frame(maxWidth: isCompact ? nil : 420)
        .alert(Text(.callLeaveVoiceChat), isPresented: $showsConferenceLeaveConfirmation) {
            Button(.callEndVoiceChat, role: .destructive) {
                showsConferenceEndConfirmation = true
            }
            Button(.callLeaveVoiceChat, action: session.end)
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(.callLeaveVoiceChatMessage)
        }
        .alert(Text(.callEndVoiceChat), isPresented: $showsConferenceEndConfirmation) {
            Button(.callControlEnd, role: .destructive, action: session.endConferenceForEveryone)
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(.callEndVoiceChatMessage)
        }
    }
}
