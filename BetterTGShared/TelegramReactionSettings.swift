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
                case .reactionTypeCustomEmoji:
                    customReactions.append(reaction)
                }
            }
            self.mode = emojis.isEmpty && customReactions.isEmpty && !allowsPaid ? .none : .some
        }
    }

    // MARK: Internal

    enum Mode: Hashable {
        case all
        case some
        case none
    }

    static let maxReactionCountRange = 1...11

    /// The ticked emoji when the mode is `.some`.
    var emojis = Set<String>()
    var maxReactionCount = 11
    /// Paid reactions with Telegram Stars, which only channels can turn on.
    var allowsPaid = false
    /// The emoji Telegram offers as reactions, in its order. Not a setting, so not compared.
    var activeEmojis = [String]()

    var mode = Mode.all {
        didSet {
            // Like Telegram, choosing some reactions with none ticked ticks every one.
            if mode == .some, oldValue != .some, emojis.isEmpty {
                emojis = Set(activeEmojis)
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

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.mode == rhs.mode
            && lhs.maxReactionCount == rhs.maxReactionCount
            && lhs.allowsPaid == rhs.allowsPaid
            && lhs.customReactions == rhs.customReactions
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

    /// The value for TDLib, listing emoji in Telegram's order. All reactions exclude paid ones,
    /// so a channel that also allows those lists every emoji instead.
    func chatAvailableReactions() -> ChatAvailableReactions {
        let paid: [ReactionType] = allowsPaid ? [.reactionTypePaid] : []
        switch mode {
        case .all where !allowsPaid:
            return .chatAvailableReactionsAll(ChatAvailableReactionsAll(maxReactionCount: maxReactionCount))
        case .all:
            return some(paid + emojiReactions(activeEmojis))
        case .some:
            let ordered = activeEmojis.filter(emojis.contains) + emojis.subtracting(activeEmojis).sorted()
            return some(paid + emojiReactions(ordered) + customReactions)
        case .none:
            return some([])
        }
    }

    // MARK: Private

    /// Custom emoji reactions set elsewhere, kept as they are.
    private var customReactions = [ReactionType]()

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
