// ChatDestinationList.swift

import SwiftUI

/// The chats to send something to, for Forward and for sharing a link: recent chats first, or
/// search results by name, each ticked when chosen.
struct ChatDestinationList: View {
    // MARK: Internal

    @Binding var selectedChatIds: Set<Int64>

    let isDisabled: Bool

    var body: some View {
        List {
            ForEach(normalizedQuery.isEmpty ? recentChats : searchResults) { chat in
                chatRow(chat)
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: Text(.forwardSearchPrompt))
    }

    // MARK: Private

    @State private var query = ""

    private var normalizedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var recentChats: [CustomChat] {
        allChats
            .sorted { lhs, rhs in
                let lhsDate = lhs.lastMessage?.date ?? 0
                let rhsDate = rhs.lastMessage?.date ?? 0
                if lhsDate != rhsDate {
                    return lhsDate > rhsDate
                }
                return lhs.position.order > rhs.position.order
            }
    }

    private var searchResults: [CustomChat] {
        allChats
            .filter { $0.displayTitle.localizedCaseInsensitiveContains(normalizedQuery) }
            .sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
    }

    private var allChats: [CustomChat] {
        RootVM.shared.allChats
    }

    private func chatRow(_ chat: CustomChat) -> some View {
        Button {
            toggle(chat)
        } label: {
            HStack(spacing: 12) {
                ProfileImageView(
                    photo: chat.chat.photo?.small,
                    minithumbnail: chat.chat.photo?.minithumbnail,
                    title: chat.displayTitle,
                    userId: chat.chat.id,
                    fontSize: 18,
                    isSavedMessages: chat.isSavedMessages,
                )
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)

                Text(chat.displayTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer()

                Image(systemName: selectedChatIds.contains(chat.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selectedChatIds.contains(chat.id) ? Color.accentColor : .secondary)
            }
        }
        .disabled(isDisabled)
    }

    private func toggle(_ chat: CustomChat) {
        if !selectedChatIds.insert(chat.id).inserted {
            selectedChatIds.remove(chat.id)
        }
    }
}
