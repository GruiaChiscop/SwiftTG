// ChatInfoDiscussionView.swift

import SwiftUI

/// Telegram's Discussion screen: a channel picks the group for comments or unlinks it, and a
/// linked group can open or unlink its channel. Changes apply at once.
struct ChatInfoDiscussionView: View {
    // MARK: Lifecycle

    init(editor: TelegramCommunityEditor, isChannel: Bool, service: any TelegramService) {
        self.editor = editor
        _discussion = State(initialValue: TelegramDiscussionGroup(
            chatId: editor.chatId,
            isChannel: isChannel,
            linkedChatId: editor.linkedChatId,
            service: service,
        ))
    }

    // MARK: Internal

    let editor: TelegramCommunityEditor

    var body: some View {
        Form { content }
            // Like Telegram, search only shows for a long list.
                .searchable(text: $query, isEnabled: (discussion.suitableChats?.count ?? 0) >= Self.searchThreshold)
                .disabled(discussion.isWorking)
                .navigationTitle(Text(discussion.isChannel ? .discussionTitle : .discussionLinkedChannel))
                .navigationBarTitleDisplayMode(.inline)
                .task { await load() }
                .toast($toast)
                .opensChat($openedChatId)
                .alert(linkTitle, isPresented: $showsLinkConfirmation, presenting: pendingGroup) { group in
                    Button(.discussionLinkGroup) { link(group, makingHistoryVisible: false) }
                    Button(.commonCancel, role: .cancel) {}
                } message: { _ in
                    // Like Telegram, the warning is about a private channel's posts reaching the group.
                    if editor.publicUsername == nil {
                        Text(.discussionLinkPrivateMessage)
                    }
                }
                // Telegram's warning has no title.
                .alert(Text(verbatim: ""), isPresented: $showsHistoryWarning, presenting: pendingGroup) { group in
                    Button(.discussionMakeHistoryVisibleProceed) { link(group, makingHistoryVisible: true) }
                    Button(.commonCancel, role: .cancel) {}
                } message: { _ in
                    Text(.discussionMakeHistoryVisible)
                }
                .sheet(isPresented: $showsNewGroup) {
                    ChatInfoDiscussionNewGroupView(
                        discussion: discussion,
                        defaultTitle: String(localized: .discussionNewGroupDefaultName(editor.draft.title)),
                    ) {
                        editor.setLinkedChat(discussion.linkedChat)
                    }
                }
                .sheet(item: $oldChats) { store in
                    ChatInfoOldChatsView(store: store)
                }
                // Like Telegram, a failure says so without a title.
                .alert(Text(verbatim: ""), isPresented: $showsError) {} message: {
                    Text(.commonErrorTryLater)
                }
    }

    // MARK: Private

    /// Telegram offers search from this many groups.
    private static let searchThreshold = 10

    @Environment(\.dismiss) private var dismiss
    @State private var discussion: TelegramDiscussionGroup
    @State private var loadFailed = false
    @State private var pendingGroup: TelegramDiscussionChat?
    @State private var toast: String?
    @State private var openedChatId: Int64?
    @State private var query = ""
    @State private var showsNewGroup = false
    @State private var showsLinkConfirmation = false
    @State private var showsHistoryWarning = false
    @State private var showsError = false
    @State private var oldChats: TelegramOldChats?

    private var linkTitle: Text {
        Text(.discussionLinkConfirm(pendingGroup?.title ?? "", editor.draft.title))
    }

    @ViewBuilder private var content: some View {
        if let linked = discussion.linkedChat {
            Section {
                Button {
                    openedChatId = linked.id
                } label: {
                    ChatInfoDiscussionChatRow(chat: linked)
                }
            } header: {
                Text(discussion.isChannel
                    ? .discussionLinkedGroupHeader(linked.title)
                    : .discussionLinkedChannelHeader(linked.title))
            } footer: {
                Text(.discussionFooter)
            }
            // Telegram keeps unlinking to admins who can change info.
            if discussion.isChannel || editor.canChangeInfo {
                Section {
                    Button(
                        discussion.isChannel ? .discussionUnlinkGroup : .discussionUnlinkChannel,
                        role: .destructive,
                        action: unlink,
                    )
                }
            }
        } else if let chats = discussion.suitableChats {
            Section {
                Button(.discussionCreateGroup) { showsNewGroup = true }
                ForEach(filtered(chats)) { chat in
                    Button {
                        choose(chat)
                    } label: {
                        ChatInfoDiscussionChatRow(chat: chat)
                    }
                }
            } header: {
                Text(.discussionChooseHeader)
            } footer: {
                Text(.discussionFooter)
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

    private func filtered(_ chats: [TelegramDiscussionChat]) -> [TelegramDiscussionChat] {
        query.isEmpty ? chats : chats.filter { $0.title.localizedStandardContains(query) }
    }

    private func load() async {
        do {
            try await discussion.load()
        } catch {
            // Leaving the screen cancels the load; that isn't a failure.
            loadFailed = !Task.isCancelled
        }
    }

    private func choose(_ group: TelegramDiscussionChat) {
        pendingGroup = group
        if group.isForum {
            toast = String(localized: .discussionTopicsUnavailable)
        } else {
            showsLinkConfirmation = true
        }
    }

    private func link(_ group: TelegramDiscussionChat, makingHistoryVisible: Bool) {
        Task {
            do {
                try await discussion.link(group, makingHistoryVisible: makingHistoryVisible)
                editor.setLinkedChat(discussion.linkedChat)
            } catch TelegramDiscussionGroup.LinkError.historyHidden(let upgraded) {
                pendingGroup = upgraded
                showsHistoryWarning = true
            } catch {
                show(error)
            }
        }
    }

    private func unlink() {
        Task {
            do {
                try await discussion.unlink()
                editor.setLinkedChat(nil)
                if !discussion.isChannel {
                    dismiss()
                }
            } catch {
                show(error)
            }
        }
    }

    /// Like Telegram, making a basic group a supergroup while in too many chats opens the list to
    /// leave some.
    private func show(_ error: any Error) {
        if TelegramOldChats.isTooManyChats(error) {
            oldChats = discussion.oldChats(intent: .upgrade)
        } else {
            showsError = true
        }
    }
}
