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
        List {
            ForEach(store.requests) { request in
                ChatInfoJoinRequestRow(
                    request: request,
                    isChannel: isChannel,
                    onOpen: { open(request) },
                    onApprove: { process(request, approve: true) },
                    onDismiss: { process(request, approve: false) },
                )
            }
            if store.hasMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .task { await loadMore() }
            }
        }
        .overlay {
            if !store.isLoaded, !loadFailed {
                ProgressView(.chatInfoLoading)
            } else if store.requests.isEmpty, !query.isEmpty {
                ContentUnavailableView.search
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
        .searchable(text: $query)
        .task(id: query) { await load() }
        .opensUserChat($openedUserId)
        .alert(Text(.joinRequestFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @State private var store: TelegramJoinRequestsStore
    @State private var loadFailed = false
    @State private var query = ""
    @State private var openedUserId: Int64?
    @State private var errorMessage: String?
    @State private var showsError = false

    private let isChannel: Bool

    private func load() async {
        do {
            try await store.load(query: query)
        } catch {
            if !Task.isCancelled {
                loadFailed = true
            }
        }
    }

    private func loadMore() async {
        try? await store.loadMore()
    }

    private func open(_ request: TelegramJoinRequestsStore.Request) {
        openedUserId = request.id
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
