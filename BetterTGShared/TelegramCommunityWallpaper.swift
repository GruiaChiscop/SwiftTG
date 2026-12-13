// TelegramCommunityWallpaper.swift

import Foundation

/// A group or channel's wallpaper on the Appearance screen: none, a chat theme by its emoji, the
/// custom one it already has, or a photo picked to replace it.
enum TelegramCommunityWallpaper: Equatable {
    case none
    case theme(String)
    case current
    case photo(URL)

    // MARK: Internal

    var isCustom: Bool {
        switch self {
        case .current, .photo: true
        case .none, .theme: false
        }
    }
}
