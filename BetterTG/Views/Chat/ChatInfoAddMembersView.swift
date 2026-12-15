// ChatInfoAddMembersView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's Add Members screen: pick contacts and add them to the group or channel. Contacts
/// already in it are dimmed, like Telegram does for the recent members it knows. If some people's
/// privacy settings don't allow it, the screen turns into Telegram's invite-link screen; any
/// other failure closes it and the member list says why.
struct ChatInfoAddMembersView: View {
    // MARK: Internal

    let chatId: Int64
    let isChannel: Bool
    let isSupergroup: Bool
    let service: any TelegramService
    let onAdded: () -> Void
    let onShared: (String) -> Void
    let onFailure: (TelegramAddMemberFailure) -> Void

    var body: some View {
        NavigationStack {
            if let invitePeers {
                ChatInfoSendInviteLinkView(
                    peers: invitePeers,
                    link: inviteLink,
                    isChannel: isChannel,
                    service: service,
                    onShared: onShared,
                )
            } else {
                picker
            }
        }
        .interactiveDismissDisabled(isAdding)
        .task { await loadContacts() }
        .task { await loadMemberUserIds() }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var contacts = [User]()
    @State private var isLoading = true
    @State private var query = ""
    @State private var selectedUserIds = Set<Int64>()
    @State private var memberUserIds = Set<Int64>()
    @State private var isAdding = false
    @State private var invitePeers: [ChatInfoInviteLinkPeer]?
    @State private var inviteLink: String?

    private var filteredContacts: [User] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return contacts }
        return contacts.filter { telegramUserDisplayName($0).localizedStandardContains(query) }
    }

    private var picker: some View {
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
            let users = contacts.filter { selectedUserIds.contains($0.id) }
            do {
                let failed = try await telegramAddMembers(
                    users.map(\.id),
                    chatId: chatId,
                    isSupergroup: isSupergroup,
                    service: service,
                )
                onAdded()
                if failed.isEmpty {
                    dismiss()
                } else {
                    inviteLink = await primaryInviteLink()
                    invitePeers = await failed.concurrentCompactMap { failure in
                        guard let user = try? await service.getUser(userId: failure.userId) else { return nil }
                        return ChatInfoInviteLinkPeer(user: user, failure: failure)
                    }
                }
            } catch {
                onFailure(telegramAddMemberFailure(
                    error,
                    isChannel: isChannel,
                    isSupergroup: isSupergroup,
                    bot: users.first(where: isBot).map(member),
                ))
                dismiss()
            }
        }
    }

    /// The main invite link from the chat's full info, as Telegram's `ExportedInvitation`; only
    /// those who may invite people get one.
    private func primaryInviteLink() async -> String? {
        switch await (try? service.getChat(chatId: chatId))?.type {
        case .chatTypeSupergroup(let supergroup):
            try? await service.getSupergroupFullInfo(supergroupId: supergroup.supergroupId).inviteLink?.inviteLink
        case .chatTypeBasicGroup(let group):
            try? await service.getBasicGroupFullInfo(basicGroupId: group.basicGroupId).inviteLink?.inviteLink
        default:
            nil
        }
    }

    private func isBot(_ user: User) -> Bool {
        if case .userTypeBot = user.type {
            true
        } else {
            false
        }
    }

    private func member(_ user: User) -> TelegramChatInfoMember {
        TelegramChatInfoMember(
            id: .messageSenderUser(MessageSenderUser(userId: user.id)),
            name: telegramUserDisplayName(user),
            role: nil,
            presence: nil,
            photo: user.profilePhoto?.small,
            minithumbnail: user.profilePhoto?.minithumbnail,
            placeholderId: user.id,
        )
    }
}
