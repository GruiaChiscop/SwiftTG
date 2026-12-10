// ChatInfoPermissionsView.swift

import SwiftUI

/// Telegram's Permissions screen for a group: what regular members may do, with each media kind
/// in a Send Media disclosure group, and the slow mode delay. Part of the Edit screen, so changes apply on
/// its Done.
struct ChatInfoPermissionsView: View {
    // MARK: Internal

    @Bindable var editor: TelegramCommunityEditor

    var body: some View {
        Form {
            Section {
                Toggle(.chatPermissionsSendMessages, isOn: $editor.draft.permissions.sendsMessages)
                mediaGroup
                Toggle(.chatPermissionsAddMembers, isOn: $editor.draft.permissions.addsMembers)
                    .disabled(!editor.canInviteUsers)
                Toggle(.chatPermissionsPinMessages, isOn: $editor.draft.permissions.pinsMessages)
                    .disabled(!editor.canPinMessages || editor.locksAdminPermissions)
                Toggle(.chatPermissionsEditOwnTags, isOn: $editor.draft.permissions.editsOwnTag)
                    .disabled(!editor.canManageTags)
                if editor.draft.isForum {
                    Toggle(.chatPermissionsCreateTopics, isOn: $editor.draft.permissions.createsTopics)
                        .disabled(!editor.canManageTopics)
                }
                Toggle(.chatPermissionsChangeGroupInfo, isOn: $editor.draft.permissions.changesInfo)
                    .disabled(!editor.canChangeInfo || editor.locksAdminPermissions)
            } header: {
                Text(.chatPermissionsHeader)
            } footer: {
                if editor.hasLinkedChat {
                    Text(.chatPermissionsLockedInDiscussionGroups)
                } else if editor.draft.isPublic {
                    Text(.chatPermissionsLockedInPublicGroups)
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
        .navigationTitle(Text(.chatEditPermissions))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Private

    @State private var showsMedia = false

    private var mediaGroup: some View {
        DisclosureGroup(isExpanded: $showsMedia) {
            Toggle(.chatPermissionsAllMedia, isOn: $editor.draft.permissions.sendsMedia)
            Toggle(.chatPermissionsSendPhotos, isOn: $editor.draft.permissions.sendsPhotos)
            Toggle(.chatPermissionsSendVideos, isOn: $editor.draft.permissions.sendsVideos)
            Toggle(.chatPermissionsSendStickersAndGIFs, isOn: $editor.draft.permissions.sendsStickersAndGIFs)
            Toggle(.chatPermissionsSendMusic, isOn: $editor.draft.permissions.sendsMusic)
            Toggle(.chatPermissionsSendFiles, isOn: $editor.draft.permissions.sendsFiles)
            Toggle(.chatPermissionsSendVoiceMessages, isOn: $editor.draft.permissions.sendsVoiceNotes)
            Toggle(.chatPermissionsSendVideoMessages, isOn: $editor.draft.permissions.sendsVideoNotes)
            Toggle(.chatPermissionsEmbedLinks, isOn: $editor.draft.permissions.embedsLinks)
            Toggle(.chatPermissionsSendPolls, isOn: $editor.draft.permissions.sendsPolls)
            Toggle(.chatPermissionsSendReactions, isOn: $editor.draft.permissions.reacts)
        } label: {
            let count = editor.draft.permissions.mediaCount
            LabeledContent(.chatPermissionsSendMedia, value: "\(count.enabled)/\(count.total)")
        }
    }
}
