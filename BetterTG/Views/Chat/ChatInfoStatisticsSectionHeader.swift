// ChatInfoStatisticsSectionHeader.swift

import SwiftUI

/// A statistics section title with, like Telegram's, the period it covers on the other side.
struct ChatInfoStatisticsSectionHeader: View {
    let title: String
    let period: ClosedRange<Foundation.Date>?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer()
            if let period {
                Text(.statisticsPeriod(
                    period.lowerBound.formatted(date: .abbreviated, time: .omitted),
                    period.upperBound.formatted(date: .abbreviated, time: .omitted),
                ))
            }
        }
    }
}
