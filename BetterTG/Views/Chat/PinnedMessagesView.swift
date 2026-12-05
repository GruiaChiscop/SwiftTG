// PinnedMessagesView.swift

import SwiftUI
import TDLibKit

struct PinnedMessagesView: View {
    // MARK: Internal

    var body: some View {
        NavigationStack {
            Group {
                if chatVM.isLoadingPinnedMessages, chatVM.pinnedMessages.isEmpty {
                    ProgressView(.pinnedMessagesLoading)
                } else if let error = chatVM.pinnedMessagesError, chatVM.pinnedMessages.isEmpty {
                    ContentUnavailableView(
                        String(localized: .pinnedMessagesUnavailable),
                        systemImage: "exclamationmark.triangle",
                        description: Text(error),
                    )
                } else if chatVM.pinnedMessages.isEmpty {
                    ContentUnavailableView(
                        String(localized: .pinnedMessagesEmpty),
                        systemImage: "pin",
                        description: Text(.pinnedMessagesEmptyMessage),
                    )
                } else {
                    List(chatVM.pinnedMessages, id: \.id) { message in
                        Button {
                            open(message)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(telegramMessageContentDescription(message))
                                    .foregroundStyle(.primary)
                                    .lineLimit(3)
                                Text(telegramMessageDateDescription(message.date))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(Text(.pinnedMessagesTitle))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(.commonDone, action: dismiss.callAsFunction)
                }
            }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @Environment(ChatVM.self) private var chatVM

    private func open(_ message: Message) {
        dismiss()
        Task { @MainActor in
            await Task.yield()
            chatVM.navigateToMessage(id: message.id)
        }
    }
}
