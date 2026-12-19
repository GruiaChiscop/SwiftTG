// ChatInfoJoinRequestsView.swift

import SwiftUI

/// Telegram's Member Requests screen: people asking to join through links that need approval.
/// The description's "additional links" opens the Invite Links screen, as in Telegram.
struct ChatInfoJoinRequestsView: View {
    // MARK: Lifecycle

    init(chatId: Int64, isChannel: Bool, service: any TelegramService) {
        _store = State(initialValue: TelegramJoinRequestsStore(chatId: chatId, service: service))
        self.isChannel = isChannel
        self.service = service
    }

    // MARK: Internal

    var body: some View {
        List {
            if !store.requests.isEmpty {
                Section {
                    Text(AttributedString(localized: isChannel
                            ? .joinRequestsDescriptionChannel
                            : .joinRequestsDescriptionGroup))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .environment(\.openURL, OpenURLAction { _ in
                            showsInviteLinks = true
                            return .handled
                        })
                }
                Section {
                    ForEach(store.requests) { request in
                        ChatInfoJoinRequestRow(
                            request: request,
                            isChannel: isChannel,
                            onOpen: { openedProfileId = request.id },
                            onApprove: { process(request, approve: true) },
                            onMessage: { openedChatUserId = request.id },
                            onDismiss: { process(request, approve: false) },
                        )
                    }
                    if store.hasMore {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .task { await loadMore() }
                    }
                } header: {
                    Text(.inviteLinkPeopleRequested(store.totalCount))
                }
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
        // Like Telegram, search shows once there are requests, and waits for typing to settle.
        // Telegram's search is a button in the toolbar.
        .searchable(text: $query, isEnabled: hasRequests, prompt: Text(.joinRequestsSearchPlaceholder))
        .searchToolbarBehavior(.minimize)
        .task(id: query) {
            if !query.isEmpty {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
            }
            await load()
            if query.isEmpty {
                hasRequests = !store.requests.isEmpty
            }
        }
        .opensUserProfile($openedProfileId)
        .opensUserChat($openedChatUserId)
        .toast($toast)
        .navigationDestination(isPresented: $showsInviteLinks) {
            ChatInfoInviteLinksView(chatId: store.chatId, isChannel: isChannel, service: service)
        }
        .alert(Text(verbatim: ""), isPresented: $showsError) {} message: {
            Text(.commonErrorTryLater)
        }
    }

    // MARK: Private

    @State private var store: TelegramJoinRequestsStore
    @State private var loadFailed = false
    @State private var query = ""
    @State private var openedProfileId: Int64?
    @State private var openedChatUserId: Int64?
    @State private var hasRequests = false
    @State private var toast: String?
    @State private var showsError = false
    @State private var showsInviteLinks = false

    private let isChannel: Bool
    private let service: any TelegramService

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

    private func process(_ request: TelegramJoinRequestsStore.Request, approve: Bool) {
        Task {
            do {
                try await store.process(request, approve: approve)
                if approve {
                    let name = telegramUserDisplayName(request.user)
                    toast = String(localized: isChannel ? .toastUserAddedToChannel(name) : .toastUserAddedToGroup(name))
                }
            } catch {
                showsError = true
            }
        }
    }
}
