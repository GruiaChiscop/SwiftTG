// ChatInfoPermissionsView.swift

import SwiftUI

/// Telegram's Permissions screen for a group: what regular members may do, with each media kind
/// in a Send Media disclosure group, the slow mode delay, removed users and the exceptions. Like
/// Telegram, changes apply at once.
struct ChatInfoPermissionsView: View {
    // MARK: Lifecycle

    init(editor: TelegramCommunityEditor, service: any TelegramService) {
        self.editor = editor
        self.service = service
        _paidMessages = State(initialValue: TelegramGroupPaidMessages(chatId: editor.chatId, service: service))
        _exceptions = State(initialValue: TelegramGroupExceptions(service: service))
    }

    // MARK: Internal

    @Bindable var editor: TelegramCommunityEditor

    let service: any TelegramService

    var body: some View {
        Form {
            Section {
                ChatInfoMemberPermissionToggles(
                    permissions: $editor.draft.permissions,
                    isForum: editor.draft.isForum,
                    lockedReason: lockedReason,
                )
            } header: {
                Text(.chatPermissionsHeader)
            }
            // Telegram's order: Broadcast Group and Charge for Messages, slow mode, then the lists.
            if paidMessages.canConvertToBroadcast {
                ChatInfoBroadcastGroupSection(memberLimit: paidMessages.memberLimit) { showsBroadcastIntro = true }
            }
            if paidMessages.canCharge {
                ChatInfoChargeForMessagesSection(settings: paidMessages) { showError($0) }
            }
            if showsBoosters {
                boostersSection
            }
            slowModeSection
            // Removed users and exceptions only exist in supergroups.
            if editor.supergroupId != nil {
                Section {
                    Button { memberList = .banned } label: {
                        LabeledContent(
                            String(localized: .permissionsRemovedUsers),
                            value: exceptions.removedCount > 0 ? exceptions.removedCount.formatted() : "",
                        )
                        .foregroundStyle(.primary)
                        .contentShape(.rect)
                    }
                }
                exceptionsSection
            }
        }
        .task { await paidMessages.load() }
        .navigationDestination(isPresented: $showsBroadcastIntro) {
            ChatInfoBroadcastGroupIntroView(onConvert: convertToBroadcastGroup)
        }
        .task(id: exceptionsGeneration) {
            if let supergroupId = editor.supergroupId {
                await exceptions.load(supergroupId: supergroupId)
            }
        }
        .sheet(isPresented: $showsMemberPicker, onDismiss: openPickedMember) {
            ChatInfoMemberPickerView(
                chatId: editor.chatId,
                purpose: .addException,
                isChannel: false,
                service: service,
            ) { pickedMember = $0 }
        }
        .navigationDestination(item: $exceptionMember) { member in
            ChatInfoRestrictMemberView(
                chatId: editor.chatId,
                memberId: member.id,
                isRestricted: exceptions.exceptions.contains { $0.id == member.id },
                service: service,
            ) { addedToast = $0 }
        }
        // Coming back from an exception shows the list as it is now.
        .onChange(of: exceptionMember == nil) { _, isBack in
            guard isBack else { return }
            exceptionsGeneration &+= 1
            if let addedToast {
                toast = addedToast
                self.addedToast = nil
            }
        }
        .toast($toast)
        // Coming back from Removed Users shows how many there are now.
        .onChange(of: memberList == nil) { _, isBack in
            if isBack {
                exceptionsGeneration &+= 1
            }
        }
        .navigationDestination(item: $memberList) { filter in
            ChatInfoMembersView(chatId: editor.chatId, isChannel: false, filter: filter, service: service)
        }
        .onChange(of: editor.draft.permissions) { apply() }
        .onChange(of: editor.draft.slowModeDelay) { apply() }
        .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
        .navigationTitle(Text(.chatEditPermissions))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Private

    @State private var memberList: TelegramChatInfoMemberFilter?
    @State private var paidMessages: TelegramGroupPaidMessages
    @State private var toast: String?
    @State private var exceptions: TelegramGroupExceptions
    @State private var exceptionsGeneration = 0
    @State private var showsBroadcastIntro = false
    @State private var exceptionMember: TelegramChatInfoMember?
    @State private var showsMemberPicker = false
    @State private var pickedMember: TelegramChatInfoMember?
    /// The exception screen's toast, shown once that screen is gone.
    @State private var addedToast: String?
    @State private var errorMessage: String?
    @State private var showsError = false

    /// Like Telegram, only when messages or media are restricted or slow mode is on.
    private var showsBoosters: Bool {
        guard editor.supergroupId != nil, editor.canEditSlowMode else { return false }
        let permissions = editor.draft.permissions
        let mediaIsRestricted = TelegramMemberPermissions.mediaPermissions.contains { !permissions[keyPath: $0] }
        return !permissions.sendsMessages || mediaIsRestricted || editor.draft.slowModeDelay > 0
    }

    @ViewBuilder private var slowModeSection: some View {
        if editor.canEditSlowMode {
            Section {
                Picker(.chatInfoSlowMode, selection: $editor.draft.slowModeDelay) {
                    ForEach(TelegramCommunityEditor.slowModeDelays, id: \.self) { delay in
                        Text(delay == 0 ? String(localized: .chatInfoOff) : telegramSlowModeDescription(delay))
                            .tag(delay)
                    }
                }
                .pickerStyle(.navigationLink)
            } footer: {
                Text(.chatPermissionsSlowModeFooter)
            }
        }
    }

    private var boostersSection: some View {
        Section {
            Toggle(.permissionsDoNotRestrictBoosters, isOn: Binding {
                exceptions.unrestrictBoostCount > 0
            } set: { isOn in
                setBoostCount(isOn ? 1 : 0)
            })
            if exceptions.unrestrictBoostCount > 0 {
                Picker(selection: Binding {
                    exceptions.unrestrictBoostCount
                } set: { count in
                    setBoostCount(count)
                }) {
                    ForEach(TelegramGroupExceptions.boostCounts, id: \.self) { count in
                        Text(count.formatted()).tag(count)
                    }
                } label: {
                    Text(verbatim: "")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        } footer: {
            Text(exceptions.unrestrictBoostCount > 0
                ? .permissionsDoNotRestrictBoostersInfo
                : .permissionsDoNotRestrictBoostersEnableInfo)
        }
    }

    private var exceptionsSection: some View {
        Section {
            if editor.canRestrictMembers {
                Button(.addExceptionTitle) { showsMemberPicker = true }
            }
            ForEach(exceptions.exceptions) { exception in
                Button { exceptionMember = exception.member } label: {
                    ChatInfoMemberPickRow(member: exception.member, label: summary(of: exception))
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text(.permissionsExceptions)
        }
    }

    /// Nil when the member can do everything the others can, so the row shows no empty line.
    private func summary(of exception: TelegramGroupExceptions.Exception) -> String? {
        let summary = telegramExceptionSummary(
            exception.permissions,
            defaults: editor.draft.permissions,
            isForum: editor.draft.isForum,
        )
        return summary.isEmpty ? nil : summary
    }

    private func setBoostCount(_ count: Int) {
        Task {
            do {
                try await exceptions.setUnrestrictBoostCount(count)
            } catch {
                showError(String(localized: .commonErrorTryLater))
            }
        }
    }

    /// Like Telegram, the screen about broadcast groups closes first, then the result shows.
    private func convertToBroadcastGroup() {
        showsBroadcastIntro = false
        Task {
            do {
                try await paidMessages.convertToBroadcastGroup()
                toast = String(localized: .broadcastGroupConverted(paidMessages.memberLimit.formatted()))
            } catch {
                showError(telegramErrorDescription(error))
            }
        }
    }

    private func openPickedMember() {
        guard let pickedMember else { return }
        self.pickedMember = nil
        exceptionMember = pickedMember
    }

    private func showError(_ message: String) {
        errorMessage = message
        showsError = true
    }

    private func apply() {
        Task {
            do {
                try await editor.applyPermissions()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }

    /// Telegram's reasons, in its order: the user's own rights, then public or discussion groups.
    private func lockedReason(_ permission: ChatInfoMemberPermissionToggles.Permission) -> String? {
        switch permission {
        case \.addsMembers:
            editor.canInviteUsers ? nil : String(localized: .permissionLockedAddMembers)
        case \.editsOwnTag:
            editor.canManageTags ? nil : String(localized: .permissionLockedEditing)
        case \.createsTopics:
            editor.canManageTopics ? nil : String(localized: .permissionLockedEditing)
        case \.pinsMessages:
            adminPermissionLockedReason(hasRight: editor.canPinMessages)
        case \.changesInfo:
            adminPermissionLockedReason(hasRight: editor.canChangeInfo)
        default:
            nil
        }
    }

    private func adminPermissionLockedReason(hasRight: Bool) -> String? {
        if !hasRight {
            return String(localized: .permissionLockedEditing)
        }
        if editor.hasLinkedChat {
            return String(localized: .permissionLockedDiscussionGroup)
        }
        if editor.draft.isPublic {
            return String(localized: .permissionLockedPublicGroup)
        }
        return nil
    }
}
