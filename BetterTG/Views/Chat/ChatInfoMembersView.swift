// ChatInfoMembersView.swift

import SwiftUI
import TDLibKit

// MARK: - ChatInfoMembersView

struct ChatInfoMembersView: View {
    // MARK: Internal

    let chatId: Int64
    let isChannel: Bool
    let filter: TelegramChatInfoMemberFilter
    let service: any TelegramService
    /// Like Telegram's list from Edit: tapping someone in a group opens their admin rights or
    /// member settings instead of the chat.
    var opensMemberSettings = false

    var body: some View {
        List {
            if showsHideMembers {
                Section {
                    Toggle(.memberListHideMembers, isOn: $hidesMembers)
                        .disabled(isSavingHidesMembers)
                } footer: {
                    Text(hidesMembers ? .memberListMembersHiddenOn : .memberListMembersHiddenOff)
                }
            }

            if showsAntiSpam {
                Section {
                    Toggle(.adminListAntiSpam, isOn: $hasAntiSpam)
                        .disabled(isSavingAntiSpam)
                } footer: {
                    Text(.adminListAntiSpamFooter)
                }
            }

            if let addTitle, filter != .administrators {
                Section {
                    Button(addTitle, systemImage: "person.badge.plus") { startAdding() }
                    // Like Telegram, a chat without a public link offers its invite link here.
                    if filter == .members, actionRights.isSupergroup, !actionRights.hasPublicLink {
                        Button(.memberListInviteViaLink, systemImage: "link") { showsInviteViaLink = true }
                    }
                } footer: {
                    if let addFooter {
                        Text(addFooter)
                    }
                }
            }

            if members.isEmpty, isLoading {
                HStack {
                    Spacer()
                    ProgressView(loadingTitle)
                    Spacer()
                }
            } else if members.isEmpty, !query.isEmpty {
                ContentUnavailableView.search(text: query)
            } else if members.isEmpty, filter != .banned {
                ContentUnavailableView(
                    String(localized: emptyTitle),
                    systemImage: "person.2.slash",
                )
            }

            // Like Telegram, the user's contacts come first, under their own header.
            if showsContacts {
                Section {
                    ForEach(contacts, content: memberButton)
                } header: {
                    Text(isChannel ? .memberListChannelContacts : .memberListGroupContacts)
                }
                let others = members.filter { !contactIds.contains($0.id) }
                if !others.isEmpty {
                    Section {
                        ForEach(others, content: memberButton)
                    } header: {
                        Text(isChannel ? .memberListOtherSubscribers : .memberListOtherMembers)
                    }
                }
            } else if filter == .administrators, query.isEmpty {
                // Like Telegram, Add Admin heads the admin list, under its own header.
                Section {
                    if let addTitle {
                        Button(addTitle, systemImage: "person.badge.plus") { startAdding() }
                    }
                    ForEach(members, content: memberButton)
                } header: {
                    Text(isChannel ? .adminListChannelHeader : .adminListGroupHeader)
                } footer: {
                    if actionRights.canPromote {
                        Text(isChannel ? .adminListChannelFooter : .adminListGroupFooter)
                    }
                }
            } else if filter == .banned {
                // Like Telegram, the header only shows when someone was removed.
                if !members.isEmpty {
                    Section {
                        ForEach(members, content: memberButton)
                    } header: {
                        Text(.permissionsRemovedUsers)
                    }
                }
            } else {
                ForEach(members, content: memberButton)
            }

            if hasMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .onAppear { loadNextPage() }
            }

            if isChannel, filter == .administrators, query.isEmpty {
                ChatInfoChannelSignaturesSection(chatId: chatId, service: service)
            }
        }
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        // Like Telegram, a member list only offers search from 200 members.
        .searchable(
            text: $query,
            isEnabled: filter != .members || memberCount >= Self.searchThreshold,
            prompt: Text(.commonSearch),
        )
        .task(id: ReloadKey(query: query, generation: refreshGeneration)) {
            await reload(query: query)
        }
        .task {
            actionRights = await telegramMemberActionRights(chatId: chatId, service: service)
        }
        .navigationDestination(item: $adminMember) { member in
            ChatInfoAdminRightsView(chatId: chatId, member: member, service: service) { addedToast = $0 }
        }
        .navigationDestination(item: $settingsMember) { member in
            ChatInfoRestrictMemberView(chatId: chatId, memberSettingsFor: member, service: service)
        }
        .navigationDestination(item: $restrictedMember) { member in
            ChatInfoRestrictMemberView(chatId: chatId, member: member, service: service) { addedToast = $0 }
        }
        // Coming back from the admin or exception screen shows what changed.
        .onChange(of: adminMember == nil && restrictedMember == nil && settingsMember == nil) { _, isBack in
            if isBack {
                refreshGeneration &+= 1
                showAddResult()
            }
        }
        .sheet(item: $taggedMember) { member in
            ChatInfoMemberTagView(
                chatId: chatId,
                member: member,
                isCurrentUser: isCurrentUser(member),
                service: service,
            ) { savedToast in
                toast = savedToast
                refreshGeneration &+= 1
            }
        }
        .sheet(isPresented: $showsAddMembers, onDismiss: showAddResult) {
            ChatInfoAddMembersView(
                chatId: chatId,
                isChannel: isChannel,
                isSupergroup: actionRights.isSupergroup,
                service: service,
                onAdded: { refreshGeneration &+= 1 },
                onShared: { addedToast = $0 },
                onFailure: { addFailure = $0 },
            )
        }
        .sheet(isPresented: $showsMemberPicker, onDismiss: openPickedMember) {
            ChatInfoMemberPickerView(
                chatId: chatId,
                purpose: filter == .administrators ? .addAdmin : .addException,
                isChannel: isChannel,
                service: service,
            ) { pickedMember = $0 }
        }
        .sheet(isPresented: $showsInviteViaLink) {
            ChatInfoInviteViaLinkView(chatId: chatId, isChannel: isChannel, service: service)
        }
        .onChange(of: actionRights) {
            hidesMembers = actionRights.hasHiddenMembers
            hasAntiSpam = actionRights.hasAntiSpam
        }
        .onChange(of: hasAntiSpam) { _, isOn in setAntiSpam(isOn) }
        .onChange(of: hidesMembers) { _, isOn in setHidesMembers(isOn) }
        .toast($toast)
        // Like Telegram, a failure says so without a title.
        .alert(Text(verbatim: ""), isPresented: $showsActionError) {} message: {
            Text(actionErrorMessage ?? "")
        }
        // Telegram's choices for someone removed, as an alert since action sheets aren't used.
        .alert(
            Text(removedMember?.name ?? ""),
            isPresented: $showsRemovedActions,
            presenting: removedMember,
        ) { member in
            if case .messageSenderUser(let user) = member.id {
                Button(.removedUsersViewUserInfo) { profileUserId = user.userId }
            } else {
                Button(.removedUsersViewChannel) { openMember(member.id) }
            }
            if !isChannel, actionRights.canAddMembers {
                Button(.removedUsersAddToGroup) { addToGroup(member) }
            }
            if actionRights.canRestrict {
                Button(.removedUsersDelete, role: .destructive) { unban(member) }
            }
            Button(.commonCancel, role: .cancel) {}
        }
        .opensUserProfile($profileUserId)
        // Telegram offers to make a bot an admin, since that's the only way to add one.
        .alert(Text(verbatim: ""), isPresented: $showsBotAlert, presenting: botToPromote) { bot in
            Button(.commonCancel, role: .cancel) {}
            Button(.addMemberMakeAdmin) { adminMember = bot }
        } message: { _ in
            Text(.addMemberErrorBotAdmin)
        }
        // Declared here (not on the ancestor ChatInfoView) so it stacks directly on top of this
        // screen - a `.navigationDestination` registered on an ancestor view inserts its pushed
        // content at the ancestor's position, not on top of whatever's currently the deepest
        // active push, which sent the back button to the wrong screen.
        .navigationDestination(item: $pushedChat) { customChat in
            ChatView(customChat: customChat)
        }
        .alert(Text(.chatInfoCantOpenChat), isPresented: errorIsPresented) {
            Button(.commonOK) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    private static let searchThreshold = 200

    @State private var errorMessage: String?
    /// The whole list's size, which a search doesn't change.
    @State private var memberCount = 0
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var loadGeneration: UInt64 = 0
    @State private var members = [TelegramChatInfoMember]()
    @State private var nextOffset = 0
    @State private var pushedChat: CustomChat?
    @State private var query = ""
    @State private var totalCount = 0
    @State private var actionRights = TelegramMemberActionRights()
    @State private var adminMember: TelegramChatInfoMember?
    @State private var restrictedMember: TelegramChatInfoMember?
    @State private var settingsMember: TelegramChatInfoMember?
    @State private var actionErrorMessage: String?
    @State private var showsActionError = false
    @State private var refreshGeneration = 0
    @State private var taggedMember: TelegramChatInfoMember?
    @State private var showsAddMembers = false
    @State private var showsMemberPicker = false
    @State private var pickedMember: TelegramChatInfoMember?
    @State private var showsInviteViaLink = false
    @State private var contacts = [TelegramChatInfoMember]()
    @State private var hidesMembers = false
    @State private var isSavingHidesMembers = false
    @State private var hasAntiSpam = false
    @State private var isSavingAntiSpam = false
    @State private var toast: String?
    /// What adding people ended with, shown once the Add Members sheet is gone.
    @State private var addedToast: String?
    @State private var addFailure: TelegramAddMemberFailure?
    @State private var botToPromote: TelegramChatInfoMember?
    @State private var showsBotAlert = false
    @State private var removedMember: TelegramChatInfoMember?
    @State private var showsRemovedActions = false
    @State private var profileUserId: Int64?

    private var contactIds: Set<MessageSender> { Set(contacts.map(\.id)) }

    private var showsContacts: Bool {
        filter == .members && query.isEmpty && !contacts.isEmpty
    }

    /// Telegram's Hide Members, for a group's member list.
    private var showsAntiSpam: Bool {
        filter == .administrators && query.isEmpty && !isChannel && actionRights.canToggleAntiSpam
    }

    private var showsHideMembers: Bool {
        filter == .members && query.isEmpty && actionRights.supergroupId != nil
    }

    /// Telegram's note that only admins see a channel's or broadcast group's list.
    private var addFooter: LocalizedStringResource? {
        if filter == .banned {
            return isChannel ? .removedUsersChannelFooter : .removedUsersGroupFooter
        }
        guard filter == .members else { return nil }
        if isChannel {
            return .memberListChannelAddFooter
        }
        return actionRights.isBroadcastGroup ? .memberListGroupAddFooter : nil
    }

    /// The add row Telegram shows above each list, when the current user may use it.
    private var addTitle: LocalizedStringResource? {
        switch filter {
        case .members:
            actionRights.canAddMembers ? (isChannel ? .addMembersChannelTitle : .addMembersGroupTitle) : nil
        case .administrators:
            actionRights.isSupergroup && actionRights.canPromote ? .addAdminTitle : nil
        case .restricted:
            actionRights.isSupergroup && !isChannel && actionRights.canRestrict ? .addExceptionTitle : nil
        case .banned:
            actionRights.isSupergroup && actionRights.canRestrict ? .removedUsersRemoveUser : nil
        }
    }

    private var errorIsPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    errorMessage = nil
                }
            },
        )
    }

    private var displayTitle: String {
        switch filter {
        case .members: String(localized: isChannel ? .chatInfoSubscribers : .chatInfoMembers)
        case .administrators: String(localized: isChannel ? .adminListChannelTitle : .adminListGroupTitle)
        case .restricted: String(localized: .chatInfoRestricted)
        case .banned: String(localized: .permissionsRemovedUsers)
        }
    }

    private var loadingTitle: LocalizedStringResource {
        switch filter {
        case .members: isChannel ? .chatInfoLoadingSubscribers : .chatInfoLoadingMembers
        case .administrators: .chatInfoLoadingAdministrators
        case .restricted: .chatInfoLoadingRestricted
        case .banned: .chatInfoLoadingBanned
        }
    }

    private var emptyTitle: LocalizedStringResource {
        switch filter {
        case .members: isChannel ? .chatInfoNoSubscribers : .chatInfoNoMembers
        case .administrators: .chatInfoNoAdministrators
        case .restricted: .chatInfoNoRestricted
        case .banned: .chatInfoNoBanned
        }
    }

    private func memberButton(_ member: TelegramChatInfoMember) -> some View {
        Group {
            if opens(member) {
                Button {
                    open(member)
                } label: {
                    memberRow(member)
                }
                .buttonStyle(.plain)
            } else {
                memberRow(member)
            }
        }
        // Swipe actions showed up twice in VoiceOver's Actions rotor on these button rows,
        // so the actions are listed once here, and in a context menu for touch. SwiftUI
        // presents accessibility actions in reverse declaration order, so declare them
        // from last to first.
        .accessibilityActions {
            ForEach(actions(for: member).reversed(), id: \.self) { action in
                actionButton(action, member: member)
            }
        }
        .contextMenu {
            ForEach(actions(for: member), id: \.self) { action in
                actionButton(action, member: member)
            }
        }
    }

    private func memberRow(_ member: TelegramChatInfoMember) -> some View {
        HStack(spacing: 12) {
            ProfileImageView(
                photo: member.photo,
                minithumbnail: member.minithumbnail,
                title: member.name,
                userId: member.placeholderId,
                fontSize: 18,
            )
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(member.name)
                let details = [member.role, member.promotedBy ?? member.presence].compactMap(\.self)
                if !details.isEmpty {
                    Text(details.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(.rect)
    }

    @ViewBuilder
    private func actionButton(_ action: TelegramMemberAction, member: TelegramChatInfoMember) -> some View {
        switch action {
        case .sendMessage:
            Button(.memberActionSendMessage) { openMember(member.id) }
        case .editTag:
            Button(tagActionTitle(for: member)) { taggedMember = member }
        case .promote:
            Button(.memberActionPromote) { adminMember = member }
        case .editAdminRights:
            Button(.memberActionEditAdminRights) { adminMember = member }
        case .restrict:
            Button(.memberActionRestrict) { restrictedMember = member }
        case .remove:
            // Telegram removes straight away from the list.
            Button(.memberActionRemove, role: .destructive) {
                perform { try await telegramRemoveMember(chatId: chatId, memberId: member.id, service: service) }
            }
        case .addToGroup:
            Button(.memberActionAddToGroup) { addToGroup(member) }
        case .unban:
            Button(filter == .banned ? .removedUsersDelete : .memberActionUnban) { unban(member) }
        case .dismissAdmin:
            Button(.adminListDismiss, role: .destructive) {
                perform { try await telegramDismissAdmin(chatId: chatId, memberId: member.id, service: service) }
            }
        }
    }

    /// Telegram's admin list offers only Dismiss, on the admins you may edit; the other lists
    /// offer the member actions.
    private func actions(for member: TelegramChatInfoMember) -> [TelegramMemberAction] {
        // Telegram's Removed Users offers only Delete; tapping offers the rest.
        if filter == .banned {
            return actionRights.canRestrict ? [.unban] : []
        }
        guard filter == .administrators else { return actionRights.actions(for: member) }
        return member.standing == .administrator(canBeEdited: true) && !isCurrentUser(member) ? [.dismissAdmin] : []
    }

    /// In Telegram's admin list, the owner's row opens only for the owner of a group.
    private func opens(_ member: TelegramChatInfoMember) -> Bool {
        guard filter == .administrators, actionRights.isSupergroup, member.standing == .creator else { return true }
        return !isChannel && actionRights.isCreator
    }

    private func setAntiSpam(_ isOn: Bool) {
        guard isOn != actionRights.hasAntiSpam, let supergroupId = actionRights.supergroupId else { return }
        isSavingAntiSpam = true
        Task {
            defer { isSavingAntiSpam = false }
            do {
                _ = try await service.toggleSupergroupHasAggressiveAntiSpamEnabled(
                    hasAggressiveAntiSpamEnabled: isOn,
                    supergroupId: supergroupId,
                )
                actionRights.hasAntiSpam = isOn
            } catch {
                hasAntiSpam = actionRights.hasAntiSpam
                actionErrorMessage = actionErrorText(error)
                showsActionError = true
            }
        }
    }

    /// Like Telegram: a group too small, or a user without the right, gets a tip instead.
    private func setHidesMembers(_ isOn: Bool) {
        guard isOn != actionRights.hasHiddenMembers, let supergroupId = actionRights.supergroupId else { return }
        let tip: String? =
            if !actionRights.canHideMembers, isOn || !actionRights.canRestrict {
                String(localized: .memberListHideMembersTooFew(actionRights.hiddenMembersMinimum))
            } else if !actionRights.canRestrict {
                String(localized: .memberListHideMembersNotAllowed)
            } else {
                nil
            }
        if let tip {
            hidesMembers = actionRights.hasHiddenMembers
            toast = tip
            return
        }
        // A second change waits until this one is saved, so the switch matches the server.
        isSavingHidesMembers = true
        Task {
            defer { isSavingHidesMembers = false }
            do {
                _ = try await service.toggleSupergroupHasHiddenMembers(
                    hasHiddenMembers: isOn,
                    supergroupId: supergroupId,
                )
                actionRights.hasHiddenMembers = isOn
            } catch {
                hidesMembers = actionRights.hasHiddenMembers
                actionErrorMessage = actionErrorText(error)
                showsActionError = true
            }
        }
    }

    /// Like Telegram: lifts the ban, then adds them back; if adding fails, they stay unbanned.
    private func addToGroup(_ member: TelegramChatInfoMember) {
        guard case .messageSenderUser(let user) = member.id else { return }
        perform {
            try await telegramUnbanMember(chatId: chatId, memberId: member.id, service: service)
            _ = try? await telegramAddMembers(
                [user.userId],
                chatId: chatId,
                isSupergroup: actionRights.isSupergroup,
                service: service,
            )
        }
    }

    private func unban(_ member: TelegramChatInfoMember) {
        perform { try await telegramUnbanMember(chatId: chatId, memberId: member.id, service: service) }
    }

    private func startAdding() {
        if filter == .members {
            showsAddMembers = true
        } else {
            showsMemberPicker = true
        }
    }

    /// Opens the admin or exception screen for the member picked in the sheet, once it's gone.
    private func openPickedMember() {
        guard let pickedMember else { return }
        self.pickedMember = nil
        if filter == .administrators {
            adminMember = pickedMember
        } else if filter == .banned {
            // Like Telegram, Remove User removes them straight away.
            perform { try await telegramRemoveMember(chatId: chatId, memberId: pickedMember.id, service: service) }
        } else {
            restrictedMember = pickedMember
        }
    }

    private func tagActionTitle(for member: TelegramChatInfoMember) -> LocalizedStringResource {
        if case .administrator = member.standing {
            .memberActionEditAdminTag
        } else if member.tag.isEmpty {
            .memberActionAddTag
        } else {
            .memberActionEditTag
        }
    }

    private func isCurrentUser(_ member: TelegramChatInfoMember) -> Bool {
        guard case .messageSenderUser(let user) = member.id else { return false }
        return user.userId == actionRights.currentUserId
    }

    private func showAddResult() {
        if let addedToast {
            toast = addedToast
            self.addedToast = nil
        }
        guard let addFailure else { return }
        self.addFailure = nil
        switch addFailure {
        case .message(let message):
            actionErrorMessage = message
            showsActionError = true
        case .botNeedsAdmin(let bot) where actionRights.canPromote:
            botToPromote = bot
            showsBotAlert = true
        case .botNeedsAdmin:
            actionErrorMessage = String(localized: .addMemberErrorBotAdmin)
            showsActionError = true
        }
    }

    /// Telegram's generic error.
    private func actionErrorText(_: any Swift.Error) -> String {
        String(localized: .commonErrorTryLater)
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
                refreshGeneration &+= 1
            } catch {
                actionErrorMessage = actionErrorText(error)
                showsActionError = true
            }
        }
    }

    /// Like Telegram: from Edit, a group's admin opens their admin rights and anyone else their
    /// member settings. Otherwise, and in channels, it opens the chat.
    private func open(_ member: TelegramChatInfoMember) {
        // Telegram's Removed Users asks what to do with them.
        if filter == .banned {
            removedMember = member
            showsRemovedActions = true
            return
        }
        // Telegram's admin list opens everyone's admin rights, read-only where you can't edit them.
        if filter == .administrators, actionRights.isSupergroup, case .messageSenderUser = member.id {
            adminMember = member
            return
        }
        guard opensMemberSettings, !isChannel, actionRights.isSupergroup,
              case .messageSenderUser = member.id
        else {
            openMember(member.id)
            return
        }
        switch member.standing {
        case .administrator, .creator: adminMember = member
        case .member, .restricted: settingsMember = member
        case .banned, .left: openMember(member.id)
        }
    }

    private func openMember(_ sender: MessageSender) {
        Task {
            let customChat: CustomChat? =
                switch sender {
                case .messageSenderUser(let value):
                    await RootVM.shared.getPrivateCustomChat(userId: value.userId)
                case .messageSenderChat(let value):
                    await RootVM.shared.getCustomChat(from: value.chatId)
                }
            guard let customChat else {
                errorMessage = String(localized: .chatPrivateOrUnavailable)
                return
            }
            pushedChat = customChat
        }
    }

    private func loadNextPage() {
        guard !isLoading, hasMore else { return }
        Task { await loadPage() }
    }

    private func reload(query requestedQuery: String) async {
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        let loader = TelegramChatInfoLoader(service: service)
        let page = await loader.loadMembers(
            chatId: chatId,
            filter: filter,
            query: requestedQuery,
            offset: 0,
        )
        // Like Telegram, the user's contacts are listed first.
        let loadedContacts = filter == .members && requestedQuery.isEmpty
            ? await loader.loadContactMembers(chatId: chatId)
            : contacts
        guard !Task.isCancelled, generation == loadGeneration, requestedQuery == query else { return }
        members = page?.members ?? []
        contacts = loadedContacts
        totalCount = page?.totalCount ?? 0
        if requestedQuery.isEmpty {
            memberCount = totalCount
        }
        hasMore = page?.hasMore ?? false
        nextOffset = page?.nextOffset ?? 0
        isLoading = false
    }

    private func loadPage() async {
        guard !isLoading else { return }
        let generation = loadGeneration
        let requestedQuery = query
        isLoading = true
        let page = await TelegramChatInfoLoader(service: service).loadMembers(
            chatId: chatId,
            filter: filter,
            query: requestedQuery,
            offset: nextOffset,
        )
        guard !Task.isCancelled, generation == loadGeneration, requestedQuery == query else { return }
        if let page {
            let knownIds = Set(members.map(\.id))
            members.append(contentsOf: page.members.filter { !knownIds.contains($0.id) })
            totalCount = page.totalCount
            hasMore = page.hasMore
            nextOffset = page.nextOffset
        } else {
            hasMore = false
        }
        isLoading = false
    }
}

// MARK: - ReloadKey

private struct ReloadKey: Equatable {
    let query: String
    let generation: Int
}
