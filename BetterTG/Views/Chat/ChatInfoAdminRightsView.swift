// ChatInfoAdminRightsView.swift

import SwiftUI
import TDLibKit

// MARK: - ChatInfoAdminRightsView

/// Telegram's admin screen: promote someone, or change or dismiss an admin, with their rights
/// and, in groups, their member tag. Message and story rights sit in disclosure groups. The owner
/// of a group can change their own anonymity and tag here.
struct ChatInfoAdminRightsView: View {
    // MARK: Lifecycle

    /// `onShared` gets the toast for an invite link sent to someone who couldn't be added.
    init(
        chatId: Int64,
        member: TelegramChatInfoMember,
        service: any TelegramService,
        onShared: @escaping (String) -> Void = { _ in },
    ) {
        self.chatId = chatId
        self.member = member
        self.onShared = onShared
        _editor = State(initialValue: TelegramAdminEditor(chatId: chatId, memberId: member.id, service: service))
        self.service = service
    }

    // MARK: Internal

    var body: some View {
        Form { content }
            .disabled(editor.isSaving)
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if editor.isLoaded, editor.canEdit {
                    ToolbarItem(placement: .confirmationAction) {
                        if editor.isSaving {
                            ProgressView()
                        } else {
                            Button(editor.isNewAdmin ? .addAdminTitle : .adminSaveChanges) { save() }
                                .disabled(!editor.canSave)
                        }
                    }
                }
            }
            .task { await load() }
            // Like Telegram, without 2-Step Verification it offers to turn it on.
            .alert(Text(.ownershipTransferSecurityCheck), isPresented: $showsSecurityCheck) {
                if transferCheck == .passwordNeeded {
                    Button(.ownershipTransferEnableTwoStep) { showsTwoStepVerification = true }
                    Button(.commonCancel, role: .cancel) {}
                } else {
                    Button(.commonOK) {}
                }
            } message: {
                Text(transferCheck == .tooSoon
                    ? .ownershipTransferRequirementsComeBackLater
                    : .ownershipTransferRequirements)
            }
            .alert(
                Text(editor.isChannel ? .ownershipTransferChannelTitle : .ownershipTransferGroupTitle),
                isPresented: $showsTransferConfirmation,
            ) {
                Button(.ownershipTransferChangeOwner) { showsPasswordPrompt = true }
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(editor.isChannel
                    ? .ownershipTransferChannelDescription(editor.chatTitle, memberName)
                    : .ownershipTransferGroupDescription(editor.chatTitle, memberName))
            }
            .alert(Text(.ownershipTransferEnterPassword), isPresented: $showsPasswordPrompt) {
                SecureField(String(localized: .ownershipTransferPasswordPlaceholder), text: $password)
                Button(.ownershipTransferTransfer) { transfer() }
                Button(.commonCancel, role: .cancel) { password = "" }
            } message: {
                Text(.ownershipTransferEnterPasswordMessage)
            }
            // Telegram asks first, with only the action and Cancel.
            .alert(Text(.adminDismiss), isPresented: $showsDismissConfirmation) {
                Button(.adminDismiss, role: .destructive) { run(editor.dismiss) }
                Button(.commonCancel, role: .cancel) {}
            }
            .alert(Text(.approveNewMembers), isPresented: $showsGuardBotConfirmation) {
                Button(.commonCancel, role: .cancel) {}
                Button(.adminGuardBotEnable) { run(editor.save) }
            } message: {
                Text(.adminGuardBotEnableMessage(editor.shortName))
            }
            .alert(Text(.adminGuardBotReplaceTitle), isPresented: $showsGuardBotReplacement) {
                Button(.adminGuardBotReplaceKeep(editor.guardBotName ?? ""), role: .cancel) {}
                Button(.adminGuardBotReplaceUse(editor.shortName)) { run(editor.save) }
            } message: {
                Text(.adminGuardBotReplaceMessage(editor.guardBotName ?? "", editor.shortName))
            }
            // Telegram's errors, and why a right is locked, have no title.
            .alert(Text(verbatim: ""), isPresented: $showsMessage) {} message: {
                Text(message ?? "")
            }
            .opensUserProfile($profileUserId)
            // Like Telegram, the admin screen goes away with the invite link one.
            .sheet(item: $invitePeer, onDismiss: { dismiss() }) { peer in
                NavigationStack {
                    ChatInfoSendInviteLinkView(
                        peers: [peer],
                        link: inviteLink,
                        isChannel: editor.isChannel,
                        service: service,
                        onShared: onShared,
                    )
                }
            }
            .sheet(isPresented: $showsTwoStepVerification) {
                NavigationStack {
                    TelegramTwoStepVerificationView(service: service)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(.commonDone) { showsTwoStepVerification = false }
                            }
                        }
                }
            }
    }

    // MARK: Private

    private static let messageRights: [TelegramAdminRight] = [.postMessages, .editMessages, .deleteMessages]
    private static let storyRights: [TelegramAdminRight] = [.postStories, .editStories, .deleteStories]

    @Environment(\.dismiss) private var dismiss
    @State private var editor: TelegramAdminEditor
    @State private var loadFailed = false
    @State private var message: String?
    @State private var showsMessage = false
    @State private var profileUserId: Int64?
    @State private var invitePeer: ChatInfoInviteLinkPeer?
    @State private var inviteLink: String?
    @State private var showsMessageRights = false
    @State private var showsStoryRights = false
    @State private var showsDismissConfirmation = false
    @State private var showsSecurityCheck = false
    @State private var showsTransferConfirmation = false
    @State private var showsPasswordPrompt = false
    @State private var transferCheck = TelegramOwnershipTransferCheck.ready
    @State private var password = ""
    @State private var showsTwoStepVerification = false
    @State private var showsGuardBotConfirmation = false
    @State private var showsGuardBotReplacement = false

    private let chatId: Int64
    private let member: TelegramChatInfoMember
    private let service: any TelegramService
    private let onShared: (String) -> Void

    private var memberName: String { member.name }

    private var title: LocalizedStringResource {
        // Until it loads, go by the list this was opened from.
        let isOwner = editor.isLoaded ? editor.isOwner : member.standing == .creator
        let isAdmin =
            if editor.isLoaded {
                !editor.isNewAdmin
            } else if case .administrator = member.standing {
                true
            } else {
                false
            }
        return if isOwner {
            .adminOwnerTitle
        } else if isAdmin {
            .adminTitle
        } else {
            .addAdminTitle
        }
    }

    /// The shown rights in Telegram's order, with message and story rights gathered into groups.
    private var rows: [ChatInfoAdminRightsRow] {
        var rows = [ChatInfoAdminRightsRow]()
        for right in editor.shownRights {
            if Self.messageRights.contains(right) {
                if !rows.contains(where: \.isMessages) {
                    rows.append(.messages(editor.shownRights.filter(Self.messageRights.contains)))
                }
            } else if Self.storyRights.contains(right) {
                if !rows.contains(where: \.isStories) {
                    rows.append(.stories(editor.shownRights.filter(Self.storyRights.contains)))
                }
            } else {
                rows.append(.right(right))
            }
        }
        return rows
    }

    @ViewBuilder private var content: some View {
        if editor.isLoaded {
            if let user = editor.user {
                Section {
                    Button { profileUserId = user.id } label: {
                        ChatInfoMemberPickRow(member: TelegramChatInfoMember(user: user))
                    }
                    .buttonStyle(.plain)
                }
            }
            if !rows.isEmpty {
                rightsSection
            }
            if editor.canTransferOwnership {
                Section {
                    Button(editor.isChannel ? .ownershipTransferChannelButton : .ownershipTransferGroupButton) {
                        checkTransfer()
                    }
                }
            }
            if !editor.isChannel {
                Section {
                    TextField(
                        String(localized: editor.isOwner ? .adminOwnerTagPlaceholder : .adminMemberTagPlaceholder),
                        text: $editor.tag,
                    )
                    .disabled(!editor.canEditTag)
                    // Like Telegram, the field takes no emoji and at most 16 characters.
                    .onChange(of: editor.tag) { _, newValue in
                        let sanitized = telegramSanitizedMemberTag(newValue)
                        if sanitized != newValue {
                            editor.tag = sanitized
                        }
                    }
                } header: {
                    Text(.adminMemberTag)
                } footer: {
                    Text(.adminMemberTagFooter(memberName))
                }
            }
            if editor.canDismiss {
                Section {
                    Button(.adminDismiss, role: .destructive) { showsDismissConfirmation = true }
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

    private var rightsSection: some View {
        Section {
            ForEach(rows, id: \.self) { row in
                switch row {
                case .right(let right):
                    toggle(right)
                case .messages(let rights):
                    group(.adminRightsManageMessages, rights: rights, isExpanded: $showsMessageRights)
                case .stories(let rights):
                    group(.adminRightsManageStories, rights: rights, isExpanded: $showsStoryRights)
                }
            }
            if editor.canProcessJoinRequests {
                Toggle(.adminProcessJoinRequests, isOn: $editor.processesJoinRequests)
            }
        } header: {
            Text(.adminRightsHeader)
        } footer: {
            if editor.canProcessJoinRequests {
                Text(.adminProcessJoinRequestsFooter)
            } else if editor.canEdit, !editor.isOwner, editor.shownRights.contains(.addAdmins) {
                Text(editor.rights[.addAdmins] ? .adminAddAdminsOnFooter : .adminAddAdminsOffFooter)
            }
        }
    }

    private func group(
        _ title: LocalizedStringResource,
        rights: [TelegramAdminRight],
        isExpanded: Binding<Bool>,
    ) -> some View {
        DisclosureGroup(isExpanded: isExpanded) {
            // Telegram's switch for the whole group sits on its row; here it comes first inside.
            lockableToggle(title, isOn: allBinding(rights), reason: rights.lazy.compactMap(editor.lockedReason).first)
            ForEach(rights, id: \.self, content: toggle)
        } label: {
            let enabled = rights.count(where: { editor.rights[$0] })
            LabeledContent(title, value: "\(enabled)/\(rights.count)")
        }
    }

    private func toggle(_ right: TelegramAdminRight) -> some View {
        lockableToggle(title(for: right), isOn: $editor.rights[right], reason: editor.lockedReason(for: right))
    }

    /// Like Telegram, a locked switch keeps its value and says why when tapped.
    private func lockableToggle(
        _ title: LocalizedStringResource,
        isOn: Binding<Bool>,
        reason: LocalizedStringResource?,
    ) -> some View {
        let guarded = Binding {
            isOn.wrappedValue
        } set: { newValue in
            if let reason {
                show(String(localized: reason))
            } else {
                isOn.wrappedValue = newValue
            }
        }
        return Toggle(title, isOn: guarded)
            .foregroundStyle(reason == nil ? .primary : .secondary)
    }

    /// Turns every right of a group on or off together.
    private func allBinding(_ rights: [TelegramAdminRight]) -> Binding<Bool> {
        Binding {
            rights.allSatisfy { editor.rights[$0] }
        } set: { isOn in
            for right in rights {
                editor.rights[right] = isOn
            }
        }
    }

    private func show(_ text: String) {
        message = text
        showsMessage = true
    }

    private func title(for right: TelegramAdminRight) -> LocalizedStringResource {
        let isChannel = editor.isChannel
        return switch right {
        case .changeInfo: isChannel ? .adminRightChangeChannelInfo : .adminRightChangeGroupInfo
        case .postMessages: .adminRightPostMessages
        case .editMessages: .adminRightEditMessagesOfOthers
        case .deleteMessages: isChannel ? .adminRightDeleteMessagesOfOthers : .adminRightDeleteMessages
        case .banUsers: .adminRightBanUsers
        case .inviteUsers:
            if isChannel {
                .adminRightAddSubscribers
            } else {
                editor.membersCanAddMembers ? .adminRightInviteViaLink : .adminRightAddMembers
            }
        case .manageTags: .adminRightEditMemberTags
        case .pinMessages: .adminRightPinMessages
        case .manageTopics: .adminRightManageTopics
        case .postStories: .adminRightPostStories
        case .editStories: .adminRightEditStoriesOfOthers
        case .deleteStories: .adminRightDeleteStoriesOfOthers
        case .manageDirectMessages: .adminRightManageDirectMessages
        case .manageVideoChats: isChannel ? .adminRightManageLiveStreams : .adminRightManageVoiceChats
        case .remainAnonymous: .adminRightRemainAnonymous
        case .addAdmins: .adminRightAddNewAdmins
        }
    }

    private func load() async {
        // Coming back from the person's profile keeps the changes made so far.
        guard !editor.isLoaded else { return }
        do {
            try await editor.load()
        } catch {
            loadFailed = true
        }
    }

    /// Like Telegram: the Security Check when 2-Step Verification is off or too new, otherwise
    /// the confirmation and then the password.
    private func checkTransfer() {
        Task {
            do {
                transferCheck = try await telegramOwnershipTransferCheck(service: service)
                if transferCheck == .ready {
                    showsTransferConfirmation = true
                } else {
                    showsSecurityCheck = true
                }
            } catch {
                show(String(localized: .commonErrorTryLater))
            }
        }
    }

    private func transfer() {
        let password = password
        self.password = ""
        Task {
            do {
                try await editor.transferOwnership(password: password)
                dismiss()
            } catch where telegramOwnershipTransferIsWrongPassword(error) {
                // Like Telegram, a wrong password asks for it again.
                showsPasswordPrompt = true
            } catch {
                show(telegramOwnershipTransferErrorText(error, isChannel: editor.isChannel))
            }
        }
    }

    /// Like Telegram, asks before a bot starts approving new members or takes over from another.
    private func save() {
        if !editor.startsProcessingJoinRequests {
            run(editor.save)
        } else if editor.guardBotUserId == 0 {
            showsGuardBotConfirmation = true
        } else if editor.guardBotName != nil {
            showsGuardBotReplacement = true
        } else {
            show(String(localized: .commonErrorTryLater))
        }
    }

    private func offerInviteLink(_ failure: FailedToAddMember) async {
        guard let user = editor.user else {
            show(String(localized: .commonErrorTryLater))
            return
        }
        inviteLink = await telegramPrimaryInviteLink(chatId: chatId, service: service)
        invitePeer = ChatInfoInviteLinkPeer(user: user, failure: failure)
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
                dismiss()
            } catch let error as TelegramAdminPrivacyError {
                await offerInviteLink(error.failure)
            } catch {
                let shortName = editor.shortName
                show(telegramAdminErrorText(
                    error,
                    isChannel: editor.isChannel,
                    name: shortName.isEmpty ? memberName : shortName,
                ))
            }
        }
    }
}
