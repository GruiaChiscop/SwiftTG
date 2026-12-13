// ChatInfoAppearanceView.swift

import SwiftUI
import TDLibKit

/// Telegram's Appearance screen for a group or channel, in its order: the profile colour and logo,
/// the group's emoji pack, the emoji status, the group's sticker set, the channel's name colour
/// and replies logo, then the wallpaper. Everything but the sticker set applies together with
/// Apply Changes. The colours aren't labelled for VoiceOver yet, which a note only VoiceOver
/// reads says.
struct ChatInfoAppearanceView: View {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService, onApplied: @escaping () -> Void) {
        _appearance = State(initialValue: TelegramChatAppearance(chatId: chatId, service: service))
        _emoji = State(initialValue: TelegramCustomEmojiReactions(chatId: chatId, service: service))
        self.service = service
        self.onApplied = onApplied
    }

    // MARK: Internal

    var body: some View {
        Form {
            if appearance.isLoaded {
                profileSection
                if appearance.draft.profileColorId != -1 {
                    Section {
                        Button(.appearanceResetProfileColor, action: resetProfileColor)
                    }
                }
                if !appearance.isChannel {
                    emojiPackSection
                }
                emojiStatusSection
                if !appearance.isChannel, appearance.canSetStickerSet {
                    stickerSetSection
                }
                if appearance.isChannel {
                    nameSection
                }
                ChatInfoAppearanceWallpaperSection(appearance: appearance)
            } else {
                ProgressView(.chatInfoLoading)
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(Text(.chatAppearanceTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .bottomBar) {
                Button(.appearanceApply, action: apply)
                    .disabled(!appearance.isLoaded || appearance.isApplying)
            }
        }
        .modifier(ChatInfoUnsavedReactionsGuard(
            message: appearance.isChannel ? .appearanceUnsavedChannelMessage : .appearanceUnsavedGroupMessage,
            isGuarding: appearance.hasChanges,
            isApplying: appearance.isApplying,
            onApply: apply,
            onDiscard: discard,
        ))
        .navigationDestination(item: $emojiPicker) { picker in
            emojiPickerView(picker)
        }
        .navigationDestination(isPresented: $showsEmojiPack) {
            ChatInfoStickerSetChoiceView(isEmoji: true, initialId: appearance.draft.emojiPackId, service: service) {
                appearance.draft.emojiPackId = $0
            }
        }
        .navigationDestination(isPresented: $showsStickerSet) {
            ChatInfoStickerSetChoiceView(
                isEmoji: false,
                initialId: appearance.stickerSetId,
                service: service,
                onSave: appearance.setStickerSet,
            )
        }
        .task { await load() }
        .task(id: pickedEmojiIds) { await emoji.loadPicked(pickedEmojiIds) }
        .task(id: appearance.draft.emojiPackId) {
            emojiPackTitle = await setTitle(appearance.draft.emojiPackId)
        }
        .task(id: appearance.stickerSetId) {
            stickerSetTitle = await setTitle(appearance.stickerSetId)
        }
        .onReceive(service.accentColorsPublisher) { appearance.receive($0) }
        .onReceive(service.profileAccentColorsPublisher) { appearance.receive($0) }
        .onReceive(service.emojiChatThemesPublisher) { appearance.receive($0) }
        .sheet(item: $boostLevels, onDismiss: refreshBoostLevel) { store in
            ChatInfoBoostLevelsView(store: store) { toast = $0 }
        }
        .toast($toast)
        .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    /// Which custom emoji picker is open.
    private enum EmojiPicker: Hashable {
        case profileIcon
        case nameIcon
        case status
    }

    @Environment(\.dismiss) private var dismiss
    @State private var appearance: TelegramChatAppearance
    @State private var emoji: TelegramCustomEmojiReactions
    @State private var emojiPicker: EmojiPicker?
    @State private var showsEmojiPack = false
    @State private var showsStickerSet = false
    @State private var emojiPackTitle: String?
    @State private var stickerSetTitle: String?
    @State private var boostLevels: TelegramBoostLevels?
    @State private var toast: String?
    @State private var errorMessage: String?
    @State private var showsError = false

    private let service: any TelegramService
    private let onApplied: () -> Void

    private var pickedEmojiIds: [TdInt64] {
        [appearance.draft.profileIconId, appearance.draft.nameIconId, appearance.draft.emojiStatusId]
            .filter { $0 != 0 }
    }

    /// Read only by VoiceOver: the colours below have no labels yet.
    private var voiceOverNote: some View {
        Color.clear
            .frame(height: 1)
            .accessibilityElement()
            .accessibilityLabel(Text(.appearanceVoiceOverNote))
    }

    private var profileSection: some View {
        Section {
            ChatInfoColorGrid(options: appearance.profileColorOptions, selection: $appearance.draft.profileColorId)
            ChatInfoAppearanceRow(
                title: .appearanceProfileLogo,
                value: emojiText(appearance.draft.profileIconId),
                missingLevel: appearance.missingLevel(appearance.levels.profileIcon),
            ) { emojiPicker = .profileIcon }
        } header: {
            voiceOverNote
        } footer: {
            Text(appearance.isChannel ? .appearanceChannelProfileFooter : .appearanceGroupProfileFooter)
        }
    }

    private var emojiPackSection: some View {
        Section {
            ChatInfoAppearanceRow(
                title: .appearanceGroupEmojiPack,
                value: appearance.draft.emojiPackId == 0 ? nil : emojiPackTitle,
                missingLevel: appearance.missingLevel(appearance.levels.emojiPack),
            ) { showsEmojiPack = true }
        } footer: {
            Text(.appearanceGroupEmojiPackFooter)
        }
    }

    private var emojiStatusSection: some View {
        Section {
            ChatInfoAppearanceRow(
                title: appearance.isChannel ? .appearanceChannelEmojiStatus : .appearanceGroupEmojiStatus,
                value: emojiText(appearance.draft.emojiStatusId),
                missingLevel: appearance.missingLevel(appearance.levels.emojiStatus),
            ) { emojiPicker = .status }
        } footer: {
            Text(appearance.isChannel ? .appearanceChannelEmojiStatusFooter : .appearanceGroupEmojiStatusFooter)
        }
    }

    private var stickerSetSection: some View {
        Section {
            ChatInfoAppearanceRow(
                title: .appearanceGroupStickers,
                value: appearance.stickerSetId == 0 ? nil : stickerSetTitle,
                missingLevel: nil,
            ) { showsStickerSet = true }
        } footer: {
            Text(.appearanceGroupStickersFooter)
        }
    }

    private var nameSection: some View {
        Section {
            ChatInfoColorGrid(options: appearance.nameColorOptions, selection: $appearance.draft.nameColorId)
            ChatInfoAppearanceRow(
                title: .appearanceRepliesLogo,
                value: emojiText(appearance.draft.nameIconId),
                missingLevel: appearance.missingLevel(appearance.levels.nameIcon),
            ) { emojiPicker = .nameIcon }
        } footer: {
            Text(.appearanceNameColorFooter)
        }
    }

    @ViewBuilder private func emojiPickerView(_ picker: EmojiPicker) -> some View {
        switch picker {
        case .profileIcon:
            ChatInfoCustomEmojiChoiceView(
                title: .appearanceProfileLogo,
                removeTitle: .appearanceRemoveIcon,
                source: .logos,
                store: emoji,
                service: service,
                selection: $appearance.draft.profileIconId,
            )
        case .nameIcon:
            ChatInfoCustomEmojiChoiceView(
                title: .appearanceRepliesLogo,
                removeTitle: .appearanceRemoveIcon,
                source: .logos,
                store: emoji,
                service: service,
                selection: $appearance.draft.nameIconId,
            )
        case .status:
            ChatInfoCustomEmojiChoiceView(
                title: appearance.isChannel ? .appearanceChannelEmojiStatus : .appearanceGroupEmojiStatus,
                removeTitle: .appearanceRemoveStatus,
                source: .statuses,
                store: emoji,
                service: service,
                selection: $appearance.draft.emojiStatusId,
            )
        }
    }

    private func emojiText(_ id: TdInt64) -> String? {
        id == 0 ? nil : emoji.pickedStickers[id]?.emoji
    }

    private func setTitle(_ id: TdInt64) async -> String? {
        guard id != 0 else { return nil }
        return try? await service.getStickerSet(setId: id).title
    }

    private func load() async {
        do {
            try await appearance.load()
        } catch {
            errorMessage = telegramErrorDescription(error)
            showsError = true
        }
    }

    private func resetProfileColor() {
        appearance.draft.profileColorId = -1
        appearance.draft.profileIconId = TdInt64(0)
    }

    private func refreshBoostLevel() {
        Task { await appearance.refreshBoostLevel() }
    }

    /// Like Telegram: nothing changed closes; features above the boost level open the boost
    /// screen.
    private func apply() {
        guard appearance.hasChanges else {
            dismiss()
            return
        }
        if let missing = appearance.missingLevel {
            boostLevels = TelegramBoostLevels(
                chatId: appearance.chatId,
                isOwner: true,
                reason: missing,
                service: service,
            )
            return
        }
        Task {
            do {
                try await appearance.apply()
                onApplied()
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }

    private func discard() {
        appearance.discard()
        dismiss()
    }
}
