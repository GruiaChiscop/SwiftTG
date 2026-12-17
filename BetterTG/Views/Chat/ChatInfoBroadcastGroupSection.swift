// ChatInfoBroadcastGroupSection.swift

import SwiftUI

/// Telegram's Broadcast Group section on a large group's Permissions screen. The button opens
/// Telegram's screen about broadcast groups, which the Permissions screen shows.
struct ChatInfoBroadcastGroupSection: View {
    let memberLimit: Int
    let onConvert: () -> Void

    var body: some View {
        Section {
            Button(.broadcastGroupConvert, action: onConvert)
        } header: {
            Text(.broadcastGroupHeader)
        } footer: {
            Text(.broadcastGroupFooter(memberLimit.formatted()))
        }
    }
}
