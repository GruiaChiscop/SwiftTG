// TelegramChatInfoFormatting.swift

import Foundation
import TDLibKit

func telegramNotificationScope(for type: ChatType) -> NotificationSettingsScope {
    switch type {
    case .chatTypePrivate, .chatTypeSecret:
        .notificationSettingsScopePrivateChats
    case .chatTypeBasicGroup:
        .notificationSettingsScopeGroupChats
    case .chatTypeSupergroup(let value):
        value.isChannel ? .notificationSettingsScopeChannelChats : .notificationSettingsScopeGroupChats
    }
}

/// `nil` for the default "all reactions" - only surfaced when a group/channel has narrowed or
/// disabled reactions, matching where Telegram itself shows it.
func telegramReactionsSummary(_ reactions: ChatAvailableReactions) -> String? {
    switch reactions {
    case .chatAvailableReactionsAll:
        nil
    case .chatAvailableReactionsSome(let some):
        some.reactions.isEmpty
            ? String(localized: .reactionsSummaryOff)
            : String(localized: .reactionsSummaryEnabled(some.reactions.count))
    }
}

func telegramSlowModeDescription(_ seconds: Int) -> String {
    switch seconds {
    case ..<60: String(localized: .slowModeSeconds(seconds))
    case ..<3600:
        seconds % 60 == 0
            ? String(localized: .slowModeMinutes(seconds / 60))
            : String(localized: .slowModeMinutesSeconds(seconds / 60, seconds % 60))
    default:
        seconds % 3600 == 0
            ? String(localized: .slowModeHours(seconds / 3600))
            : String(localized: .slowModeHoursMinutes(seconds / 3600, (seconds % 3600) / 60))
    }
}

func telegramBirthdateDescription(_ birthdate: Birthdate) -> String {
    let calendar = Calendar.autoupdatingCurrent
    let now = Date()
    var components = DateComponents()
    components.calendar = calendar
    components.day = birthdate.day
    components.month = birthdate.month
    components.year = birthdate.year == 0 ? 2000 : birthdate.year
    guard let date = components.date else { return "\(birthdate.day)/\(birthdate.month)" }

    var description = date.formatted(
        Date.FormatStyle()
            .month(.wide)
            .day()
            .year(birthdate.year == 0 ? .omitted : .defaultDigits),
    )
    if birthdate.year > 0 {
        let age = calendar.dateComponents([.year], from: date, to: now).year ?? 0
        if age >= 0 {
            description = String(localized: .birthdateWithAge(description, age: age))
        }
    }
    let today = calendar.dateComponents([.day, .month], from: now)
    if today.day == birthdate.day, today.month == birthdate.month {
        description = String(localized: .birthdateToday(description))
    }
    return description
}
