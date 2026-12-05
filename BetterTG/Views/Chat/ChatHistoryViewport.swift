// ChatHistoryViewport.swift

import SwiftUI

/// Shared with hosted rows so a keyboard or window resize updates their text budgets without
/// replacing the table's content configurations (and their accessibility elements). The budget
/// itself is `MessageLayoutMetrics.textPreviewMaximumHeight(viewportHeight:)`.
@MainActor @Observable final class ChatHistoryViewport {
    var height: CGFloat = 0
}
