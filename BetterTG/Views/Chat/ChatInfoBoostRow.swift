// ChatInfoBoostRow.swift

import SwiftUI
import TDLibKit

/// One boost, like Telegram's: who gave it, or what kind of gift it is, and when it expires.
struct ChatInfoBoostRow: View {
    // MARK: Internal

    let boost: ChatBoost
    let user: User?

    var body: some View {
        if let user {
            ChatInfoInviteLinkUserRow(user: user, detail: detail)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(verbatim: detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Private

    private var expires: String {
        Foundation.Date(timeIntervalSince1970: TimeInterval(boost.expirationDate))
            .formatted(date: .abbreviated, time: .omitted)
    }

    /// Telegram rounds the boost's length to months.
    private var months: Int {
        Int((Double(boost.expirationDate - boost.startDate) / (86400 * 30)).rounded())
    }

    /// Telegram's label for a gift or giveaway boost.
    private var label: String? {
        switch boost.source {
        case .chatBoostSourceGiveaway: "🏆 " + String(localized: .boostsGiveaway)
        case .chatBoostSourceGiftCode: "🎁 " + String(localized: .boostsGift)
        case .chatBoostSourcePremium: nil
        }
    }

    private var title: String {
        if case .chatBoostSourceGiveaway(let giveaway) = boost.source {
            if giveaway.isUnclaimed {
                return String(localized: .boostsUnclaimed)
            }
            if giveaway.starCount > 0 {
                return String(localized: .boostsStars(Int(giveaway.starCount)))
            }
            return String(localized: .boostsToBeDistributed)
        }
        return String(localized: .boostsUnclaimed)
    }

    private var detail: String {
        if case .chatBoostSourceGiveaway(let giveaway) = boost.source, giveaway.starCount > 0, user == nil {
            return expires
        }
        let short = String(localized: .boostsShortMonth(months)) + " • " + expires
        if user != nil {
            return label.map { "\($0) • \(short)" } ?? String(localized: .boostsExpiresOn(expires))
        }
        return short
    }
}
