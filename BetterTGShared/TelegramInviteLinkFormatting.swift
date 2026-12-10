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

/// Telegram's status line for an invite link: how many joined, how many are waiting for
/// approval, and whether it's revoked, expired, full or when it expires.
func telegramInviteLinkStatus(_ link: ChatInviteLink, now: Foundation.Date = .now) -> String {
    var parts = [String(localized: .inviteLinkJoinedCount(link.memberCount))]
    if link.pendingJoinRequestCount > 0 {
        parts.append(String(localized: .inviteLinkRequestedCount(link.pendingJoinRequestCount)))
    }
    let expiration = Foundation.Date(timeIntervalSince1970: TimeInterval(link.expirationDate))
    if link.isRevoked {
        parts.append(String(localized: .inviteLinkRevoked))
    } else if link.expirationDate > 0, expiration <= now {
        parts.append(String(localized: .inviteLinkExpired))
    } else if link.memberLimit > 0, link.memberCount >= link.memberLimit {
        parts.append(String(localized: .inviteLinkLimitReached))
    } else if link.expirationDate > 0 {
        parts.append(String(localized: .inviteLinkExpires(expiration.formatted(.relative(presentation: .named)))))
    }
    return parts.joined(separator: ", ")
}
