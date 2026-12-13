// ChatInfoCustomEmojiPackGroup.swift

import SwiftUI
import TDLibKit

/// One emoji pack on the custom reactions picker: its emoji as switches, loaded when opened.
struct ChatInfoCustomEmojiPackGroup: View {
    // MARK: Internal

    let pack: StickerSetInfo
    let store: TelegramCustomEmojiReactions
    let service: any TelegramService
    let isPicked: (TdInt64) -> Binding<Bool>

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            if let stickers = store.packStickers[pack.id] {
                ForEach(stickers, id: \.id) { sticker in
                    if let id = TelegramCustomEmojiReactions.customEmojiId(sticker) {
                        Toggle(isOn: isPicked(id)) {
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
