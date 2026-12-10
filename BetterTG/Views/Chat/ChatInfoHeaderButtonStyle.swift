// ChatInfoHeaderButtonStyle.swift

import SwiftUI
import UIKit

/// Telegram-iOS's profile header buttons (`PeerInfoHeaderButtonNode`): a 58pt rounded tile on
/// the list's cell background, accent-coloured icon above an 11pt lowercase title, 8pt apart.
struct ChatInfoHeaderButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.title3)
            .textCase(.lowercase)
            .foregroundStyle(.tint)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
    }
}
