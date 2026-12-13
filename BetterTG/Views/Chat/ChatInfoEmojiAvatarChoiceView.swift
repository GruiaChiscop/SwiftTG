// ChatInfoEmojiAvatarChoiceView.swift

import SwiftUI
import TDLibKit

/// Picks the emoji or sticker for Use an Emoji, like Telegram's two tabs: emoji are Telegram's
/// defaults for chat photos, then the user's emoji packs; stickers are favourites, recent ones, then
/// the user's sticker packs. Picking one goes back.
struct ChatInfoEmojiAvatarChoiceView: View {
    // MARK: Internal

    enum Tab: Hashable {
        case emoji
        case stickers
    }

    let avatar: TelegramEmojiAvatar
    let service: any TelegramService

    var body: some View {
        Form {
            Section {
                Picker(String(localized: .emojiAvatarEmojiOrSticker), selection: $tab) {
                    Text(.emojiAvatarEmoji).tag(Tab.emoji)
                    Text(.emojiAvatarStickers).tag(Tab.stickers)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            switch tab {
            case .emoji:
                emoji
            case .stickers:
                stickers
            }
        }
        .navigationTitle(Text(.emojiAvatarEmojiOrSticker))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let selected = avatar.selected, !TelegramEmojiAvatar.isCustomEmoji(selected) {
                tab = .stickers
            }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var tab = Tab.emoji

    @ViewBuilder private var emoji: some View {
        if let defaults = avatar.defaultEmoji {
            if !defaults.isEmpty {
                Section { rows(defaults) }
            }
            if !avatar.emojiPacks.isEmpty {
                Section {
                    ForEach(avatar.emojiPacks, id: \.id) { pack in
                        packGroup(pack)
                    }
                }
            }
        } else {
            ProgressView(.chatInfoLoading)
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var stickers: some View {
        if avatar.favouriteStickers.isEmpty, avatar.recentStickers.isEmpty, avatar.stickerPacks.isEmpty {
            ContentUnavailableView(String(localized: .editorStickersNoStickers), systemImage: "face.smiling")
        } else {
            if !avatar.favouriteStickers.isEmpty {
                Section {
                    rows(avatar.favouriteStickers)
                } header: {
                    Text(.editorStickersFavourites)
                }
            }
            if !avatar.recentStickers.isEmpty {
                Section {
                    rows(avatar.recentStickers)
                } header: {
                    Text(.editorStickersRecent)
                }
            }
            if !avatar.stickerPacks.isEmpty {
                Section {
                    ForEach(avatar.stickerPacks, id: \.id) { pack in
                        packGroup(pack)
                    }
                }
            }
        }
    }

    private func packGroup(_ pack: StickerSetInfo) -> some View {
        ChatInfoEmojiAvatarPackGroup(pack: pack, avatar: avatar) { stickers in
            rows(stickers)
        }
    }

    private func rows(_ stickers: [Sticker]) -> some View {
        ForEach(stickers, id: \.sticker.id) { sticker in
            ChatInfoChoiceRow(isSelected: sticker.sticker.id == avatar.selected?.sticker.id) {
                avatar.selected = sticker
                dismiss()
            } content: {
                ChatInfoCustomEmojiRow(sticker: sticker, service: service)
            }
        }
    }
}
