// TelegramIntervalText.swift

import Foundation

/// How long something lasts in its largest whole unit, like "2 days", as Telegram's
/// `timeIntervalString` says it: months of 30 days and years of 365.
func telegramIntervalText(_ seconds: TimeInterval) -> String {
    let day = 24 * 60 * 60
    let units: [(unit: NSCalendar.Unit, component: Calendar.Component, length: Int)] = [
        (.year, .year, 365 * day),
        (.month, .month, 30 * day),
        (.weekOfMonth, .weekOfMonth, 7 * day),
        (.day, .day, day),
        (.hour, .hour, 60 * 60),
        (.minute, .minute, 60),
    ]
    let value = max(1, Int(seconds))
    let match = units.first { value >= $0.length } ?? (.second, .second, 1)
    var components = DateComponents()
    components.setValue(value / match.length, for: match.component)
    let formatter = DateComponentsFormatter()
    formatter.unitsStyle = .full
    formatter.allowedUnits = match.unit
    return formatter.string(from: components) ?? ""
}
