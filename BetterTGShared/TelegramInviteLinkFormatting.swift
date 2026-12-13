// TelegramInviteLinkFormatting.swift

import Foundation
@preconcurrency import TDLibKit

/// The title Telegram shows for an invite link: its name, or the link without the scheme.
func telegramInviteLinkTitle(_ link: ChatInviteLink) -> String {
    let name = link.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard name.isEmpty else { return name }
    return link.inviteLink.replacing("https://", with: "")
}

/// The t.me address of a public group or channel.
func telegramPublicLink(username: String) -> String {
    "https://t.me/\(username)"
}

/// Telegram's status line for an invite link, built the same way: who joined or can join, who
/// requested, whether approval is needed, then revoked, remaining places, limit reached, or when
/// it expires.
func telegramInviteLinkStatus(_ link: ChatInviteLink, now: Foundation.Date = .now) -> String {
    let expiration = Foundation.Date(timeIntervalSince1970: TimeInterval(link.expirationDate))
    let isExpired = link.expirationDate > 0 && expiration <= now
    let remaining = link.memberLimit - link.memberCount
    let isFull = link.memberLimit > 0 && remaining <= 0
    // Like Telegram, a revoked link can't be joined either.
    let isUnavailable = isExpired || isFull || link.isRevoked

    var text = ""
    func add(_ part: String, separator: String) {
        text += text.isEmpty ? part : separator + part
    }
    if link.memberCount > 0 {
        text = String(localized: .inviteLinkJoinedCount(link.memberCount))
    } else if link.memberLimit > 0, !isUnavailable {
        text = String(localized: .inviteLinkCanJoin(link.memberLimit))
    } else if isUnavailable {
        text = String(localized: .inviteLinkNoOneJoinedShort)
    } else if link.pendingJoinRequestCount == 0 {
        text = String(localized: .inviteLinkNoOneJoinedYet)
    }
    if link.pendingJoinRequestCount > 0 {
        add(String(localized: .inviteLinkRequestedCount(link.pendingJoinRequestCount)), separator: ", ")
    }
    if link.createsJoinRequest {
        add(String(localized: .inviteLinkApprovalRequired), separator: " • ")
    }
    if link.isRevoked {
        add(String(localized: .inviteLinkRevoked), separator: " • ")
        return text
    }
    if link.memberLimit > 0, !isExpired {
        if remaining > 0, remaining != link.memberLimit {
            add(String(localized: .inviteLinkPeopleRemaining(remaining)), separator: ", ")
        } else if isFull {
            add(String(localized: .inviteLinkLimitReached), separator: " • ")
        }
    }
    if link.expirationDate > 0, !isFull {
        if isExpired {
            add(String(localized: .inviteLinkExpired), separator: " • ")
        } else {
            add(
                String(localized: .inviteLinkExpires(expiration.formatted(.relative(presentation: .named)))),
                separator: " • ",
            )
        }
    }
    return text
}

/// Whether people can still join with the link: not revoked, expired or full.
func telegramInviteLinkIsActive(_ link: ChatInviteLink, now: Foundation.Date = .now) -> Bool {
    let isExpired = link.expirationDate > 0
        && Foundation.Date(timeIntervalSince1970: TimeInterval(link.expirationDate)) <= now
    let isFull = link.memberLimit > 0 && link.memberCount >= link.memberLimit
    return !link.isRevoked && !isExpired && !isFull
}

/// Telegram's short date for lists such as member requests: the time today, the weekday within
/// the week, the day and month this year, or the full date.
func telegramShortRelativeDate(_ date: Foundation.Date, now: Foundation.Date = .now) -> String {
    let calendar = Calendar.current
    if calendar.isDate(date, inSameDayAs: now) {
        return date.formatted(date: .omitted, time: .shortened)
    }
    guard calendar.isDate(date, equalTo: now, toGranularity: .year) else {
        return date.formatted(date: .numeric, time: .omitted)
    }
    if let days = calendar.dateComponents(
        [.day],
        from: calendar.startOfDay(for: date),
        to: calendar.startOfDay(for: now),
    )
    .day,
    days < 7 {
        return date.formatted(.dateTime.weekday(.abbreviated))
    }
    return date.formatted(.dateTime.day().month(.twoDigits))
}

/// Telegram's "today at 14:05", otherwise "Jan 5, 2025 at 14:05".
func telegramSymbolicDate(_ date: Foundation.Date, now: Foundation.Date = .now) -> String {
    let time = date.formatted(date: .omitted, time: .shortened)
    if Calendar.current.isDate(date, inSameDayAs: now) {
        return String(localized: .dateTodayAt(time))
    }
    return String(localized: .dateOnDayAt(date.formatted(.dateTime.month(.abbreviated).day().year()), time))
}
