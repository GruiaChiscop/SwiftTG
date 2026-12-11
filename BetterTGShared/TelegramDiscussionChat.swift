// TelegramDiscussionChat.swift

import Foundation

/// A group or channel on the Discussion screen.
struct TelegramDiscussionChat: Identifiable, Equatable {
    let id: Int64
    let title: String
    let username: String?
    let isChannel: Bool
    let isBasicGroup: Bool
    let isForum: Bool
}
