// ChatInfoStatisticsChart.swift

import Charts
import SwiftUI

/// Draws one of Telegram's statistics graphs with Swift Charts, which also gives VoiceOver its
/// own way through the data and Audio Graphs.
struct ChatInfoStatisticsChart: View {
    // MARK: Internal

    let chart: TelegramStatisticsChart
    /// Telegram draws language and weekday shares as a pie.
    let isPie: Bool

    var body: some View {
        Group {
            if isPie {
                Chart(chart.series) { series in
                    SectorMark(angle: .value(String(localized: .statisticsChartValue), series.total))
                        .foregroundStyle(by: .value(String(localized: .statisticsChartSeries), series.name))
                }
            } else {
                Chart(chart.points) { point in
                    mark(for: point)
                        .foregroundStyle(by: .value(String(localized: .statisticsChartSeries), point.seriesName))
                }
            }
        }
        .chartForegroundStyleScale(domain: chart.series.map(\.name), range: chart.series.map(\.color))
        .frame(minHeight: 220)
        .padding(.vertical, 8)
    }

    // MARK: Private

    private var dateUnit: Calendar.Component { chart.isHourly ? .hour : .day }

    @ChartContentBuilder private func mark(for point: TelegramStatisticsChart.Point) -> some ChartContent {
        let date = String(localized: .statisticsChartDate)
        let value = String(localized: .statisticsChartValue)
        switch point.style {
        case .line:
            LineMark(x: .value(date, point.date), y: .value(value, point.value))
        case .step:
            LineMark(x: .value(date, point.date), y: .value(value, point.value))
                .interpolationMethod(.stepCenter)
        case .bar:
            BarMark(x: .value(date, point.date, unit: dateUnit), y: .value(value, point.value))
        case .area:
            AreaMark(
                x: .value(date, point.date),
                y: .value(value, point.value),
                stacking: chart.isPercentage ? .normalized : .standard,
            )
        }
    }
}
