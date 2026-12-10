// TelegramInviteLinkDraft.swift

import Foundation
@preconcurrency import TDLibKit

/// The settings of an invite link being created or edited.
struct TelegramInviteLinkDraft: Equatable {
    // MARK: Lifecycle

    init() {}

    init(_ link: ChatInviteLink) {
        self.name = link.name
        self.createsJoinRequest = link.createsJoinRequest
        self.expiry = link.expirationDate == 0
            ? .never
            : .until(Foundation.Date(timeIntervalSince1970: TimeInterval(link.expirationDate)))
        self.memberLimit = link.memberLimit
    }

    // MARK: Internal

    /// When the link stops working. `until` keeps a link's existing end date.
    enum Expiry: Hashable {
        case never
        case hour
        case day
        case week
        case until(Foundation.Date)
    }

    /// The member limits Telegram offers; 0 is unlimited.
    static let memberLimits = [0, 1, 10, 50, 100]

    static let maximumNameLength = 32

    var name = ""
    var createsJoinRequest = false
    var expiry = Expiry.never
    var memberLimit = 0

    /// The end as a Unix time; 0 is never.
    var expirationDate: Int {
        let hour: TimeInterval = 60 * 60
        let end: Foundation.Date? =
            switch expiry {
            case .never: nil
            case .hour: .now.addingTimeInterval(hour)
            case .day: .now.addingTimeInterval(24 * hour)
            case .week: .now.addingTimeInterval(7 * 24 * hour)
            case .until(let date): date
            }
        return end.map { Int($0.timeIntervalSince1970) } ?? 0
    }
}
