// ChatInfoMemberPickerView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Picks one regular member of a group or channel, for Add Admin and Add Exception. Admins, the
/// owner and yourself aren't listed.
struct ChatInfoMemberPickerView: View {
    // MARK: Internal

    let chatId: Int64
    let title: LocalizedStringResource
    let service: any TelegramService
    let onPick: (TelegramChatInfoMember) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(pickableMembers) { member in
                    Button {
                        pick(member)
                    } label: {
                        ChatInfoMemberPickRow(member: member)
                    }
                    .buttonStyle(.plain)
                }
                if hasMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .task { await loadNextPage() }
                }
            }
            .overlay {
                if pickableMembers.isEmpty, isLoading {
                    ProgressView(.chatInfoLoadingMembers)
                } else if pickableMembers.isEmpty, !hasMore {
                    if query.isEmpty {
                        ContentUnavailableView(String(localized: .chatInfoNoMembers), systemImage: "person.2.slash")
                    } else {
                        ContentUnavailableView.search
                    }
                }
            }
            .searchable(text: $query, prompt: Text(.chatInfoSearchMembers))
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel) { dismiss() }
                }
            }
        }
        .task { currentUserId = await (try? service.getMe())?.id }
        .task(id: query) { await reload() }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var members = [TelegramChatInfoMember]()
    @State private var currentUserId: Int64?
    @State private var query = ""
    @State private var isLoading = false
    @State private var hasMore = true
    @State private var nextOffset = 0

    private var pickableMembers: [TelegramChatInfoMember] {
        members.filter { member in
            guard case .messageSenderUser(let user) = member.id, user.userId != currentUserId else { return false }
            return member.standing == .member || member.standing == .restricted
        }
    }

    private func reload() async {
        let requestedQuery = query
        isLoading = true
        let page = await TelegramChatInfoLoader(service: service).loadMembers(
            chatId: chatId,
            filter: .members,
            query: requestedQuery,
            offset: 0,
        )
        guard !Task.isCancelled, requestedQuery == query else { return }
        members = page?.members ?? []
        hasMore = page?.hasMore ?? false
        nextOffset = page?.nextOffset ?? 0
        isLoading = false
    }

    private func pick(_ member: TelegramChatInfoMember) {
        onPick(member)
        dismiss()
    }

    private func loadNextPage() async {
        guard !isLoading, hasMore else { return }
        let requestedQuery = query
        isLoading = true
        defer { isLoading = false }
        let page = await TelegramChatInfoLoader(service: service).loadMembers(
            chatId: chatId,
            filter: .members,
            query: requestedQuery,
            offset: nextOffset,
        )
        guard !Task.isCancelled, requestedQuery == query else { return }
        if let page {
            let knownIds = Set(members.map(\.id))
            members.append(contentsOf: page.members.filter { !knownIds.contains($0.id) })
            hasMore = page.hasMore
            nextOffset = page.nextOffset
        } else {
            hasMore = false
        }
    }
}
