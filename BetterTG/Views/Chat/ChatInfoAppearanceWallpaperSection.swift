// ChatInfoAppearanceWallpaperSection.swift

import PhotosUI
import SwiftUI

/// The Appearance screen's wallpaper, like Telegram's: no theme, a chat theme by its emoji, or a
/// photo chosen from the gallery.
struct ChatInfoAppearanceWallpaperSection: View {
    // MARK: Internal

    let appearance: TelegramChatAppearance

    var body: some View {
        Section {
            ChatInfoChoiceRow(isSelected: appearance.draft.wallpaper == .none) {
                appearance.draft.wallpaper = .none
            } content: {
                Text(.appearanceNoTheme)
            }
            ForEach(appearance.themeNames, id: \.self) { name in
                ChatInfoChoiceRow(isSelected: appearance.draft.wallpaper == .theme(name)) {
                    appearance.draft.wallpaper = .theme(name)
                } content: {
                    Text(verbatim: name)
                }
            }
            PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                HStack {
                    Text(.appearanceChooseFromGallery)
                    if let level = appearance.missingLevel(appearance.levels.customWallpaper) {
                        Text(.appearanceBoostLevel(level))
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if appearance.draft.wallpaper.isCustom {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                    }
                }
                .foregroundStyle(.primary)
                .contentShape(.rect)
            }
        } header: {
            Text(appearance.isChannel ? .appearanceChannelWallpaper : .appearanceGroupWallpaper)
        } footer: {
            Text(appearance.isChannel ? .appearanceChannelWallpaperFooter : .appearanceGroupWallpaperFooter)
        }
        .task(id: pickedPhotoItem) { await loadPickedPhoto() }
    }

    // MARK: Private

    @State private var pickedPhotoItem: PhotosPickerItem?

    private func loadPickedPhoto() async {
        guard let pickedPhotoItem,
              let data = try? await pickedPhotoItem.loadTransferable(type: Data.self) else { return }
        appearance.pickWallpaperPhoto(data)
        self.pickedPhotoItem = nil
    }
}
