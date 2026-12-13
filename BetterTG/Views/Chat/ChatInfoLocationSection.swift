// ChatInfoLocationSection.swift

import SwiftUI
import TDLibKit
import UIKit

/// Telegram's Location section for a location-based group: its address, which opens the map.
struct ChatInfoLocationSection: View {
    let info: TelegramChatInfoData

    var body: some View {
        if let location = info.location {
            Section {
                Button {
                    Self.openInMaps(location)
                } label: {
                    Text(location.address)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } header: {
                Text(.chatInfoLocation)
            }
        }
    }

    /// Opens the place in Maps, like Telegram opens its map.
    static func openInMaps(_ location: ChatLocation) {
        guard let url =
            URL(string: "https://maps.apple.com/?ll=\(location.location.latitude),\(location.location.longitude)")
        else { return }
        UIApplication.shared.open(url)
    }
}
