// ChatInfoOldChatsView.swift

import SwiftUI

/// Telegram's Limit Reached screen: the most inactive groups and channels, to pick and leave.
struct ChatInfoOldChatsView: View {
    // MARK: Lifecycle

    init(store: TelegramOldChats) {
        _store = State(initialValue: store)
    }

    // MARK: Internal

    var body: some View {
        NavigationStack {
            Form {
                if store.isLoaded {
                    Section {
                        Text(store.text)
                    }
                    Section {
                        ForEach(store.rows) { row in
                            ChatInfoChoiceRow(isSelected: store.selected.contains(row.id)) {
                                toggle(row.id)
                            } content: {
                                VStack(alignment: .leading) {
                                    Text(row.title)
                                    Text(subtitle(row))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        Text(.oldChatsHeader)
                    }
                } else if loadFailed {
                    ContentUnavailableView(
                        String(localized: .chatInfoUnavailableTitle),
                        systemImage: "exclamationmark.triangle",
                        description: Text(.chatInfoUnavailableMessage),
                    )
                } else {
                    ProgressView(.chatInfoLoading)
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(Text(.oldChatsTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel, role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: .oldChatsLeave(store.selected.count)), action: leave)
                        .disabled(store.selected.isEmpty || isLeaving)
                }
            }
        }
        .task { await load() }
        .alert(Text(.boostLevelsErrorTitle), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var store: TelegramOldChats
    @State private var loadFailed = false
    @State private var isLeaving = false
    @State private var errorMessage: String?
    @State private var showsError = false

    /// Telegram's line under each chat: what it is, then how long it's been inactive, in weeks
    /// this month, months this year, and years before that.
    private func subtitle(_ row: TelegramOldChats.Row) -> String {
        let kind =
            if row.isChannel {
                String(localized: .oldChatsChannel)
            } else if row.memberCount > 0 {
                String(localized: .oldChatsMembers(row.memberCount))
            } else {
                String(localized: .oldChatsGroup)
            }
        guard let date = row.lastActivity else { return kind }
        let calendar = Calendar.current
        let then = calendar.dateComponents([.year, .month, .day], from: date)
        let now = calendar.dateComponents([.year, .month, .day], from: .now)
        let inactive: String
        if then.year == now.year, then.month == now.month {
            let weeks = Int((Double((now.day ?? 0) - (then.day ?? 0)) / 7).rounded())
            inactive = String(localized: .oldChatsInactiveWeeks(weeks))
        } else if then.year == now.year {
            inactive = String(localized: .oldChatsInactiveMonths((now.month ?? 0) - (then.month ?? 0)))
        } else {
            var years = (now.year ?? 0) - (then.year ?? 0)
            if (now.month ?? 0) - (then.month ?? 0) > 6 {
                years += 1
            }
            inactive = String(localized: .oldChatsInactiveYears(years))
        }
        return "\(kind), \(inactive)"
    }

    private func load() async {
        do {
            try await store.load()
        } catch {
            loadFailed = true
        }
    }

    private func toggle(_ chatId: Int64) {
        if store.selected.contains(chatId) {
            store.selected.remove(chatId)
        } else {
            store.selected.insert(chatId)
        }
    }

    private func leave() {
        isLeaving = true
        Task {
            defer { isLeaving = false }
            do {
                try await store.leaveSelected()
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
