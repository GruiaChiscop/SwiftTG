// ChatInfoCustomEmojiChoicePack.swift

import SwiftUI
import TDLibKit

/// One emoji pack in a single-choice custom emoji picker, loaded when opened.
struct ChatInfoCustomEmojiChoicePack: View {
    // MARK: Internal

    let pack: StickerSetInfo
    let store: TelegramCustomEmojiReactions
    let service: any TelegramService
    let selection: TdInt64
    let onPick: (TdInt64) -> Void

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            if let stickers = store.packStickers[pack.id] {
                ForEach(stickers, id: \.id) { sticker in
                    if let id = TelegramCustomEmojiReactions.customEmojiId(sticker) {
                        ChatInfoChoiceRow(isSelected: id == selection) {
                            onPick(id)
                        } content: {
                            ChatInfoCustomEmojiRow(sticker: sticker, service: service)
                        }
                    }
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .task { await store.loadPack(pack.id) }
            }
        } label: {
            LabeledContent(pack.title, value: pack.size.formatted())
        }
    }

    // MARK: Private

    @State private var isExpanded = false
}
