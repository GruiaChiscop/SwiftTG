// ChatInfoCustomEmojiChoiceView.swift

import SwiftUI
import TDLibKit

/// Picks one custom emoji, like Telegram's logo and emoji status pickers: a way to remove it,
/// Telegram's defaults, then the user's emoji packs. Picking one goes back.
struct ChatInfoCustomEmojiChoiceView: View {
    // MARK: Internal

    let title: LocalizedStringResource
    let removeTitle: LocalizedStringResource
    let source: ChatInfoCustomEmojiChoiceSource
    let store: TelegramCustomEmojiReactions
    let service: any TelegramService

    @Binding var selection: TdInt64

    var body: some View {
        Form {
            if selection != 0 {
                Section {
                    Button(removeTitle) { pick(0) }
                }
            }
            if let defaults {
                if !defaults.isEmpty {
                    Section {
                        ForEach(defaults, id: \.id) { sticker in
                            if let id = TelegramCustomEmojiReactions.customEmojiId(sticker) {
                                ChatInfoChoiceRow(isSelected: id == selection) {
                                    pick(id)
                                } content: {
                                    ChatInfoCustomEmojiRow(sticker: sticker, service: service)
                                }
                            }
                        }
                    }
                }
            } else {
                ProgressView(.chatInfoLoading)
                    .frame(maxWidth: .infinity)
            }
            if let packs = store.packs, !packs.isEmpty {
                Section {
                    ForEach(packs, id: \.id) { pack in
                        ChatInfoCustomEmojiChoicePack(
                            pack: pack,
                            store: store,
                            service: service,
                            selection: selection,
                            onPick: pick,
                        )
                    }
                }
            }
        }
        .navigationTitle(Text(title))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var defaults: [Sticker]?

    private func load() async {
        defaults = await (try? source.defaults(service: service)) ?? []
        await store.loadPacks()
    }

    private func pick(_ id: TdInt64) {
        selection = id
        dismiss()
    }
}
