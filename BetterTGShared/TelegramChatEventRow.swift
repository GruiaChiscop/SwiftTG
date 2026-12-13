// TelegramChatEventRow.swift

import Foundation

/// A row on the Recent Actions screen: one action, or like Telegram, messages one admin deleted
/// together, under a line saying how many and whose.
struct TelegramChatEventRow: Identifiable, Equatable, Sendable {
    /// Telegram folds a batch from this many messages.
    static let foldedBatchSize = 4

    let entries: [TelegramChatEventEntry]
    /// For a batch: "Anna deleted 3 messages from Ben, Carl".
    let batchSummary: String?

    var id: Int64 { entries.last?.id ?? 0 }

    /// Groups deletions by the same admin less than five seconds apart, as Telegram does.
    static func rows(_ entries: [TelegramChatEventEntry]) -> [TelegramChatEventRow] {
        var rows = [TelegramChatEventRow]()
        var batch = [TelegramChatEventEntry]()

        func flush() {
            guard !batch.isEmpty else { return }
            if batch.count == 1 {
                rows.append(TelegramChatEventRow(entries: batch, batchSummary: nil))
            } else {
                let authors = batch.compactMap(\.messageSenderName)
                let unique = authors.reduce(into: [String]()) {
                    if !$0.contains($1) {
                        $0.append($1)
                    }
                }
                let summary = String(localized: .recentActionManyDeleted(
                    batch[0].actorName,
                    String(localized: .recentActionDeletedMessageCount(batch.count)),
                    unique.joined(separator: ", "),
                ))
                rows.append(TelegramChatEventRow(entries: batch, batchSummary: summary))
            }
            batch = []
        }

        for entry in entries {
            if entry.isDeletion {
                if let first = batch.first,
                   first.actorUserId != entry.actorUserId || first.actorChatId != entry.actorChatId
                   || abs(first.date.timeIntervalSince(entry.date)) >= 5
                {
                    flush()
                }
                batch.append(entry)
            } else {
                flush()
                rows.append(TelegramChatEventRow(entries: [entry], batchSummary: nil))
            }
        }
        flush()
        return rows
    }
}
