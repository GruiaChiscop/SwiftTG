// ChatInfoStatisticsOverviewRow.swift

import SwiftUI

/// One overview number, like Telegram's: the value with its change beside it, green when it
/// grew and red when it fell, and what it counts underneath.
struct ChatInfoStatisticsOverviewRow: View {
    let item: TelegramChatStatistics.OverviewItem

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.value)
                    .font(.title3.bold())
                if let change = item.change {
                    Text(change.text)
                        .font(.subheadline)
                        .foregroundStyle(change.isIncrease ? .green : .red)
                }
            }
            Text(item.title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
