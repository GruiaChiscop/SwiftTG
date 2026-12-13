// TelegramReactionSettings.swift

import Foundation
@preconcurrency import TDLibKit

/// Which reactions a group or channel allows, as its Reactions screen edits them.
struct TelegramReactionSettings: Equatable {
    // MARK: Lifecycle

    init() {}

    init(_ reactions: ChatAvailableReactions) {
        switch reactions {
        case .chatAvailableReactionsAll(let all):
            self.mode = .all
            self.maxReactionCount = all.maxReactionCount
        case .chatAvailableReactionsSome(let some):
            self.maxReactionCount = some.maxReactionCount
            for reaction in some.reactions {
                switch reaction {
                case .reactionTypeEmoji(let value):
                    emojis.insert(value.emoji)
                case .reactionTypePaid:
                    self.allowsPaid = true
                case .reactionTypeCustomEmoji(let value):
                    customEmojiIds.append(value.customEmojiId)
                }
            }
            self.mode = emojis.isEmpty && customEmojiIds.isEmpty && !allowsPaid ? .none : .some
        }
    }

    // MARK: Internal

    enum Mode: Hashable {
        case all
        case some
        case none
    }

    static let maxReactionCountRange = 1...11
    /// The most reactions Telegram lets a channel pick.
    static let maxReactionTotal = 100
    /// What Telegram ticks when a group switches to some reactions.
    static let defaultSomeEmojis: Set = ["👍", "👎"]

    /// The ticked emoji when the mode is `.some`.
    var emojis = Set<String>()
    var maxReactionCount = 11
    /// Paid reactions with Telegram Stars, which only channels can turn on.
    var allowsPaid = false
    /// The emoji Telegram offers as reactions, in its order. Not a setting, so not compared.
    var activeEmojis = [String]()
    /// Custom emoji reactions, which only channels can pick, in the order they were added.
    var customEmojiIds = [TdInt64]()

    var mode = Mode.all {
        didSet {
            // Like Telegram, choosing some reactions starts from thumbs up and thumbs down.
            if mode == .some, oldValue != .some {
                emojis = Self.defaultSomeEmojis
            }
        }
    }

    /// The emoji the Reactions screen lists: Telegram's, or until it sends them, the ticked ones.
    var listedEmojis: [String] {
        activeEmojis.isEmpty ? emojis.sorted() : activeEmojis
    }

    /// Reactions on or off, as a channel's switch shows them. On allows every emoji.
    var isEnabled: Bool {
        get { mode != .none }
        set { mode = newValue ? .all : .none }
    }

    /// How many reactions are picked, for Telegram's limit of 100.
    var pickedCount: Int {
        switch mode {
        case .all: activeEmojis.count + customEmojiIds.count
        case .some: emojis.count + customEmojiIds.count
        case .none: 0
        }
    }

    /// Whether this is every standard emoji and nothing else, which Telegram saves for a channel
    /// as all reactions.
    var isEveryEmoji: Bool {
        switch mode {
        case .all: customEmojiIds.isEmpty
        case .some: !activeEmojis.isEmpty && emojis == Set(activeEmojis) && customEmojiIds.isEmpty
        case .none: false
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.mode == rhs.mode
            && lhs.maxReactionCount == rhs.maxReactionCount
            && lhs.allowsPaid == rhs.allowsPaid
            && lhs.customEmojiIds == rhs.customEmojiIds
            && (lhs.mode != .some || lhs.emojis == rhs.emojis)
    }

    /// Whether an emoji can be used. Ticking or unticking one while all are allowed switches to
    /// the ticked ones.
    subscript(allows emoji: String) -> Bool {
        get {
            switch mode {
            case .all: true
            case .some: emojis.contains(emoji)
            case .none: false
            }
        }
        set {
            if mode != .some {
                let ticked = mode == .all ? Set(activeEmojis) : []
                mode = .some
                emojis = ticked
            }
            if newValue {
                emojis.insert(emoji)
            } else {
                emojis.remove(emoji)
            }
        }
    }

    /// The value for TDLib, listing emoji in Telegram's order. All reactions exclude paid and
    /// custom ones, so with those every emoji is listed instead. A channel that ticks every emoji
    /// gets all reactions, as in Telegram.
    func chatAvailableReactions(isChannel: Bool) -> ChatAvailableReactions {
        let paid: [ReactionType] = allowsPaid ? [.reactionTypePaid] : []
        let custom = customEmojiIds
            .map { ReactionType.reactionTypeCustomEmoji(ReactionTypeCustomEmoji(customEmojiId: $0)) }
        let isAll = mode == .all || (isChannel && isEveryEmoji)
        switch mode {
        case _ where isAll && !allowsPaid && custom.isEmpty:
            return .chatAvailableReactionsAll(ChatAvailableReactionsAll(maxReactionCount: maxReactionCount))
        case .all:
            return some(paid + emojiReactions(activeEmojis) + custom)
        case .some:
            let ordered = activeEmojis.filter(emojis.contains) + emojis.subtracting(activeEmojis).sorted()
            return some(paid + emojiReactions(ordered) + custom)
        case .none:
            return some([])
        }
    }

    // MARK: Private

    private func emojiReactions(_ emojis: [String]) -> [ReactionType] {
        emojis.map { .reactionTypeEmoji(ReactionTypeEmoji(emoji: $0)) }
    }

    private func some(_ reactions: [ReactionType]) -> ChatAvailableReactions {
        .chatAvailableReactionsSome(ChatAvailableReactionsSome(
            maxReactionCount: maxReactionCount,
            reactions: reactions,
        ))
    }
}
