// TelegramReactions.swift

import TDLibKit

func telegramAvailableReactions(_ available: AvailableReactions) -> [AvailableReaction] {
    guard available.unavailabilityReason == nil else { return [] }

    var seen = Set<ReactionType>()
    return (available.topReactions + available.recentReactions + available.popularReactions).filter {
        seen.insert($0.type).inserted
    }
}

func telegramReactionChoices(
    existing: [MessageReaction],
    available: [AvailableReaction],
) -> [ReactionType] {
    var seen = Set<ReactionType>()
    let chosen = existing.filter { $0.isChosen && telegramReactionCanBeRemoved($0.type) }.map(\.type)
    let offered = available.map(\.type).filter { type in
        !existing.contains { $0.type == type && $0.isChosen && !telegramReactionCanBeRemoved(type) }
    }
    return (chosen + offered).filter {
        seen.insert($0).inserted
    }
}

func telegramReactionCanBeRemoved(_ type: ReactionType) -> Bool {
    if case .reactionTypePaid = type {
        return false
    }
    return true
}

func telegramReactionSymbol(_ type: ReactionType) -> String {
    switch type {
    case .reactionTypeEmoji(let reaction):
        reaction.emoji
    case .reactionTypeCustomEmoji:
        "✦"
    case .reactionTypePaid:
        "⭐"
    }
}

func telegramReactionName(_ type: ReactionType) -> String {
    switch type {
    case .reactionTypeEmoji(let reaction):
        reaction.emoji
    case .reactionTypeCustomEmoji:
        "custom emoji"
    case .reactionTypePaid:
        "paid reaction"
    }
}

func telegramReactionActionTitle(_ type: ReactionType, existing: [MessageReaction]) -> String {
    let isRemovableAndChosen = telegramReactionCanBeRemoved(type)
        && existing.contains { $0.type == type && $0.isChosen }
    let name = telegramReactionName(type)
    return isRemovableAndChosen ? "Remove \(name)" : name
}

/// Caps how many distinct reaction emoji get named before falling back to "...", so a message with
/// a dozen different reactions doesn't turn into a wall of emoji before VoiceOver reaches the total.
private let maximumNamedReactionEmoji = 3

func telegramReactionDescription(_ reactions: [MessageReaction]) -> String? {
    guard !reactions.isEmpty else { return nil }
    let totalCount = reactions.reduce(0) { $0 + $1.totalCount }
    let chosenSuffix = reactions.contains(where: \.isChosen) ? ". You also reacted" : ""

    if totalCount == 1, let only = reactions.first {
        return "Reaction: \(telegramReactionSymbol(only.type))\(chosenSuffix)"
    }

    let emoji = reactions.sorted { $0.totalCount > $1.totalCount }.map { telegramReactionSymbol($0.type) }
    let named = emoji.prefix(maximumNamedReactionEmoji).joined(separator: ", ")
    let truncationSuffix = emoji.count > maximumNamedReactionEmoji ? ", ..." : ""
    return "Reactions: \(named)\(truncationSuffix), \(totalCount) in total\(chosenSuffix)"
}
