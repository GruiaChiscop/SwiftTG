// ChatInfoInviteLinkUserButton.swift

import SwiftUI

/// A row on an invite link's screen that opens something when tapped; like Telegram, without
/// an action (your own row) it's just the row.
struct ChatInfoInviteLinkUserButton<Label: View>: View {
    let action: (() -> Void)?
    @ViewBuilder let label: Label

    var body: some View {
        if let action {
            Button(action: action) { label }
                .buttonStyle(.plain)
        } else {
            label
        }
    }
}
