// ChatInfoEditView.swift

import PhotosUI
import SwiftUI

/// Telegram's Edit screen for a group or channel: photo, name and description, the type,
/// history, topics, member permissions and signature settings, and deleting it. Changes apply on
/// Done.
struct ChatInfoEditView: View {
    // MARK: Lifecycle

    init(chatId: Int64, isChannel: Bool, service: any TelegramService, onDelete: @escaping () -> Void) {
        _editor = State(initialValue: TelegramCommunityEditor(chatId: chatId, service: service))
        self.isChannel = isChannel
        self.service = service
        self.onDelete = onDelete
    }

    // MARK: Internal

    var body: some View {
        NavigationStack {
            Form { content }
                // Saving writes the trimmed values back into the draft, so it can't change meanwhile.
                    .disabled(editor.isSaving)
                    .navigationTitle(Text(.chatEditTitle))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { toolbarContent }
                    .navigationDestination(isPresented: $showsType) {
                        ChatInfoEditTypeView(editor: editor, isChannel: isChannel)
                    }
                    .navigationDestination(isPresented: $showsInviteLinks) {
                        ChatInfoInviteLinksView(
                            chatId: editor.chatId,
                            isChannel: isChannel,
                            publicUsername: editor.publicUsername,
                            service: service,
                        )
                    }
                    .navigationDestination(isPresented: $showsJoinRequests) {
                        ChatInfoJoinRequestsView(chatId: editor.chatId, isChannel: isChannel, service: service)
                    }
                    .navigationDestination(isPresented: $showsDiscussion) {
                        ChatInfoDiscussionView(editor: editor, isChannel: isChannel, service: service)
                    }
                    .navigationDestination(isPresented: $showsReactions) {
                        ChatInfoReactionsView(editor: editor, isChannel: isChannel, service: service)
                    }
                    .navigationDestination(isPresented: $showsPermissions) {
                        ChatInfoPermissionsView(editor: editor, service: service)
                    }
        }
        .interactiveDismissDisabled(editor.hasChanges || editor.isSaving)
        .task { await load() }
        .task(id: pickedPhotoItem) { await loadPickedPhoto() }
        .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
        .alert(Text(isChannel ? .chatEditDeleteChannel : .chatEditDeleteGroup), isPresented: $showsDeleteConfirmation) {
            Button(isChannel ? .chatEditDeleteChannel : .chatEditDeleteGroup, role: .destructive) {
                dismiss()
                onDelete()
            }
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(isChannel ? .chatEditDeleteChannelMessage : .chatEditDeleteGroupMessage)
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var editor: TelegramCommunityEditor
    @State private var pickedPhotoItem: PhotosPickerItem?
    @State private var errorMessage: String?
    @State private var showsError = false
    @State private var loadFailed = false
    @State private var showsType = false
    @State private var showsPermissions = false
    @State private var showsReactions = false
    @State private var showsDiscussion = false
    @State private var showsInviteLinks = false
    @State private var showsJoinRequests = false
    @State private var showsDeleteConfirmation = false

    private let isChannel: Bool
    private let service: any TelegramService
    private let onDelete: () -> Void

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(.commonCancel) { dismiss() }
                .disabled(editor.isSaving)
        }
        ToolbarItem(placement: .confirmationAction) {
            if editor.isSaving {
                ProgressView()
            } else {
                Button(.commonDone) { save() }
                    .disabled(!editor.isLoaded || !editor.canSave)
            }
        }
    }

    private var reactionsSummary: String {
        let reactions = editor.draft.reactions
        return switch reactions.mode {
        case .all: String(localized: .chatReactionsAll)
        case .some: String(localized: .reactionsSummaryEnabled(reactions.listedEmojis.count { reactions[allows: $0] }))
        case .none: String(localized: .reactionsSummaryOff)
        }
    }

