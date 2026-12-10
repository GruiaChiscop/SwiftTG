// ChatInfoLabeledValueRow.swift

import SwiftUI

/// Telegram-iOS's `PeerInfoScreenLabeledValueItem`: a small label above the value, read by
/// VoiceOver as one element, label first.
struct ChatInfoLabeledValueRow: View {
    let label: LocalizedStringResource
    let value: String
    var isAccent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.subheadline)
            Text(value)
                .foregroundStyle(isAccent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
