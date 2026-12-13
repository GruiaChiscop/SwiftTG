// ChatInfoEmojiAvatarView.swift

import SwiftUI
import TDLibKit

/// Telegram's Use an Emoji screen: a preview, the emoji or sticker, the background, and the
/// button that sets it as the group or channel photo.
struct ChatInfoEmojiAvatarView: View {
    // MARK: Lifecycle

    init(
        isChannel: Bool,
        service: any TelegramService,
        onSet: @escaping @MainActor (InputChatPhoto) async throws -> Void,
    ) {
        self.isChannel = isChannel
        self.service = service
        self.onSet = onSet
        _avatar = State(initialValue: TelegramEmojiAvatar(service: service))
    }

    // MARK: Internal

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    preview
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                Section {
                    Button { showsChooser = true } label: {
                        HStack {
                            if let selected = avatar.selected {
                                ChatInfoCustomEmojiRow(sticker: selected, service: service)
                            } else {
                                ProgressView(.chatInfoLoading)
                            }
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(.primary)
                        .contentShape(.rect)
                    }
                } header: {
                    Text(.emojiAvatarEmojiOrSticker)
                }
                Section {
                    ForEach(TelegramEmojiAvatar.backgrounds) { background in
                        ChatInfoChoiceRow(isSelected: background == avatar.background) {
                            avatar.background = background
                        } content: {
                            backgroundRow(background)
                        }
                    }
                } header: {
                    Text(.emojiAvatarBackground)
                }
                Section {
                    Button(isChannel ? .emojiAvatarSetChannelPhoto : .emojiAvatarSetGroupPhoto, action: set)
                        .disabled(avatar.selected == nil || isSetting)
                }
            }
            .navigationTitle(Text(.chatEditUseEmoji))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel, role: .cancel) { dismiss() }
                }
            }
            .navigationDestination(isPresented: $showsChooser) {
                ChatInfoEmojiAvatarChoiceView(avatar: avatar, service: service)
            }
            .task { await avatar.load() }
            .alert(Text(premiumMessage), isPresented: $showsPremiumNeeded) {}
            .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
                Text(errorMessage)
            }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var avatar: TelegramEmojiAvatar
    @State private var showsChooser = false
    @State private var showsPremiumNeeded = false
    @State private var premiumMessage = LocalizedStringResource.emojiAvatarPremiumNeededBackground
    @State private var isSetting = false
    @State private var showsError = false
    @State private var errorMessage = ""

    private let isChannel: Bool
    private let service: any TelegramService
    private let onSet: @MainActor (InputChatPhoto) async throws -> Void

    private var preview: some View {
        ZStack {
            gradient(avatar.background)
            if let selected = avatar.selected {
                TelegramStickerView(sticker: selected, service: service, maxSide: 100)
                    .frame(width: 100, height: 100)
            }
        }
        .frame(width: 160, height: 160)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }

    private func backgroundRow(_ background: TelegramEmojiAvatar.Background) -> some View {
        HStack {
            gradient(background)
                .frame(width: 28, height: 28)
                .clipShape(.circle)
                .accessibilityHidden(true)
            Text(.emojiAvatarBackgroundNumber(background.id + 1))
            if background.isPremium, !avatar.isPremium {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func gradient(_ background: TelegramEmojiAvatar.Background) -> LinearGradient {
        LinearGradient(
            colors: [Color(topicIconRGB: background.topColor), Color(topicIconRGB: background.bottomColor)],
            startPoint: .top,
            endPoint: .bottom,
        )
    }

    private func set() {
        // Like Telegram, without Premium a locked background or a sticker says so instead.
        if let needed = avatar.premiumNeeded {
            premiumMessage =
                switch needed {
                case .background: .emojiAvatarPremiumNeededBackground
                case .sticker: .emojiAvatarPremiumNeededSticker
                }
            showsPremiumNeeded = true
            return
        }
        guard let photo = avatar.photo else { return }
        isSetting = true
        Task {
            defer { isSetting = false }
            do {
                try await onSet(photo)
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
