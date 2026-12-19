// ForwardChatPickerView.swift

import SwiftUI

struct ForwardChatPickerView: View {
    // MARK: Internal

    let message: CustomMessage
    let chatVM: ChatVM

    var body: some View {
        NavigationStack {
            ChatDestinationList(selectedChatIds: $selectedChatIds, isDisabled: isForwarding)
                .navigationTitle(Text(.forwardTitle))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.commonCancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if isForwarding {
                            ProgressView()
                        } else {
                            Button(.forwardButton) { forward() }
                                .disabled(selectedChatIds.isEmpty)
                        }
                    }
                }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var selectedChatIds = Set<Int64>()
    @State private var isForwarding = false

    private func forward() {
        let destinations = RootVM.shared.allChats.filter { selectedChatIds.contains($0.id) }
        guard !destinations.isEmpty else { return }
        isForwarding = true
        Task.background {
            let success = await chatVM.forwardMessage(message, to: destinations)
            await main {
                dismiss()
                guard success, let onlyDestination = destinations.first, destinations.count == 1 else { return }
                RootVM.shared.navigate(to: .customChat(onlyDestination, messageId: nil))
            }
        }
    }
}
