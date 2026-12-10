// ChatInfoPermissionsView.swift

import SwiftUI

/// Telegram's Permissions screen for a group: what regular members may do, with each media kind
/// in a Send Media disclosure group, and the slow mode delay. Part of the Edit screen, so changes apply on
/// its Done.
struct ChatInfoPermissionsView: View {
    // MARK: Internal

    @Bindable var editor: TelegramCommunityEditor

    let service: any TelegramService

    var body: some View {
        Form {
            Section {
                ChatInfoMemberPermissionToggles(
                    permissions: $editor.draft.permissions,
                    isForum: editor.draft.isForum,
                    isEnabled: canChange,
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
            // Exceptions and removed users only exist in supergroups.
            if editor.supergroupId != nil {
                Section {
                    listButton(.permissionsExceptions, filter: .restricted)
                    listButton(.permissionsRemovedUsers, filter: .banned)
                }
            }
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
        .navigationDestination(item: $memberList) { filter in
            ChatInfoMembersView(chatId: editor.chatId, isChannel: false, filter: filter, service: service)
        }
        .navigationTitle(Text(.chatEditPermissions))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Private

    @State private var memberList: TelegramChatInfoMemberFilter?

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

    private func canChange(_ permission: ChatInfoMemberPermissionToggles.Permission) -> Bool {
        switch permission {
        case \.addsMembers: editor.canInviteUsers
        case \.pinsMessages: editor.canPinMessages && !editor.locksAdminPermissions
        case \.editsOwnTag: editor.canManageTags
        case \.createsTopics: editor.canManageTopics
        case \.changesInfo: editor.canChangeInfo && !editor.locksAdminPermissions
        default: true
        }
    }
}