    @ViewBuilder private var content: some View {
        if editor.isLoaded {
            if editor.canEditInfo {
                infoSection
            }
            if editor.canEditType {
                Section {
                    Button {
                        showsType = true
                    } label: {
                        LabeledContent(
                            isChannel ? .chatEditChannelType : .chatEditGroupType,
                            value: String(localized: editor.draft
                                .isPublic ? .chatEditTypePublic : .chatEditTypePrivate),
                        )
                        .foregroundStyle(.primary)
                    }
                }
            }
            if editor.canManageInviteLinks {
                linksSection
            }
            if editor.canEditDiscussion {
                discussionSection
            }
            if editor.canEditReactions {
                reactionsSection
            }
            if editor.canEditHistory {
                historySection
            }
            if editor.canEditTopics {
                Section {
                    Toggle(.chatEditTopics, isOn: $editor.draft.isForum)
                } footer: {
                    Text(.chatEditTopicsFooter)
                }
            }
            if editor.canEditPermissions {
                permissionsSection
            }
            if editor.canEditSignMessages {
                Section {
                    Toggle(.chatEditSignMessages, isOn: $editor.draft.signMessages)
                } footer: {
                    Text(.chatEditSignMessagesFooter)
                }
            }
            if editor.canDelete {
                Section {
                    Button(isChannel ? .chatEditDeleteChannel : .chatEditDeleteGroup, role: .destructive) {
                        showsDeleteConfirmation = true
                    }
                    .disabled(editor.isSaving)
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

    private var infoSection: some View {
        Section {
            PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                Text(editor.pendingPhotoData == nil ? .chatEditSetNewPhoto : .chatEditChooseDifferentPhoto)
            }
            TextField(
                String(localized: isChannel ? .chatEditChannelName : .chatEditGroupName),
                text: $editor.draft.title,
            )
            TextField(String(localized: .chatEditDescription), text: $editor.draft.description, axis: .vertical)
        }
    }

    private var historySection: some View {
        Section {
            Picker(.chatEditChatHistory, selection: $editor.draft.isAllHistoryAvailable) {
                Text(.chatEditHistoryVisible).tag(true)
                Text(.chatEditHistoryHidden).tag(false)
            }
            .pickerStyle(.navigationLink)
        } footer: {
            Text(editor.draft.isAllHistoryAvailable ? .chatEditHistoryVisibleFooter : .chatEditHistoryHiddenFooter)
        }
    }

    private var linksSection: some View {
        Section {
            Button {
                showsInviteLinks = true
            } label: {
                Text(.inviteLinksTitle)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if editor.pendingJoinRequestCount > 0 {
                Button {
                    showsJoinRequests = true
                } label: {
                    LabeledContent(.joinRequestsTitle, value: editor.pendingJoinRequestCount.formatted())
                        .foregroundStyle(.primary)
                }
            }
        }
    }

    private var discussionSection: some View {
        Section {
            Button {
                showsDiscussion = true
            } label: {
                LabeledContent(
                    isChannel ? .discussionTitle : .discussionLinkedChannel,
                    value: editor.linkedChatTitle ?? String(localized: .discussionAdd),
                )
                .foregroundStyle(.primary)
            }
        }
    }

    private var reactionsSection: some View {
        Section {
            Button {
                showsReactions = true
            } label: {
                LabeledContent(.chatInfoReactions, value: reactionsSummary)
                    .foregroundStyle(.primary)
            }
        }
    }

    private var permissionsSection: some View {
        Section {
            Button {
                showsPermissions = true
            } label: {
                let count = editor.draft.permissions.enabledCount(isForum: editor.draft.isForum)
                LabeledContent(.chatEditPermissions, value: "\(count.enabled)/\(count.total)")
                    .foregroundStyle(.primary)
            }
        }
    }

    private func load() async {
        do {
            try await editor.load()
        } catch {
            loadFailed = true
        }
    }

    private func loadPickedPhoto() async {
        guard let pickedPhotoItem,
              let data = try? await pickedPhotoItem.loadTransferable(type: Data.self) else { return }
        editor.pendingPhotoData = data
    }

    private func save() {
        Task {
            do {
                try await editor.save()
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
