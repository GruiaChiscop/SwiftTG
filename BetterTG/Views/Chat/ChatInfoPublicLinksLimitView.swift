// ChatInfoPublicLinksLimitView.swift

import SwiftUI

/// Telegram's Limit Reached screen for public links: the user's public groups and channels, to
/// delete one's link. Like Telegram, it closes once a link is revoked.
struct ChatInfoPublicLinksLimitView: View {
    // MARK: Lifecycle

    init(store: TelegramPublicLinksLimit) {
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
                            VStack(alignment: .leading) {
                                Text(row.title)
                                Text(verbatim: "t.me/\(row.username)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete(perform: revoke)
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
            .disabled(isRevoking)
            .navigationTitle(Text(.oldChatsTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel, role: .cancel) { dismiss() }
                }
            }
        }
        .task { await load() }
        .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var store: TelegramPublicLinksLimit
    @State private var loadFailed = false
    @State private var isRevoking = false
    @State private var errorMessage: String?
    @State private var showsError = false

    private func load() async {
        do {
            try await store.load()
        } catch {
            loadFailed = true
        }
    }

    private func revoke(_ offsets: IndexSet) {
        guard let row = offsets.first.map({ store.rows[$0] }) else { return }
        isRevoking = true
        Task {
            defer { isRevoking = false }
            do {
                try await store.revoke(row)
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
