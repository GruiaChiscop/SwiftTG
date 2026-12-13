// ChatInfoHistoryView.swift

import SwiftUI

/// Telegram's Chat History Settings: whether new members see earlier messages. Like Telegram, the
/// choice applies on Done.
struct ChatInfoHistoryView: View {
    // MARK: Lifecycle

    init(isAllHistoryAvailable: Bool, isBasicGroup: Bool, onDone: @escaping (Bool) -> Void) {
        _isVisible = State(initialValue: isAllHistoryAvailable)
        self.isBasicGroup = isBasicGroup
        self.onDone = onDone
    }

    // MARK: Internal

    var body: some View {
        Form {
            Section {
                ChatInfoChoiceRow(isSelected: isVisible) {
                    isVisible = true
                } content: {
                    Text(.chatEditHistoryVisible)
                }
                ChatInfoChoiceRow(isSelected: !isVisible) {
                    isVisible = false
                } content: {
                    Text(.chatEditHistoryHidden)
                }
            } header: {
                Text(.chatEditHistoryHeader)
            } footer: {
                Text(footer)
            }
        }
        .navigationTitle(Text(.chatEditHistoryTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(.commonDone, action: done)
            }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var isVisible: Bool

    private let isBasicGroup: Bool
    private let onDone: (Bool) -> Void

    /// Telegram's explanation; a basic group still shows new members up to 100 earlier messages.
    private var footer: LocalizedStringResource {
        if isVisible {
            .chatEditHistoryVisibleFooter
        } else if isBasicGroup {
            .chatEditHistoryBasicHiddenFooter
        } else {
            .chatEditHistoryHiddenFooter
        }
    }

    private func done() {
        onDone(isVisible)
        dismiss()
    }
}
