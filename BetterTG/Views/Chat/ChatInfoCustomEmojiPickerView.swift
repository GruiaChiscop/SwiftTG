// ChatInfoCustomEmojiPickerView.swift

import SwiftUI
import TDLibKit

/// Picks custom emoji reactions for a channel from the user's emoji packs, each pack a disclosure
/// group. Telegram's limits apply: 100 reactions in all, and as many custom emoji as the channel's
/// boost level.
struct ChatInfoCustomEmojiPickerView: View {
    // MARK: Internal

    @Binding var reactions: TelegramReactionSettings

    let store: TelegramCustomEmojiReactions
    let service: any TelegramService

    var body: some View {
        Form {
            if let packs = store.packs {
                if packs.isEmpty {
                    ContentUnavailableView(String(localized: .chatReactionsNoEmojiPacks), systemImage: "face.smiling")
                } else {
                    ForEach(packs, id: \.id) { pack in
                        ChatInfoCustomEmojiPackGroup(pack: pack, store: store, service: service, isPicked: picked)
                    }
                }
            } else {
                ProgressView(.chatInfoLoading)
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(Text(.chatReactionsAddCustom))
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.loadPacks() }
        .toast($toast)
    }

    // MARK: Private

    @State private var toast: String?

    private func picked(_ id: TdInt64) -> Binding<Bool> {
        Binding {
            reactions.customEmojiIds.contains(id)
        } set: { isPicked in
            if isPicked {
                add(id)
            } else {
                reactions.customEmojiIds.removeAll { $0 == id }
            }
        }
    }

    private func add(_ id: TdInt64) {
        guard reactions.pickedCount < TelegramReactionSettings.maxReactionTotal else {
            toast = String(localized: .chatReactionsMaxReached)
            return
        }
        let count = reactions.customEmojiIds.count + 1
        if let level = store.boostLevel, count > level {
            toast = String(localized: .chatReactionsBoostRequired(count, count))
            return
        }
        reactions.customEmojiIds.append(id)
    }
}
