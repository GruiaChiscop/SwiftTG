// ChatInfoRecentActionsView.swift

import SwiftUI
import TDLibKit

/// Telegram's Recent Actions for a group or channel: what members and admins did in the last
/// 48 hours, newest first, with search and a filter for kinds of action and admins.
struct ChatInfoRecentActionsView: View {
    // MARK: Lifecycle

    /// `canBanMembers`: whether the user may restrict and ban, which Telegram offers on messages.
    init(chatId: Int64, chatTitle: String, isChannel: Bool, canBanMembers: Bool, service: any TelegramService) {
        self.chatId = chatId
        self.chatTitle = chatTitle
        self.isChannel = isChannel
        self.canBanMembers = canBanMembers
        self.service = service
        _store = State(initialValue: TelegramChatEventLogStore(chatId: chatId, isChannel: isChannel, service: service))
    }

    // MARK: Internal

    let chatId: Int64
    let chatTitle: String
    let isChannel: Bool
    let canBanMembers: Bool
    let service: any TelegramService

    var body: some View {
        List { content }
            .searchable(text: $query)
            .task(id: LoadKey(query: query, filter: filter)) { await load() }
            // Like Telegram: the chat's name, and whether the filter hides anything.
            .navigationTitle(chatTitle)
            .navigationSubtitle(Text(filter.showsEverything
                    ? .recentActionsAllActionsSubtitle
                    : .recentActionsSelectedActionsSubtitle))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button(.recentActionsFilter) { showsFilter = true }
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button(.recentActionsWhatIsThis) { showsExplanation = true }
                    }
                }
                .toast($toast)
                .opensUserProfile($openedProfileId)
                .opensChat($openedChatId)
                .navigationDestination(item: $restrictedUserId) { userId in
                    ChatInfoRestrictMemberView(
                        chatId: chatId,
                        memberId: .messageSenderUser(MessageSenderUser(userId: userId)),
                        service: service,
                    ) { addedToast = $0 }
                }
                .onChange(of: restrictedUserId == nil) { _, isBack in
                    if isBack, let addedToast {
                        toast = addedToast
                        self.addedToast = nil
                    }
                }
                .sheet(item: $stickerPack) { reference in
                    TelegramStickerPackPreview(
                        reference: reference,
                        service: service,
                        chatId: chatId,
                        onSelect: { _ in },
                        preview: { sticker in
                            TelegramStickerView(sticker: sticker, service: service, maxSide: 76, playsAnimation: false)
                        },
                    )
                }
                .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
                    Text(errorMessage ?? "")
                }
                .alert(Text(.recentActionsWhatIsThisTitle), isPresented: $showsExplanation) {} message: {
                    Text(isChannel ? .recentActionsWhatIsThisChannelMessage : .recentActionsWhatIsThisGroupMessage)
                }
                .sheet(isPresented: $showsFilter) {
                    ChatInfoRecentActionsFilterView(filter: filter, isChannel: isChannel, store: store) { newFilter in
                        filter = newFilter
                    }
                }
    }

    // MARK: Private

    private struct LoadKey: Equatable {
        let query: String
        let filter: TelegramChatEventFilter
    }

    @Environment(\.openURL) private var openURL
    @State private var store: TelegramChatEventLogStore
    @State private var query = ""
    @State private var filter = TelegramChatEventFilter()
    @State private var showsFilter = false
    @State private var loadFailed = false
    @State private var showsExplanation = false
    @State private var toast: String?
    /// The exception screen's toast, shown once that screen is gone.
    @State private var addedToast: String?
    @State private var openedProfileId: Int64?
    @State private var openedChatId: Int64?
    @State private var restrictedUserId: Int64?
    @State private var stickerPack: TelegramStickerPackReference?
    @State private var errorMessage: String?
    @State private var showsError = false

    private var handlers: ChatInfoRecentActionHandlers {
        ChatInfoRecentActionHandlers(
            canBan: canBan,
            openActor: openActor,
            openMember: { openedProfileId = $0.memberUserId },
            openLink: { openURL($0) },
            viewStickerSet: { stickerPack = TelegramStickerPackReference(id: TdInt64($0)) },
            copy: copy,
            restrict: { restrictedUserId = $0.messageSenderUserId },
            ban: ban,
            reportFalsePositive: reportFalsePositive,
        )
    }

    @ViewBuilder private var content: some View {
        if let entries = store.entries {
            if entries.isEmpty {
                emptyView
            } else {
                ForEach(store.rows ?? []) { row in
                    if row.batchSummary == nil, let entry = row.entries.first {
                        ChatInfoRecentActionRow(entry: entry, handlers: handlers)
                    } else {
                        ChatInfoRecentActionBatch(row: row, handlers: handlers)
                    }
                }
                if store.hasMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        // Keyed on the count so it runs again after each page.
                        .task(id: entries.count) { await store.loadMore() }
                }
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

    @ViewBuilder private var emptyView: some View {
        if !query.isEmpty {
            ContentUnavailableView(
                String(localized: .recentActionsNoneFoundTitle),
                systemImage: "magnifyingglass",
                description: Text(.recentActionsNoneFoundQueryMessage(query)),
            )
        } else if !filter.showsEverything {
            ContentUnavailableView(
                String(localized: .recentActionsNoneFoundTitle),
                systemImage: "line.3.horizontal.decrease.circle",
                description: Text(.recentActionsNoneFoundMessage),
            )
        } else {
            ContentUnavailableView(
                String(localized: .recentActionsEmptyTitle),
                systemImage: "clock",
                description: Text(isChannel ? .recentActionsEmptyChannelMessage : .recentActionsEmptyGroupMessage),
            )
        }
    }

    /// Like Telegram: only in groups, for someone else whom the user may ban.
    private func canBan(_ entry: TelegramChatEventEntry) -> Bool {
        guard !isChannel, canBanMembers, let sender = entry.messageSenderUserId else { return false }
        return sender != store.currentUserId
    }

    private func openActor(_ entry: TelegramChatEventEntry) {
        if let userId = entry.actorUserId {
            openedProfileId = userId
        } else if let chatId = entry.actorChatId, chatId != self.chatId {
            openedChatId = chatId
        }
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        toast = String(localized: .toastTextCopied)
    }

    private func ban(_ entry: TelegramChatEventEntry) {
        guard let userId = entry.messageSenderUserId else { return }
        Task {
            do {
                try await store.ban(userId: userId)
                toast = String(localized: .toastUserBanned(entry.messageSenderName ?? ""))
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }

    private func reportFalsePositive(_ entry: TelegramChatEventEntry) {
        guard let messageId = entry.messageId else { return }
        Task {
            do {
                try await store.reportFalsePositive(messageId: messageId)
                toast = String(localized: .toastFalsePositiveReported)
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }

    private func load() async {
        do {
            try await store.load(query: query, filter: filter)
            loadFailed = false
        } catch {
            // A new search or leaving the screen cancels the load; that isn't a failure.
            loadFailed = !Task.isCancelled
        }
    }
}
