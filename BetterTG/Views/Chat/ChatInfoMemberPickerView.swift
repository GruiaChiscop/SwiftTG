// ChatInfoMemberPickerView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's member picker for Add Admin and Add Exception (`ChannelMembersSearchController`):
/// the members who are your contacts, then everyone else, admins and the owner included. A search
/// also finds people on Telegram who aren't members. You aren't listed.
struct ChatInfoMemberPickerView: View {
    // MARK: Internal

    enum Purpose {
        case addAdmin
        case addException
    }

    let chatId: Int64
    let purpose: Purpose
    let isChannel: Bool
    let service: any TelegramService
    let onPick: (TelegramChatInfoMember) -> Void

    var body: some View {
        NavigationStack {
            List {
                if isSearching {
                    section(.memberPickerSearchMembers, members: listedMembers)
                    if !globalResults.isEmpty {
                        section(.memberPickerGlobalSearch, members: globalResults)
                    }
                } else {
                    if !listedContacts.isEmpty {
                        section(.memberPickerContacts, members: listedContacts)
                    }
                    section(
                        isChannel ? .memberPickerChannelSubscribers : .memberPickerGroupMembers,
                        members: listedMembers,
                    )
                }
                if hasMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .task { await loadNextPage() }
                }
            }
            .overlay {
                if isEmpty, isLoading {
                    ProgressView(.chatInfoLoadingMembers)
                } else if isEmpty, !hasMore {
                    if isSearching {
                        ContentUnavailableView.search
                    } else {
                        ContentUnavailableView(String(localized: .chatInfoNoMembers), systemImage: "person.2.slash")
                    }
                }
            }
            .searchable(text: $query, prompt: Text(.commonSearch))
            .navigationTitle(Text(isChannel ? .chatInfoSubscribers : .chatInfoMembers))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel) { dismiss() }
                }
            }
            // Like Telegram, without a title.
            .alert(Text(verbatim: ""), isPresented: $showsAdminError) {} message: {
                Text(.memberPickerAdminCantRestrict)
            }
        }
        .task { await loadContacts() }
        .task(id: query) { await reload() }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var members = [TelegramChatInfoMember]()
    @State private var contacts = [TelegramChatInfoMember]()
    @State private var globalResults = [TelegramChatInfoMember]()
    @State private var currentUserId: Int64?
    @State private var query = ""
    @State private var isLoading = false
    @State private var hasMore = true
    @State private var nextOffset = 0
    @State private var showsAdminError = false

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedQuery.isEmpty
    }

    private var listedContacts: [TelegramChatInfoMember] {
        contacts.filter(isListed)
    }

    /// Without a search, the contacts already have their own section.
    private var listedMembers: [TelegramChatInfoMember] {
        let contactIds = isSearching ? [] : Set(contacts.map(\.id))
        return members.filter { isListed($0) && !contactIds.contains($0.id) }
    }

    private var isEmpty: Bool {
        listedMembers.isEmpty && (isSearching ? globalResults.isEmpty : listedContacts.isEmpty)
    }

    private func section(_ title: LocalizedStringResource, members: [TelegramChatInfoMember]) -> some View {
        Section {
            ForEach(members) { member in
                Button {
                    pick(member)
                } label: {
                    ChatInfoMemberPickRow(member: member, label: label(for: member))
                }
                .buttonStyle(.plain)
                .disabled(member.standing == .creator)
            }
        } header: {
            Text(title)
        }
    }

    /// Telegram leaves out you and anyone banned.
    private func isListed(_ member: TelegramChatInfoMember) -> Bool {
        guard case .messageSenderUser(let user) = member.id, user.userId != currentUserId else { return false }
        return member.standing != .banned
    }

    /// The owner can't be made an admin, so Telegram names them instead of saying when they were
    /// last seen.
    private func label(for member: TelegramChatInfoMember) -> String? {
        purpose == .addAdmin && member.standing == .creator ? String(localized: .memberPickerOwner) : nil
    }

    private func pick(_ member: TelegramChatInfoMember) {
        if purpose == .addException, member.standing == .administrator(canBeEdited: false) {
            showsAdminError = true
            return
        }
        onPick(member)
        dismiss()
    }

    private func loadContacts() async {
        currentUserId = await (try? service.getMe())?.id
        contacts = await TelegramChatInfoLoader(service: service).loadContactMembers(chatId: chatId)
    }

    private func reload() async {
        let requestedQuery = trimmedQuery
        isLoading = true
        let page = await TelegramChatInfoLoader(service: service).loadMembers(
            chatId: chatId,
            filter: .members,
            query: requestedQuery,
            offset: 0,
        )
        guard !Task.isCancelled, requestedQuery == trimmedQuery else { return }
        members = page?.members ?? []
        hasMore = page?.hasMore ?? false
        nextOffset = page?.nextOffset ?? 0
        isLoading = false
        let found = requestedQuery.isEmpty ? [] : await searchGlobally(requestedQuery)
        // A newer search may already have shown its own results.
        guard !Task.isCancelled else { return }
        globalResults = found
    }

    /// People on Telegram matching the search who aren't among the members found, like
    /// Telegram's `searchRemotePeers`.
    private func searchGlobally(_ query: String) async -> [TelegramChatInfoMember] {
        guard let result = try? await service.searchPublicChats(query: query, typeFilter: nil) else { return [] }
        let memberIds = Set(members.map(\.id))
        let chats = await result.chatIds.concurrentCompactMap { try? await service.getChat(chatId: $0) }
        let userIds = chats.compactMap { chat -> Int64? in
            guard case .chatTypePrivate(let value) = chat.type,
                  !memberIds.contains(.messageSenderUser(MessageSenderUser(userId: value.userId)))
            else { return nil }
            return value.userId
        }
        let users = await userIds.concurrentCompactMap { try? await service.getUser(userId: $0) }
        return users.map(TelegramChatInfoMember.init(user:)).filter(isListed)
    }

    private func loadNextPage() async {
        guard !isLoading, hasMore else { return }
        let requestedQuery = trimmedQuery
        isLoading = true
        defer { isLoading = false }
        let page = await TelegramChatInfoLoader(service: service).loadMembers(
            chatId: chatId,
            filter: .members,
            query: requestedQuery,
            offset: nextOffset,
        )
        guard !Task.isCancelled, requestedQuery == trimmedQuery else { return }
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
