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
        if link.expirationDate != 0 {
            self.expiry = .custom
            self.customExpiry = Foundation.Date(timeIntervalSince1970: TimeInterval(link.expirationDate))
        }
        if link.memberLimit == 0 {
            self.usesLimit = .unlimited
        } else if Self.presetUses.contains(link.memberLimit) {
            self.usesLimit = .preset(link.memberLimit)
        } else {
            self.usesLimit = .custom
            self.customUses = link.memberLimit
        }
    }

    // MARK: Internal

    /// When the link stops working.
    enum Expiry: Hashable, CaseIterable {
        case never
        case hour
        case day
        case week
        case custom
    }

    /// How many people can join through the link.
    enum UsesLimit: Hashable {
        case unlimited
        case preset(Int)
        case custom
    }

    /// The numbers of uses Telegram offers.
    static let presetUses = [1, 10, 50, 100]
    /// Telegram's largest number of uses.
    static let usesRange = 1...99999

    static let maximumNameLength = 32

    var name = ""
    var createsJoinRequest = false
    var expiry = Expiry.never
    var customExpiry = Foundation.Date.now.addingTimeInterval(24 * 60 * 60)
    var usesLimit = UsesLimit.unlimited
    var customUses = 1

    /// The end as a Unix time; 0 is never.
    var expirationDate: Int {
        let hour: TimeInterval = 60 * 60
        let end: Foundation.Date? =
            switch expiry {
            case .never: nil
            case .hour: .now.addingTimeInterval(hour)
            case .day: .now.addingTimeInterval(24 * hour)
            case .week: .now.addingTimeInterval(7 * 24 * hour)
            case .custom: customExpiry
            }
        return end.map { Int($0.timeIntervalSince1970) } ?? 0
    }

    /// The member limit to send; 0 is unlimited.
    var memberLimit: Int {
        switch usesLimit {
        case .unlimited: 0
        case .preset(let count): count
        case .custom: customUses
        }
    }

    /// Whether the chosen date and number can be saved.
    var isValid: Bool {
        if expiry == .custom, customExpiry <= .now {
            return false
        }
        if usesLimit == .custom, !createsJoinRequest, !Self.usesRange.contains(customUses) {
            return false
        }
        return name.trimmingCharacters(in: .whitespacesAndNewlines).count <= Self.maximumNameLength
    }
}
