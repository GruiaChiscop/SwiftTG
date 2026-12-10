// ChatInfoJoinRequestsView.swift

import SwiftUI

/// Telegram's Member Requests screen: people asking to join through links that need approval.
struct ChatInfoJoinRequestsView: View {
    // MARK: Lifecycle

    init(chatId: Int64, isChannel: Bool, service: any TelegramService) {
        _store = State(initialValue: TelegramJoinRequestsStore(chatId: chatId, service: service))
        self.isChannel = isChannel
    }

    // MARK: Internal

    var body: some View {
        List(store.requests) { request in
            ChatInfoJoinRequestRow(
                request: request,
                isChannel: isChannel,
                onApprove: { process(request, approve: true) },
                onDismiss: { process(request, approve: false) },
            )
        }
        .overlay {
            if !store.isLoaded, !loadFailed {
                ProgressView(.chatInfoLoading)
            } else if store.requests.isEmpty {
                ContentUnavailableView(
                    String(localized: .joinRequestsEmptyTitle),
                    systemImage: "person.crop.circle.badge.questionmark",
                    description: Text(isChannel ? .joinRequestsEmptyChannelMessage : .joinRequestsEmptyGroupMessage),
                )
            }
        }
        .navigationTitle(Text(.joinRequestsTitle))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .alert(Text(.joinRequestFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @State private var store: TelegramJoinRequestsStore
    @State private var loadFailed = false
    @State private var errorMessage: String?
    @State private var showsError = false

    private let isChannel: Bool

    private func load() async {
        do {
            try await store.load()
        } catch {
            loadFailed = true
        }
    }

    private func process(_ request: TelegramJoinRequestsStore.Request, approve: Bool) {
        Task {
            do {
                try await store.process(request, approve: approve)
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
