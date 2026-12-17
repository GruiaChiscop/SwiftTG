// TelegramChatInfoMember.swift

import Foundation
import TDLibKit

struct TelegramChatInfoMember: Identifiable, Hashable, Sendable {
    // MARK: Lifecycle

    init(
        id: MessageSender,
        name: String,
        role: String?,
        presence: String?,
        photo: File?,
        minithumbnail: Minithumbnail?,
        placeholderId: Int64,
        standing: Standing = .member,
        tag: String = "",
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.presence = presence
        self.photo = photo
        self.minithumbnailStorage = minithumbnail.map(MinithumbnailStorage.init)
        self.placeholderId = placeholderId
        self.standing = standing
        self.tag = tag
    }

    // MARK: Internal

    /// Where the member stands in the chat, for the admin actions the member lists offer.
    enum Standing: Hashable, Sendable {
        case creator
        /// `canBeEdited` is whether the current user may change or dismiss this admin.
        case administrator(canBeEdited: Bool)
        case member
        case restricted
        case banned
        case left

        // MARK: Lifecycle

        init(_ status: ChatMemberStatus) {
            self =
                switch status {
                case .chatMemberStatusCreator: .creator
                case .chatMemberStatusAdministrator(let value): .administrator(canBeEdited: value.canBeEdited)
                case .chatMemberStatusMember: .member
                case .chatMemberStatusRestricted: .restricted
                case .chatMemberStatusBanned: .banned
                case .chatMemberStatusLeft: .left
                }
        }
    }

    let id: MessageSender
    let standing: Standing
    /// The short tag shown next to the member's name; empty when there's none.
    let tag: String
    let name: String
    let role: String?
    let presence: String?
    let photo: File?
    let placeholderId: Int64
    /// In the admin list, who made them an admin: Telegram's "Promoted by" line. In Removed
    /// Users, who removed them.
    var promotedBy: String?

    var minithumbnail: Minithumbnail? {
        minithumbnailStorage.map {
            Minithumbnail(data: $0.data, height: $0.height, width: $0.width)
        }
    }

    // MARK: Private

    private struct MinithumbnailStorage: Hashable, Sendable {
        // MARK: Lifecycle

        init(_ minithumbnail: Minithumbnail) {
            self.data = minithumbnail.data
            self.height = minithumbnail.height
            self.width = minithumbnail.width
        }

        // MARK: Internal

        let data: Data
        let height: Int
        let width: Int
    }

    private let minithumbnailStorage: MinithumbnailStorage?
}
