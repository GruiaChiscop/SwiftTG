// ChatInfoAppearanceRow.swift

import SwiftUI

/// A row on the Appearance screen that opens a picker: its title, the level it needs when the
/// chat doesn't have it yet (like Telegram's badge), and what's picked.
struct ChatInfoAppearanceRow: View {
    let title: LocalizedStringResource
    let value: String?
    let missingLevel: Int?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                if let missingLevel {
                    Text(.appearanceBoostLevel(missingLevel))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let value {
                    Text(verbatim: value)
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
            .contentShape(.rect)
        }
    }
}
