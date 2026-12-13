// ChatInfoRecentActionsFilterView.swift

import SwiftUI

/// Telegram's Recent Actions filter sheet: kinds of action in three sections, Members and Admins,
/// Settings and Messages, each opening to its own kinds, then which admins' actions show, and
/// Apply Filter.
struct ChatInfoRecentActionsFilterView: View {
    // MARK: Lifecycle

    init(
        filter: TelegramChatEventFilter,
        isChannel: Bool,
        store: TelegramChatEventLogStore,
        onApply: @escaping (TelegramChatEventFilter) -> Void,
    ) {
        _draft = State(initialValue: filter)
        self.isChannel = isChannel
        self.store = store
        self.onApply = onApply
    }

    // MARK: Internal

    let isChannel: Bool
    let store: TelegramChatEventLogStore
    let onApply: (TelegramChatEventFilter) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(TelegramChatEventFilter.Group.allCases, id: \.self) { group in
                        ChatInfoRecentActionsFilterGroup(
                            title: title(for: group),
                            categories: group.categories,
                            isOn: $draft[includesGroup: group],
                            filter: $draft,
                            categoryTitle: title(for:),
                        )
                    }
                } header: {
                    Text(.recentActionsFilterActions)
                }
                if let admins, !admins.isEmpty {
                    Section {
                        Toggle(.recentActionsAllAdmins, isOn: $draft.includesAllAdmins)
                        ForEach(admins) { admin in
                            Toggle(admin.name, isOn: $draft[includesAdmin: admin.id])
                        }
                    } header: {
                        Text(.recentActionsFilterAdmins)
                    }
                }
            }
            .navigationTitle(Text(.recentActionsTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
        }
        .task { await loadAdmins() }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var draft: TelegramChatEventFilter
    @State private var admins: [TelegramChatEventAdmin]?

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(.commonCancel) { dismiss() }
        }
        ToolbarItem(placement: .bottomBar) {
            Button(.recentActionsApplyFilter, action: apply)
                .disabled(!draft.isValid)
        }
    }

    private func title(for group: TelegramChatEventFilter.Group) -> LocalizedStringResource {
        switch group {
        case .members: isChannel ? .recentActionsFilterSubscribersSection : .recentActionsFilterMembersSection
        case .settings: isChannel
            ? .recentActionsFilterChannelSettingsSection
            : .recentActionsFilterGroupSettingsSection
        case .messages: .recentActionsFilterMessagesSection
        }
    }

    private func title(for category: TelegramChatEventFilter.Category) -> LocalizedStringResource {
        switch category {
        case .restrictions: .recentActionsFilterRestrictions
        case .admins: .recentActionsFilterNewAdmins
        case .newMembers: isChannel ? .recentActionsFilterNewSubscribers : .recentActionsFilterNewMembers
        case .info: isChannel ? .recentActionsFilterChannelInfo : .recentActionsFilterGroupInfo
        case .inviteLinks: .recentActionsFilterInviteLinks
        case .deletedMessages: .recentActionsFilterDeletedMessages
        case .editedMessages: .recentActionsFilterEditedMessages
        case .pinnedMessages: .recentActionsFilterPinnedMessages
        case .leaving: isChannel ? .recentActionsFilterSubscribersLeft : .recentActionsFilterMembersLeft
        case .videoChats: isChannel ? .recentActionsFilterLiveStreams : .recentActionsFilterVoiceChats
        }
    }

    private func loadAdmins() async {
        guard admins == nil, let loaded = try? await store.administrators() else { return }
        admins = loaded
        draft.adminIds = loaded.map(\.id)
    }

    private func apply() {
        onApply(draft)
        dismiss()
    }
}
