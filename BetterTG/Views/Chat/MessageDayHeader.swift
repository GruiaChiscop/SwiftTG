// MessageDayHeader.swift

import SwiftUI

// MARK: - MessageDayHeader

struct MessageDayHeader: View {
    let title: String

    var body: some View {
        HStack {
            Spacer()
            // Telegram's date pill (`ChatMessageDateHeader`): 13pt medium, 22pt tall, centred in
            // a 34pt header.
            Text(title)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.ultraThinMaterial, in: Capsule())
            Spacer()
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
