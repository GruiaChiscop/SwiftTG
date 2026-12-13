// TelegramStatisticsChart.swift

import Foundation
import SwiftUI

/// One of Telegram's statistics graphs, read from the chart JSON that TDLib passes through:
/// the dates along the bottom, and a named, coloured series of values for each line, bar or area.
struct TelegramStatisticsChart: Sendable, Equatable {
    // MARK: Internal

    enum Style: String, Sendable {
        case line
        case bar
        case area
        case step
    }

    struct Series: Identifiable, Sendable, Equatable {
        let id: String
        let name: String
        let color: Color
        let style: Style
        let values: [Double]

        var total: Double { values.reduce(0, +) }
    }

    struct Point: Identifiable, Sendable, Equatable {
        let id: String
        let date: Foundation.Date
        let seriesName: String
        let style: Style
        let value: Double
    }

    let dates: [Foundation.Date]
    let series: [Series]
    /// Every value of every series, for Swift Charts.
    let points: [Point]
    /// Values are shares of a whole, as in Telegram's percentage area charts.
    let isPercentage: Bool
    /// Each point is about an hour rather than a day, as in Telegram's hourly charts.
    let isHourly: Bool

    /// Reads Telegram's chart JSON off the main actor, or returns nil if it has no data.
    @concurrent static func parse(_ json: String) async -> TelegramStatisticsChart? {
        guard
            let data = json.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let columns = object["columns"] as? [[Any]],
            let types = object["types"] as? [String: String]
        else { return nil }
        let names = object["names"] as? [String: String] ?? [:]
        let colors = object["colors"] as? [String: String] ?? [:]

        var xValues = [Double]()
        var series = [Series]()
        for column in columns {
            guard let id = column.first as? String, let type = types[id] else { continue }
            let values = column.dropFirst().compactMap(number)
            if type == "x" {
                xValues = values
            } else if let style = Style(rawValue: type) {
                series.append(Series(
                    id: id,
                    name: names[id] ?? id,
                    color: color(colors[id]) ?? .accentColor,
                    style: style,
                    values: values,
                ))
            }
        }
        guard !xValues.isEmpty, !series.isEmpty, series.allSatisfy({ $0.values.count == xValues.count }) else {
            return nil
        }

        // Like Telegram, small x values are hours of the day rather than timestamps in milliseconds.
        let isHourOfDay = xValues.allSatisfy { $0 < 24 }
        let startOfDay = Calendar.current.startOfDay(for: .now)
        let dates = xValues.map { value in
            isHourOfDay
                ? startOfDay.addingTimeInterval(value * 3600)
                : Foundation.Date(timeIntervalSince1970: value / 1000)
        }
        let step = dates.count > 1 ? dates[1].timeIntervalSince(dates[0]) : 86400
        let points = series.flatMap { series in
            zip(dates, series.values).enumerated().map { index, pair in
                Point(
                    id: "\(series.id)-\(index)",
                    date: pair.0,
                    seriesName: series.name,
                    style: series.style,
                    value: pair.1,
                )
            }
        }
        return TelegramStatisticsChart(
            dates: dates,
            series: series,
            points: points,
            isPercentage: object["percentage"] as? Bool ?? false,
            isHourly: step < 86400,
        )
    }

    // MARK: Private

    private static func number(_ value: Any) -> Double? {
        switch value {
        case let number as NSNumber: number.doubleValue
        case let string as String: Double(string)
        default: nil
        }
    }

    /// Telegram's colours are "#RRGGBB", sometimes after a system colour name ("blue#4682B4"),
    /// which Telegram draws with the matching system colour.
    private static func color(_ string: String?) -> Color? {
        guard let string else { return nil }
        let parts = string.split(separator: "#", omittingEmptySubsequences: false)
        if parts.count > 1, let name = parts.first, !name.isEmpty, let named = namedColor(name.lowercased()) {
            return named
        }
        guard let hex = parts.last, let rgb = UInt64(hex, radix: 16) else { return nil }
        if hex.count == 8 {
            return Color(
                .sRGB,
                red: Double((rgb >> 24) & 0xFF) / 255,
                green: Double((rgb >> 16) & 0xFF) / 255,
                blue: Double((rgb >> 8) & 0xFF) / 255,
                opacity: Double(rgb & 0xFF) / 255,
            )
        }
        guard hex.count == 6 else { return nil }
        return Color(
            .sRGB,
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255,
        )
    }

    private static func namedColor(_ name: String) -> Color? {
        switch name {
        case "red": .red
        case "green": .green
        case "blue": .blue
        case "golden", "yellow": .yellow
        case "lightgreen": .mint
        case "lightblue": .cyan
        case "seablue": .teal
        case "orange": .orange
        case "violet": .purple
        case "emerald": .mint
        case "pink": .pink
        case "indigo": .indigo
        default: nil
        }
    }
}
