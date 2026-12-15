// ChatInfoEditView.swift

import PhotosUI
import SwiftUI
import TDLibKit

/// Telegram's Edit screen for a group or channel: photo, name and description, the type,
/// history, topics, member permissions and signature settings, and deleting it. Like Telegram,
/// Done applies the name and description; everything else applies as it changes.
struct ChatInfoEditView: View {
    // MARK: Lifecycle

    /// `onUpgrade` gets the new chat's id when a basic group became a supergroup, and
    /// `onTopicsToggle` the chat's id once topics were turned on or off.
    init(
        chatId: Int64,
        isChannel: Bool,
        service: any TelegramService,
        onUpgrade: @escaping (Int64) -> Void,
        onTopicsToggle: @escaping (Int64) -> Void,
        onDelete: @escaping () -> Void,
    ) {
        self.onUpgrade = onUpgrade
        self.onTopicsToggle = onTopicsToggle
        _editor = State(initialValue: TelegramCommunityEditor(chatId: chatId, service: service))
        self.isChannel = isChannel
        self.service = service
        self.onDelete = onDelete
    }

    // MARK: Internal

    var body: some View {
        NavigationStack {
            form
                // Like Telegram, a group's reactions apply on leaving their screen, and so
                // does switching a channel's off.
                    .onChange(of: showsReactions) { _, isShown in
                        if !isShown, !isChannel || editor.draft.reactions.mode == .none {
                            run(editor.applyReactions)
                        }
                    }
                    .onChange(of: editor.draft.isAllHistoryAvailable) { run(editor.applyHistory) }
                    .toast($toast)
                    .onChange(of: editor.chatId) { _, chatId in
                        if editor.upgradedFromChatId != nil {
                            onUpgrade(chatId)
                        }
                    }
                    .navigationDestination(isPresented: $showsHistory) {
                        ChatInfoHistoryView(
                            isAllHistoryAvailable: editor.draft.isAllHistoryAvailable,
                            isBasicGroup: editor.supergroupId == nil,
                        ) { editor.draft.isAllHistoryAvailable = $0 }
                    }
                    .navigationDestination(isPresented: $showsStatistics) {
                        ChatInfoStatisticsView(chatId: editor.chatId, isChannel: isChannel, service: service)
                    }
                    .navigationDestination(isPresented: $showsAppearance) {
                        ChatInfoAppearanceView(chatId: editor.chatId, service: service) {
                            toast = String(localized: .appearanceApplied)
                        }
                    }
                    .navigationDestination(isPresented: $showsDirectMessages) {
                        ChatInfoDirectMessagesView(settings: editor.directMessages) { message in
                            errorMessage = message
                            showsError = true
                        }
                    }
                    .sheet(item: $editor.oldChats) { store in
                        ChatInfoOldChatsView(store: store)
                    }
                    .sheet(item: $boostLevels, onDismiss: refreshBoostLevel) { store in
                        ChatInfoBoostLevelsView(store: store) { toast = $0 }
                    }
                    .onChange(of: editor.isLoaded) { autoTranslate = editor.draft.hasAutomaticTranslation }
                    .onChange(of: editor.draft.hasAutomaticTranslation) { _, value in autoTranslate = value }
                    .onChange(of: autoTranslate) { _, value in toggleAutoTranslate(value) }
                    .navigationDestination(isPresented: $showsTopics) {
                        ChatInfoTopicsView(editor: editor, onToggle: onTopicsToggle)
                    }
                    .navigationDestination(isPresented: $showsRecentActions) {
                        ChatInfoRecentActionsView(
                            chatId: editor.chatId,
                            chatTitle: editor.draft.title,
                            isChannel: isChannel,
                            canBanMembers: editor.isCreator || editor.canRestrictMembers,
                            service: service,
                        )
                    }
                    .navigationDestination(item: $memberList) { filter in
                        ChatInfoMembersView(
                            chatId: editor.chatId,
                            isChannel: isChannel,
                            filter: filter,
                            service: service,
                            opensMemberSettings: true,
                        )
                    }
                    .navigationDestination(isPresented: $showsAffiliatePrograms) {
                        ChatInfoAffiliateProgramsView(
                            store: TelegramAffiliatePrograms(chatId: editor.chatId, service: service),
                            chatTitle: editor.draft.title,
                        )
                    }
                    .navigationDestination(isPresented: $showsPermissions) {
                        ChatInfoPermissionsView(editor: editor, service: service)
                    }
        }
        .interactiveDismissDisabled(editor.hasChanges || editor.isSaving)
        .task { await load() }
        .task(id: pickedPhotoItem) { await loadPickedPhoto() }
        .sheet(isPresented: $showsEmojiAvatar) {
            ChatInfoEmojiAvatarView(isChannel: isChannel, service: service, onSet: editor.applyEmojiPhoto)
        }
        .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
        // Like Telegram, removing the photo asks first.
        .alert(Text(.chatEditDeletePhoto), isPresented: $showsRemovePhotoConfirmation) {
            Button(.chatEditRemovePhotoConfirm, role: .destructive) { run(editor.removePhoto) }
            Button(.commonCancel, role: .cancel) {}
        }
        // Telegram's question, with its Delete for All button.
        .alert(
            Text(isChannel
                ? .chatEditDeleteChannelConfirm(editor.savedTitle)
                : .chatEditDeleteGroupConfirm(editor.savedTitle)),
            isPresented: $showsDeleteConfirmation,
        ) {
            Button(.chatEditDeleteForAll, role: .destructive) {
                dismiss()
                onDelete()
            }
            Button(.commonCancel, role: .cancel) {}
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var editor: TelegramCommunityEditor
    @State private var pickedPhotoItem: PhotosPickerItem?
    @State private var showsEmojiAvatar = false
    @State private var showsHistory = false
    @State private var errorMessage: String?
    @State private var showsError = false
    @State private var loadFailed = false
    @State private var showsType = false
    @State private var showsPermissions = false
    @State private var showsReactions = false
    @State private var showsDiscussion = false
    @State private var showsRecentActions = false
    @State private var showsAffiliatePrograms = false
    @State private var showsInviteLinks = false
    @State private var showsJoinRequests = false
    @State private var showsDeleteConfirmation = false
    @State private var showsRemovePhotoConfirmation = false
    @State private var memberList: TelegramChatInfoMemberFilter?
    @State private var showsTopics = false
    @State private var showsDirectMessages = false
    @State private var showsAppearance = false
    @State private var showsStatistics = false
    @State private var autoTranslate = false
    @State private var boostLevels: TelegramBoostLevels?
    @State private var toast: String?

    private let isChannel: Bool
    private let service: any TelegramService
    private let onDelete: () -> Void
    private let onUpgrade: (Int64) -> Void
    private let onTopicsToggle: (Int64) -> Void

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

    /// Telegram's value: All Reactions, Disabled, or how many are allowed, paid ones included.
    private var reactionsSummary: String {
        let reactions = editor.draft.reactions
        let paid = isChannel && reactions.allowsPaid ? 1 : 0
        let count = reactions.emojis.count + reactions.customEmojiIds.count + paid
        return switch reactions.mode {
        case .all: String(localized: .chatReactionsAll)
        case .some where count > 0: count.formatted()
        case .none, .some: String(localized: .reactionsSummaryOff)
        }
    }

    /// The form with its first destinations, split from `body` so it type-checks quickly.
    private var form: some View {
        Form { content }
            // Saving writes the trimmed values back into the draft, so it can't change meanwhile.
                .disabled(editor.isSaving)
                .navigationTitle(Text(.chatEditTitle))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbarContent }
                .navigationDestination(isPresented: $showsType) {
                    ChatInfoEditTypeView(editor: editor, isChannel: isChannel, service: service)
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
    }

    /// Telegram's Edit screen in its order. Groups: type and history, then links, linked channel,
    /// reactions and topics, then members, permissions, admins, requests, removed users and recent
    /// actions. Channels: type, links, discussion and reactions, then admins, subscribers,
    /// requests, statistics, removed users and recent actions.
    @ViewBuilder private var content: some View {
        if editor.isLoaded {
            if editor.canEditInfo {
                infoSection
            }
            if isChannel {
                channelSections
            } else {
                groupSections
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

    @ViewBuilder private var groupSections: some View {
        if editor.canEditType || editor.canEditHistory {
            Section {
                if editor.canEditType {
                    typeRow
                }
                if editor.canEditHistory {
                    historyRow
                }
            }
        }
        Section {
            if editor.canManageInviteLinks {
                inviteLinksRow
            }
            if editor.canEditDiscussion {
                discussionRow
            }
            if editor.canEditReactions {
                reactionsRow
            }
            if editor.canEditAppearance {
                appearanceRow
            }
            if editor.canEditTopics {
                Button {
                    if let reason = editor.topicsUnavailableReason {
                        toast = reason
                    } else {
                        showsTopics = true
                    }
                } label: {
                    LabeledContent(
                        .chatEditTopics,
                        value: String(localized: editor.draft.isForum ? .topicsEnabled : .topicsDisabled),
                    )
                    .foregroundStyle(.primary)
                }
            }
        } footer: {
            if editor.canEditTopics {
                Text(.chatEditTopicsFooter)
            }
        }
        Section {
            // Telegram's basic groups have no Members row here.
            if editor.canViewAdminsAndBanned, editor.supergroupId != nil {
                countRow(.chatInfoMembers, count: editor.memberCount) { memberList = .members }
            }
            if editor.canEditPermissions {
                permissionsRow
            }
            if editor.canViewAdminsAndBanned {
                countRow(.chatInfoAdministrators, count: editor.administratorCount) { memberList = .administrators }
            }
            if editor.canViewAdminsAndBanned, editor.pendingJoinRequestCount > 0 {
                joinRequestsRow
            }
            if editor.canViewAdminsAndBanned, editor.supergroupId != nil {
                countRow(.permissionsRemovedUsers, count: editor.bannedCount) { memberList = .banned }
            }
            if editor.canViewRecentActions {
                recentActionsRow
            }
        }
    }

    @ViewBuilder private var channelSections: some View {
        Section {
            if editor.canEditType {
                typeRow
            }
            if editor.canManageInviteLinks {
                inviteLinksRow
            }
            if editor.canEditDiscussion {
                discussionRow
            }
            if editor.canEditReactions {
                reactionsRow
            }
            if editor.canEditAppearance {
                appearanceRow
            }
            if editor.canEditChannelExtras {
                Toggle(.autoTranslateMessages, isOn: $autoTranslate)
                Button {
                    showsDirectMessages = true
                } label: {
                    LabeledContent(.directMessagesTitle, value: editor.directMessages.summary)
                        .foregroundStyle(.primary)
                }
            }
        }
        Section {
            if editor.canViewAdminsAndBanned {
                countRow(.chatInfoAdministrators, count: editor.administratorCount) { memberList = .administrators }
                countRow(.chatInfoSubscribers, count: editor.memberCount) { memberList = .members }
            }
            if editor.canViewAdminsAndBanned, editor.pendingJoinRequestCount > 0 {
                joinRequestsRow
            }
            if editor.canViewStatistics {
                Button {
                    showsStatistics = true
                } label: {
                    Text(.chatEditStatisticsAndBoosts)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if editor.canViewAdminsAndBanned {
                countRow(.permissionsRemovedUsers, count: editor.bannedCount) { memberList = .banned }
            }
            if editor.canViewRecentActions {
                recentActionsRow
            }
            if editor.canJoinAffiliatePrograms {
                Button {
                    showsAffiliatePrograms = true
                } label: {
                    Text(.affiliateProgramsTitle)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder private var typeRow: some View {
        // Like Telegram, a location-based group's owner sees its place and its public link.
        if let location = editor.location {
            Button {
                ChatInfoLocationSection.openInMaps(location)
            } label: {
                LabeledContent(String(localized: .chatInfoLocation), value: location.address)
                    .foregroundStyle(.primary)
            }
            Button {
                showsType = true
            } label: {
                LabeledContent(
                    String(localized: .chatEditPublicLink),
                    value: editor.publicUsername.map { "@\($0)" } ?? String(localized: .chatEditPublicLinkAdd),
                )
                .foregroundStyle(.primary)
            }
        } else {
            Button {
                showsType = true
            } label: {
                LabeledContent(
                    isChannel ? .chatEditChannelType : .chatEditGroupType,
                    value: String(localized: editor.draft.isPublic ? .chatEditTypePublic : .chatEditTypePrivate),
                )
                .foregroundStyle(.primary)
            }
        }
    }

    private var historyRow: some View {
        Button {
            showsHistory = true
        } label: {
            LabeledContent(
                .chatEditChatHistory,
                value: String(localized: editor.draft.isAllHistoryAvailable
                    ? .chatEditHistoryVisible
                    : .chatEditHistoryHidden),
            )
            .foregroundStyle(.primary)
        }
    }

    private var inviteLinksRow: some View {
        countRow(.inviteLinksTitle, count: editor.inviteLinkCount) { showsInviteLinks = true }
    }

    private var joinRequestsRow: some View {
        countRow(.joinRequestsTitle, count: editor.pendingJoinRequestCount) { showsJoinRequests = true }
    }

    private var appearanceRow: some View {
        Button {
            showsAppearance = true
        } label: {
            if editor.appearanceNeedsBoost {
                LabeledContent(.chatAppearanceTitle, value: String(localized: .chatEditLevelPlusBadge(1)))
                    .foregroundStyle(.primary)
            } else {
                Text(.chatAppearanceTitle)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var recentActionsRow: some View {
        Button {
            showsRecentActions = true
        } label: {
            Text(.recentActionsTitle)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var infoSection: some View {
        Section {
            PhotosPicker(selection: $pickedPhotoItem, matching: .any(of: [.images, .videos])) {
                Text(editor.hasPhoto ? .chatEditChangePhoto : .chatEditSetPhoto)
            }
            // Like Telegram's Use an Emoji in the photo picker.
            Button(.chatEditUseEmoji) { showsEmojiAvatar = true }
            if editor.hasPhoto {
                Button(.chatEditDeletePhoto, role: .destructive) { showsRemovePhotoConfirmation = true }
            }
            TextField(
                String(localized: isChannel ? .chatEditChannelName : .chatEditGroupName),
                text: $editor.draft.title,
            )
            TextField(String(localized: .chatEditDescription), text: $editor.draft.description, axis: .vertical)
        }
    }

    private var discussionRow: some View {
        Button {
            showsDiscussion = true
        } label: {
            LabeledContent(
                isChannel ? .discussionTitle : .discussionLinkedChannel,
                value: editor.linkedChatLabel ?? String(localized: .discussionAdd),
            )
            .foregroundStyle(.primary)
        }
    }

    private var reactionsRow: some View {
        Button {
            showsReactions = true
        } label: {
            LabeledContent(.chatInfoReactions, value: reactionsSummary)
                .foregroundStyle(.primary)
        }
    }

    private var permissionsRow: some View {
        Button {
            showsPermissions = true
        } label: {
            let count = editor.draft.permissions.enabledCount(isForum: editor.draft.isForum)
            LabeledContent(.chatEditPermissions, value: "\(count.enabled)/\(count.total)")
                .foregroundStyle(.primary)
        }
    }

    /// A row that opens a list, with Telegram's count beside it, blank when there are none.
    private func countRow(_ title: LocalizedStringResource, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // An empty value left VoiceOver reading only "Button", so a zero count shows no value.
            Group {
                if count > 0 {
                    LabeledContent(title, value: count.formatted())
                } else {
                    Text(title)
                }
            }
            .foregroundStyle(.primary)
        }
    }

    private func refreshBoostLevel() {
        Task { await editor.refreshBoostLevel() }
    }

    /// Like Telegram: a channel below the needed boost level opens the boost screen instead.
    private func toggleAutoTranslate(_ value: Bool) {
        guard value != editor.draft.hasAutomaticTranslation else { return }
        if value, let level = editor.autoTranslateRequiredLevel {
            autoTranslate = false
            boostLevels = TelegramBoostLevels(
                chatId: editor.chatId,
                isOwner: true,
                reason: (.autoTranslate, level),
                service: service,
            )
        } else {
            editor.draft.hasAutomaticTranslation = value
            run(editor.applyAutoTranslate)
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
        guard let pickedPhotoItem else { return }
        // Like Telegram, a video becomes a video photo.
        if pickedPhotoItem.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            guard let movie = try? await pickedPhotoItem.loadTransferable(type: PickedMovie.self) else { return }
            defer { try? FileManager.default.removeItem(at: movie.url) }
            do {
                let video = try await TelegramAvatarVideo.prepare(movie.url)
                defer { try? FileManager.default.removeItem(at: video) }
                try await editor.applyVideo(video)
            } catch is CancellationError {
                // Another photo was picked, or the screen closed.
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
            return
        }
        guard let data = try? await pickedPhotoItem.loadTransferable(type: Data.self) else { return }
        await editor.applyPhoto(data)
    }

    private func run(_ apply: @escaping () async throws -> Void) {
        Task {
            do {
                try await apply()
            } catch is CancellationError {
                // Too many chats: the Limit Reached screen opens instead.
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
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
