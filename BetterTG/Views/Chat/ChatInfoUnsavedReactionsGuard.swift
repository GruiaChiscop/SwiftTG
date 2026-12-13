// ChatInfoUnsavedReactionsGuard.swift

import SwiftUI

/// Telegram's Unsaved Changes alert when leaving a channel's Reactions or Appearance screen
/// without applying: Apply or Discard. While there are changes, the back button and VoiceOver's
/// escape ask first.
struct ChatInfoUnsavedReactionsGuard: ViewModifier {
    // MARK: Internal

    var message: LocalizedStringResource = .chatReactionsUnsavedMessage
    let isGuarding: Bool
    let isApplying: Bool
    let onApply: () -> Void
    let onDiscard: () -> Void

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(isGuarding)
            .toolbar {
                if isGuarding {
                    ToolbarItem(placement: .navigation) {
                        Button(.commonBack, systemImage: "chevron.backward") { showsAlert = true }
                            .disabled(isApplying)
                    }
                }
            }
            .accessibilityAction(.escape) {
                if isGuarding {
                    showsAlert = true
                } else {
                    dismiss()
                }
            }
            .alert(Text(.chatReactionsUnsavedTitle), isPresented: $showsAlert) {
                Button(.chatReactionsUnsavedDiscard, role: .destructive, action: onDiscard)
                Button(.chatReactionsUnsavedApply, action: onApply)
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(message)
            }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var showsAlert = false
}
