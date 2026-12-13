// ConditionalSearchable.swift

import SwiftUI

// MARK: - ConditionalSearchable

/// A search field that only shows when there's enough to search, like Telegram's lists.
struct ConditionalSearchable: ViewModifier {
    @Binding var text: String

    let isEnabled: Bool
    var prompt: SwiftUI.Text?

    func body(content: Content) -> some View {
        if isEnabled {
            content.searchable(text: $text, prompt: prompt)
        } else {
            content
        }
    }
}

extension View {
    func searchable(text: Binding<String>, isEnabled: Bool, prompt: SwiftUI.Text? = nil) -> some View {
        modifier(ConditionalSearchable(text: text, isEnabled: isEnabled, prompt: prompt))
    }
}
