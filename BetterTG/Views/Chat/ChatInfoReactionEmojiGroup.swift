// ChatInfoReactionEmojiGroup.swift

import SwiftUI

/// The Available Reactions disclosure group on the Reactions screen: a switch for each emoji,
/// with Telegram's name for it, and how many are allowed out of all.
struct ChatInfoReactionEmojiGroup: View {
    // MARK: Internal

    @Binding var reactions: TelegramReactionSettings

    let service: any TelegramService

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ForEach(reactions.listedEmojis, id: \.self) { emoji in
                Toggle(isOn: $reactions[allows: emoji]) {
                    if let title = titles[emoji] {
                        Text(verbatim: "\(emoji) \(title)")
                    } else {
                        Text(verbatim: emoji)
                    }
                }
            }
        } label: {
            let emojis = reactions.listedEmojis
            LabeledContent(.chatReactionsAvailable, value: "\(emojis.count { reactions[allows: $0] })/\(emojis.count)")
        }
        .task(id: reactions.listedEmojis) { await loadTitles() }
    }

    // MARK: Private

    @State private var isExpanded = false
    /// Telegram's name for each emoji, shown next to it.
    @State private var titles = [String: String]()

    private func loadTitles() async {
        for emoji in reactions.listedEmojis where titles[emoji] == nil {
            guard let reaction = try? await service.getEmojiReaction(emoji: emoji) else { continue }
            guard !Task.isCancelled else { return }
            titles[emoji] = reaction.title
        }
    }
}
