// ChatInfoRecentActionBatch.swift

import SwiftUI

/// Messages one admin deleted together, like Telegram: a line saying how many and whose, then
/// the messages; from four on they're folded until opened.
struct ChatInfoRecentActionBatch: View {
    // MARK: Internal

    let row: TelegramChatEventRow
    let handlers: ChatInfoRecentActionHandlers

    var body: some View {
        if row.entries.count >= TelegramChatEventRow.foldedBatchSize {
            DisclosureGroup(isExpanded: $isExpanded) {
                messages
            } label: {
                Text(row.batchSummary ?? "")
            }
        } else {
            Text(row.batchSummary ?? "")
            messages
        }
    }

    // MARK: Private

    @State private var isExpanded = false

    private var messages: some View {
        ForEach(row.entries) { entry in
            ChatInfoRecentActionRow(entry: entry, showsSummary: false, handlers: handlers)
        }
    }
}
