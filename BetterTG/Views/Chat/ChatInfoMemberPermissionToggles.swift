// ChatInfoMemberPermissionToggles.swift

import SwiftUI

/// The member permission switches shared by the group's Permissions screen and a member's
/// Exception screen, with each media kind in a Send Media disclosure group. Like Telegram, a
/// locked switch keeps its value and says why when tapped.
struct ChatInfoMemberPermissionToggles: View {
    // MARK: Internal

    typealias Permission = WritableKeyPath<TelegramMemberPermissions, Bool>

    @Binding var permissions: TelegramMemberPermissions

    let isForum: Bool
    /// Why a switch can't be changed, or nil when it can.
    let lockedReason: (Permission) -> String?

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
            .alert(Text(verbatim: ""), isPresented: $showsLockedReason) {} message: {
                Text(lockedMessage ?? "")
            }
    }

    // MARK: Private

    @State private var showsMedia = false
    @State private var lockedMessage: String?
    @State private var showsLockedReason = false

    private var unlockedMedia: [Permission] {
        TelegramMemberPermissions.mediaPermissions.filter { lockedReason($0) == nil }
    }

    /// The switch for every media kind that can be changed; locked when none can.
    private var allMedia: Binding<Bool> {
        let unlocked = unlockedMedia
        guard !unlocked.isEmpty else {
            return guarded(\.sendsMedia, reason: TelegramMemberPermissions.mediaPermissions.first.flatMap(lockedReason))
        }
        return Binding {
            unlocked.allSatisfy { permissions[keyPath: $0] }
        } set: { isOn in
            var changed = permissions
            for permission in unlocked {
                changed[keyPath: permission] = isOn
            }
            permissions = changed
        }
    }

    private var mediaGroup: some View {
        DisclosureGroup(isExpanded: $showsMedia) {
            Toggle(.chatPermissionsAllMedia, isOn: allMedia)
                .foregroundStyle(unlockedMedia.isEmpty ? .secondary : .primary)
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
        Toggle(title, isOn: guarded(permission, reason: lockedReason(permission)))
            .foregroundStyle(lockedReason(permission) == nil ? .primary : .secondary)
    }

    /// The switch's value; for a locked one, changing it explains why instead.
    private func guarded(_ permission: Permission, reason: String?) -> Binding<Bool> {
        guard let reason else { return $permissions[dynamicMember: permission] }
        return Binding {
            permissions[keyPath: permission]
        } set: { _ in
            lockedMessage = reason
            showsLockedReason = true
        }
    }
}
