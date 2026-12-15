// ChatInfoAdminRightsView.swift

import SwiftUI
import TDLibKit

// MARK: - ChatInfoAdminRightsView

/// Telegram's admin screen: promote a member, or change or dismiss an admin, with their rights
/// and, in groups, their member tag. Message and story rights sit in disclosure groups.
struct ChatInfoAdminRightsView: View {
    // MARK: Lifecycle

    init(chatId: Int64, member: TelegramChatInfoMember, service: any TelegramService) {
        _editor = State(initialValue: TelegramAdminEditor(chatId: chatId, memberId: member.id, service: service))
        self.service = service
        self.memberName = member.name
    }

    // MARK: Internal

    var body: some View {
        Form { content }
            .disabled(editor.isSaving)
            .navigationTitle(Text(editor.isNewAdmin ? .adminEditNewTitle : .adminEditTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if editor.isSaving {
                        ProgressView()
                    } else {
                        Button(.commonDone) { run(editor.save) }
                            .disabled(!editor.isLoaded || !editor.canSave)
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
            .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
                Text(errorMessage ?? "")
            }
            // Telegram's transfer errors have no title.
            .alert(Text(verbatim: ""), isPresented: $showsTransferError) {} message: {
                Text(transferErrorMessage ?? "")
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
    @State private var errorMessage: String?
    @State private var showsError = false
    @State private var showsMessageRights = false
    @State private var showsStoryRights = false
    @State private var showsDismissConfirmation = false
    @State private var showsSecurityCheck = false
    @State private var showsTransferConfirmation = false
    @State private var showsPasswordPrompt = false
    @State private var transferCheck = TelegramOwnershipTransferCheck.ready
    @State private var password = ""
    @State private var showsTwoStepVerification = false
    @State private var transferErrorMessage: String?
    @State private var showsTransferError = false

    private let memberName: String
    private let service: any TelegramService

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
            rightsSection
            if editor.canTransferOwnership {
                Section {
                    Button(editor.isChannel ? .ownershipTransferChannelButton : .ownershipTransferGroupButton) {
                        checkTransfer()
                    }
                }
            }
            if editor.canEditTag {
                Section {
                    TextField(String(localized: .adminMemberTagPlaceholder), text: $editor.tag)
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
        } header: {
            Text(.adminRightsHeader)
        } footer: {
            if editor.shownRights.contains(.addAdmins) {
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
            ForEach(rights, id: \.self, content: toggle)
        } label: {
            let enabled = rights.count(where: { editor.rights[$0] })
            LabeledContent(title, value: "\(enabled)/\(rights.count)")
        }
    }

    private func toggle(_ right: TelegramAdminRight) -> some View {
        Toggle(title(for: right), isOn: $editor.rights[right])
            .disabled(!editor.canEdit)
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
                errorMessage = telegramErrorDescription(error)
                showsError = true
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
                transferErrorMessage = telegramOwnershipTransferErrorText(error, isChannel: editor.isChannel)
                showsTransferError = true
            }
        }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
