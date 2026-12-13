// ChatInfoStatisticsGraphSection.swift

import SwiftUI

/// A graph's section on the Statistics screen, loading the graph when Telegram sent it later.
struct ChatInfoStatisticsGraphSection: View {
    let section: TelegramChatStatistics.GraphSection
    let onLoad: () async -> Void

    var body: some View {
        Section {
            switch section.state {
            case .pending:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 220)
                    .task { await onLoad() }
            case .loaded(let chart):
                ChatInfoStatisticsChart(chart: chart, isPie: section.graph.isPie)
            case .failed(let message):
                Text(message.isEmpty ? String(localized: .chatInfoUnavailableMessage) : message)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(section.graph.title)
        }
    }
}
