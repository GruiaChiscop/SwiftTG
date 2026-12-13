// ChatInfoPermissionsView.swift

import SwiftUI

/// Telegram's Permissions screen for a group: what regular members may do, with each media kind
/// in a Send Media disclosure group, and the slow mode delay. Like Telegram, changes apply at once.
struct ChatInfoPermissionsView: View {
    // MARK: Lifecycle

    init(editor: TelegramCommunityEditor, service: any TelegramService) {
        self.editor = editor
        self.service = service
        _paidMessages = State(initialValue: TelegramGroupPaidMessages(chatId: editor.chatId, service: service))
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
            } footer: {
                if editor.hasLinkedChat {
                    Text(.chatPermissionsLockedInDiscussionGroups)
                } else if editor.draft.isPublic {
                    Text(.chatPermissionsLockedInPublicGroups)
                }
            }
            // Telegram's order: Broadcast Group and Charge for Messages, slow mode, then the lists.
            if paidMessages.canConvertToBroadcast {
                ChatInfoBroadcastGroupSection(settings: paidMessages) {
                    toast = String(localized: .broadcastGroupConverted(paidMessages.memberLimit.formatted()))
                } onError: { showError($0) }
            }
            if paidMessages.canCharge {
                ChatInfoChargeForMessagesSection(settings: paidMessages) { showError($0) }
            }
            slowModeSection
            // Exceptions and removed users only exist in supergroups.
            if editor.supergroupId != nil {
                Section {
                    listButton(.permissionsExceptions, filter: .restricted)
                    listButton(.permissionsRemovedUsers, filter: .banned)
                }
            }
        }
        .task { await paidMessages.load() }
        .toast($toast)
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
    @State private var errorMessage: String?
    @State private var showsError = false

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

    private func showError(_ message: String) {
        errorMessage = message
        showsError = true
    }

    private func listButton(_ title: LocalizedStringResource, filter: TelegramChatInfoMemberFilter) -> some View {
        Button {
            memberList = filter
        } label: {
            Text(title)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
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
