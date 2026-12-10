// ChatInfoMemberPermissionToggles.swift

import SwiftUI

/// The member permission switches shared by the group's Permissions screen and a member's
/// Exception screen, with each media kind in a Send Media disclosure group.
struct ChatInfoMemberPermissionToggles: View {
    // MARK: Internal

    typealias Permission = WritableKeyPath<TelegramMemberPermissions, Bool>

    @Binding var permissions: TelegramMemberPermissions

    let isForum: Bool
    /// Whether a switch can be changed; a dimmed one keeps its value.
    let isEnabled: (Permission) -> Bool

    var body: some View {
        toggle(.chatPermissionsSendMessages, \.sendsMessages)
        mediaGroup
        toggle(.chatPermissionsAddMembers, \.addsMembers)
        toggle(.chatPermissionsPinMessages, \.pinsMessages)
        toggle(.chatPermissionsEditOwnTags, \.editsOwnTag)
        if isForum {
            toggle(.chatPermissionsCreateTopics, \.createsTopics)
        }
        toggle(.chatPermissionsChangeGroupInfo, \.changesInfo)
    }

    // MARK: Private

    @State private var showsMedia = false

    private var mediaGroup: some View {
        DisclosureGroup(isExpanded: $showsMedia) {
            Toggle(.chatPermissionsAllMedia, isOn: $permissions.sendsMedia)
                .disabled(!TelegramMemberPermissions.mediaPermissions.allSatisfy(isEnabled))
            toggle(.chatPermissionsSendPhotos, \.sendsPhotos)
            toggle(.chatPermissionsSendVideos, \.sendsVideos)
            toggle(.chatPermissionsSendStickersAndGIFs, \.sendsStickersAndGIFs)
            toggle(.chatPermissionsSendMusic, \.sendsMusic)
            toggle(.chatPermissionsSendFiles, \.sendsFiles)
            toggle(.chatPermissionsSendVoiceMessages, \.sendsVoiceNotes)
            toggle(.chatPermissionsSendVideoMessages, \.sendsVideoNotes)
            toggle(.chatPermissionsEmbedLinks, \.embedsLinks)
            toggle(.chatPermissionsSendPolls, \.sendsPolls)
            toggle(.chatPermissionsSendReactions, \.reacts)
        } label: {
            let count = permissions.mediaCount
            LabeledContent(.chatPermissionsSendMedia, value: "\(count.enabled)/\(count.total)")
        }
    }

    private func toggle(_ title: LocalizedStringResource, _ permission: Permission) -> some View {
        Toggle(title, isOn: $permissions[dynamicMember: permission])
            .disabled(!isEnabled(permission))
    }
}
