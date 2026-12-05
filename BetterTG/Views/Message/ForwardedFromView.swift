// ForwardedFromView.swift

import SwiftUI

struct ForwardedFromView: View {
    // MARK: Lifecycle

    init(name: String, onTap: (() -> Void)? = nil) {
        self.name = name
        self.onTap = onTap
    }
    
    // MARK: Internal

    let name: String
    let onTap: (() -> Void)?

    var body: some View {
        Group {
            if let onTap {
                Button(action: onTap) { label }
                    .buttonStyle(.plain)
            } else {
                label
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 5)
    }

    // MARK: Private

    /// Always two single-line rows, like Telegram: side by side, a long name used to wrap
    /// "Forwarded from" onto a second line, so the header's height depended on the name's width
    /// and `MessageLayoutMeasurer` couldn't predict it.
    private var label: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(.forwardedFromHeader)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            Text(name)
                .bold()
                .lineLimit(1)
        }
    }
}
