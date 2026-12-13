// ChatInfoEmojiAvatarPackGroup.swift

import SwiftUI
import TDLibKit

/// One emoji or sticker pack in the Use an Emoji picker, loaded when opened.
struct ChatInfoEmojiAvatarPackGroup<Rows: View>: View {
    // MARK: Internal

    let pack: StickerSetInfo
    let avatar: TelegramEmojiAvatar
    @ViewBuilder let rows: ([Sticker]) -> Rows

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            if let stickers = avatar.packStickers[pack.id] {
                rows(stickers)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .task { await avatar.loadPack(pack.id) }
            }
        } label: {
            LabeledContent(pack.title, value: pack.size.formatted())
        }
    }

    // MARK: Private

    @State private var isExpanded = false
}
