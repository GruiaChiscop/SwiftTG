// ChatInfoIdentitySection.swift

import SwiftUI

/// The header block: avatar, title, trust badges, status/member-count line, and the
/// call / video / search action row. Permission alerts are owned by `ChatInfoView`.
struct ChatInfoIdentitySection: View {
    // MARK: Internal

    let info: TelegramChatInfoData?
    let isMuted: Bool
    let onMicrophonePermissionDenied: () -> Void
    let onCameraPermissionDenied: () -> Void
    /// Mutes for the chosen duration, in seconds; 0 unmutes.
    let onMuteDurationSelected: (Int) -> Void
    let mutedUntil: Date?
    let onMuteUntil: () -> Void
    let isSoundEnabled: Bool
    let onSetSoundEnabled: (Bool) -> Void
    let onCustomise: (() -> Void)?

    var body: some View {
        Section {
            VStack(spacing: 12) {
                VStack(spacing: 12) {
                    ProfileImageView(
                        photo: chat.chat.photo?.big,
                        minithumbnail: chat.chat.photo?.minithumbnail,
                        title: chat.displayTitle,
                        userId: chat.chat.id,
                        fontSize: 36,
                        isSavedMessages: chat.isSavedMessages,
                    )
                    .frame(width: 100, height: 100)
                    .accessibilityHidden(true)

                    Text(chat.displayTitle)
                        .font(.title.weight(.medium))
                        .multilineTextAlignment(.center)

                    if let info {
                        badges(info)
                    }

                    Text(subtitle)
                        .font(.body)
                        // Blue exactly while the subtitle is the peer's "Online" presence line.
                        .foregroundStyle(chatVM.actionStatus.isEmpty && chatVM.isPeerOnline ? .blue : .secondary)
                }
                .accessibilityElement(children: .combine)

                ChatInfoHeaderActionsView(
                    canStartAudioCall: info?.canStartAudioCall == true,
                    canStartVideoCall: info?.canStartVideoCall == true,
                    isMuted: isMuted,
                    startAudioCall: startAudioCall,
                    startVideoCall: startVideoCall,
                    search: openConversationSearch,
                    mute: onMuteDurationSelected,
                    unmute: { onMuteDurationSelected(0) },
                    mutedUntil: mutedUntil,
                    muteUntil: onMuteUntil,
                    isSoundEnabled: isSoundEnabled,
                    setSoundEnabled: onSetSoundEnabled,
                    customise: onCustomise,
                )
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    // MARK: Private

    @Environment(ChatVM.self) private var chatVM
    @Environment(\.dismiss) private var dismiss

    private var chat: CustomChat { chatVM.customChat }

    private var status: String {
        !chatVM.actionStatus.isEmpty ? chatVM.actionStatus : chatVM.conversationStatus
    }

    /// A typing/online status when there is one, otherwise a member count for groups/channels
    /// (Telegram shows "12,345 members" rather than "Group").
    private var subtitle: String {
        if !status.isEmpty {
            return status
        }
        if chat.kind == .group || chat.kind == .channel, let memberCount = info?.memberCount {
            return String(
                localized: chat.kind == .channel
                    ? .chatInfoSubscriberCount(memberCount)
                    : .chatInfoMemberCount(memberCount),
            )
        }
        return chat.kind.title
    }

    @ViewBuilder private func badges(_ info: TelegramChatInfoData) -> some View {
        if info.isScam || info.isFake || info.isVerified || info.isPremium {
            HStack(spacing: 6) {
                if info.isScam {
                    badgeCapsule(.chatInfoScam)
                }
                if info.isFake {
                    badgeCapsule(.chatInfoFake)
                }
                if info.isVerified {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.blue)
                        .accessibilityLabel(Text(.chatInfoVerified))
                }
                if info.isPremium {
                    Image(systemName: "star.circle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel(Text(.chatInfoPremium))
                }
            }
            .font(.subheadline)
        }
    }

    private func badgeCapsule(_ text: LocalizedStringResource) -> some View {
        Text(text)
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.red, in: Capsule())
    }

    private func startAudioCall() {
        guard let userId = info?.callUserId, info?.canStartAudioCall == true else { return }
        CallKitManager.shared.startOutgoingCall(
            userId: userId,
            displayName: chat.displayTitle,
            onMicrophonePermissionDenied: onMicrophonePermissionDenied,
        )
    }

    private func startVideoCall() {
        guard let userId = info?.callUserId, info?.canStartVideoCall == true else { return }
        CallKitManager.shared.startOutgoingCall(
            userId: userId,
            displayName: chat.displayTitle,
            isVideo: true,
            onMicrophonePermissionDenied: onMicrophonePermissionDenied,
            onCameraPermissionDenied: onCameraPermissionDenied,
        )
    }

    private func openConversationSearch() {
        dismiss()
        Task { @MainActor in
            await Task.yield()
            chatVM.beginConversationSearch()
        }
    }
}
