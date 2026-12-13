// ToastModifier.swift

import SwiftUI

// MARK: - ToastModifier

/// Telegram's short confirmation at the bottom of the screen, such as "Invite link copied to
/// clipboard". VoiceOver reads it out, as it can't see it appear.
struct ToastModifier: ViewModifier {
    // MARK: Internal

    @Binding var message: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    Text(message)
                        .font(.subheadline)
                        .padding()
                        .background(.regularMaterial, in: .capsule)
                        .padding()
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .animation(.default, value: message)
            .task(id: message) { await show() }
    }

    // MARK: Private

    /// How long Telegram keeps its toasts up.
    private static let duration = Duration.seconds(3)

    private func show() async {
        guard let message else { return }
        AccessibilityNotification.Announcement(message).post()
        try? await Task.sleep(for: Self.duration)
        guard !Task.isCancelled else { return }
        self.message = nil
    }
}

extension View {
    /// Shows `message` briefly, then clears it.
    func toast(_ message: Binding<String?>) -> some View {
        modifier(ToastModifier(message: message))
    }
}
