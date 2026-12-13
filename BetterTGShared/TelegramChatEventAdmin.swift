// TelegramChatEventAdmin.swift

import Foundation

/// An admin the Recent Actions filter can show the actions of.
struct TelegramChatEventAdmin: Identifiable, Equatable, Sendable {
    let id: Int64
    let name: String
}
