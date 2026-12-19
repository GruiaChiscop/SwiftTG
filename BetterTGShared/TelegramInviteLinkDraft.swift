// TelegramInviteLinkDraft.swift

import Foundation
@preconcurrency import TDLibKit

/// The settings of an invite link being created or edited.
struct TelegramInviteLinkDraft: Equatable {
    // MARK: Lifecycle

    init() {}

    /// Like Telegram, an expired link starts again from a day, and the limit counts the places
    /// left rather than the original number; a full link starts again without a limit.
    init(_ link: ChatInviteLink, now: Foundation.Date = .now) {
        self.name = link.name
        self.createsJoinRequest = link.createsJoinRequest
        if link.expirationDate != 0 {
            let end = Foundation.Date(timeIntervalSince1970: TimeInterval(link.expirationDate))
            if end <= now {
                self.expiry = .day
            } else {
                self.expiry = .custom
                self.customExpiry = end
            }
        }
        let limit = link.memberCount > 0 && link.memberLimit > 0
            ? link.memberLimit - link.memberCount
            : link.memberLimit
        if limit <= 0 {
            self.usesLimit = .unlimited
        } else if Self.presetUses.contains(limit) {
            self.usesLimit = .preset(limit)
        } else {
            self.usesLimit = .custom
            self.customUses = max(limit, 1)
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
    static let presetUses = [1, 10, 100]
    /// Telegram's largest number of uses.
    static let usesRange = 1...99999

    static let maximumNameLength = 32

    var name = ""
    var createsJoinRequest = false
    var expiry = Expiry.never
    var customExpiry = Foundation.Date.now.addingTimeInterval(24 * 60 * 60)
    var usesLimit = UsesLimit.unlimited
    var customUses = 1

    /// When the link would stop working, for the Expiry Date row; nil is never.
    var expiryDate: Foundation.Date? {
        expirationDate == 0 ? nil : Foundation.Date(timeIntervalSince1970: TimeInterval(expirationDate))
    }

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

    /// The chosen time from Telegram's choices; nil for a date picked by hand.
    var presetExpiry: Expiry? {
        get { expiry == .custom ? nil : expiry }
        set { expiry = newValue ?? .custom }
    }

    /// The chosen number from Telegram's choices; nil for a number typed in.
    var presetUses: UsesLimit? {
        get { usesLimit == .custom ? nil : usesLimit }
        set { usesLimit = newValue ?? .custom }
    }

    /// The Number of Uses field: empty is unlimited, and a typed number picks the matching choice.
    var typedUses: Int? {
        get { memberLimit == 0 ? nil : memberLimit }
        set {
            guard let newValue, newValue > 0 else {
                usesLimit = .unlimited
                return
            }
            if Self.presetUses.contains(newValue) {
                usesLimit = .preset(newValue)
            } else {
                usesLimit = .custom
                customUses = newValue
            }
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

    /// Switches to a date picked by hand, starting from the current end or a day from now.
    mutating func chooseCustomExpiry() {
        customExpiry = expiryDate ?? .now.addingTimeInterval(24 * 60 * 60)
        expiry = .custom
    }
}
