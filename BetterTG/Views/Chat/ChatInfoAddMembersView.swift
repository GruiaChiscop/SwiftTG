// ChatInfoAddMembersView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's Add Members screen: pick contacts and add them to the group or channel. Contacts
/// already in it are dimmed, like Telegram does for the recent members it knows. People whose
/// privacy settings don't allow it are left out, and an alert says how many.
struct ChatInfoAddMembersView: View {
    // MARK: Internal

    let chatId: Int64
    let isChannel: Bool
    let isSupergroup: Bool
    let service: any TelegramService
    let onAdded: () -> Void

    var body: some View {
        NavigationStack {
            List(filteredContacts, id: \.id) { user in
                Button {
                    toggle(user.id)
                } label: {
                    ChatInfoContactPickRow(user: user, isSelected: selectedUserIds.contains(user.id))
                }
                .buttonStyle(.plain)
                .disabled(memberUserIds.contains(user.id))
            }
            .overlay {
                if isLoading {
                    ProgressView(.newChatLoadingContacts)
                } else if filteredContacts.isEmpty {
                    ContentUnavailableView(
                        String(localized: query.isEmpty ? .newChatNoContacts : .conferenceNoResults),
                        systemImage: query.isEmpty ? "person.crop.circle.badge.xmark" : "magnifyingglass",
                    )
                }
            }
            .searchable(text: $query, prompt: Text(.callsSearchContacts))
            .disabled(isAdding)
            .navigationTitle(Text(isChannel ? .addMembersChannelTitle : .addMembersGroupTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel) { dismiss() }
                        .disabled(isAdding)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isAdding {
                        ProgressView()
                    } else {
                        Button(.addMembersAdd, action: add)
                            .disabled(selectedUserIds.isEmpty)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isAdding)
        .task { await loadContacts() }
        .task { await loadMemberUserIds() }
        .alert(Text(.addMembersSomeNotAdded), isPresented: $showsFailedAlert) {
            Button(.commonOK) { dismiss() }
        } message: {
            Text(.addMembersPrivacyMessage(failedCount))
        }
        .alert(Text(.memberActionFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var contacts = [User]()
    @State private var isLoading = true
    @State private var query = ""
    @State private var selectedUserIds = Set<Int64>()
    @State private var memberUserIds = Set<Int64>()
    @State private var isAdding = false
    @State private var failedCount = 0
    @State private var showsFailedAlert = false
    @State private var errorMessage: String?
    @State private var showsError = false

    private var filteredContacts: [User] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return contacts }
        return contacts.filter { telegramUserDisplayName($0).localizedStandardContains(query) }
    }

    private func toggle(_ userId: Int64) {
        if !selectedUserIds.insert(userId).inserted {
            selectedUserIds.remove(userId)
        }
    }

    private func loadContacts() async {
        defer { isLoading = false }
        guard let result = try? await service.getContacts() else { return }
        contacts = await result.userIds
            .concurrentCompactMap { try? await service.getUser(userId: $0) }
            .sorted {
                telegramUserDisplayName($0).localizedStandardCompare(telegramUserDisplayName($1)) == .orderedAscending
            }
    }

    /// The recent members, up to 200 like Telegram, so contacts already in the chat can't be
    /// picked again.
    private func loadMemberUserIds() async {
        let loader = TelegramChatInfoLoader(service: service)
        var offset = 0
        while offset < 200, !Task.isCancelled {
            guard let page = await loader.loadMembers(chatId: chatId, filter: .members, query: "", offset: offset)
            else { return }
            for member in page.members {
                if case .messageSenderUser(let user) = member.id {
                    memberUserIds.insert(user.userId)
                }
            }
            guard page.hasMore, page.nextOffset > offset else { return }
            offset = page.nextOffset
        }
    }

    private func add() {
        isAdding = true
        Task {
            defer { isAdding = false }
            do {
                let userIds = contacts.map(\.id).filter(selectedUserIds.contains)
                failedCount = try await telegramAddMembers(
                    userIds,
                    chatId: chatId,
                    isSupergroup: isSupergroup,
                    service: service,
                )
                onAdded()
                if failedCount > 0 {
                    showsFailedAlert = true
                } else {
                    dismiss()
                }
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
