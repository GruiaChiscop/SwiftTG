// ChatInfoEditTypeView.swift

import SwiftUI
import UIKit

/// Telegram's Group Type / Channel Type screen: public with a t.me link, or private with its
/// invite link, and whether members may save content. Part of the Edit draft, saved on Done.
struct ChatInfoEditTypeView: View {
    // MARK: Internal

    @Bindable var editor: TelegramCommunityEditor

    let isChannel: Bool

    var body: some View {
        Form {
            Section {
                Picker(isChannel ? .chatEditChannelType : .chatEditGroupType, selection: $editor.draft.isPublic) {
                    Text(.chatEditTypePublic).tag(true)
                    Text(.chatEditTypePrivate).tag(false)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text(isChannel ? .chatEditChannelType : .chatEditGroupType)
            } footer: {
                Text(typeFooter)
            }

            if editor.draft.isPublic {
                publicLinkSection
            } else if let inviteLink = editor.inviteLink {
                inviteLinkSection(inviteLink)
            }

            Section {
                Picker(.chatEditSavingContent, selection: $editor.draft.hasProtectedContent) {
                    Text(.chatEditAllowSaving).tag(false)
                    Text(.chatEditRestrictSaving).tag(true)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text(.chatEditSavingContent)
            } footer: {
                Text(savingFooter)
            }
        }
        .navigationTitle(Text(isChannel ? .chatEditChannelType : .chatEditGroupType))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(editor.draft.isPublic)|\(editor.draft.username)") {
            // Wait for typing to settle before asking Telegram about the link.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await editor.checkUsername()
        }
    }

    // MARK: Private

    private var typeFooter: LocalizedStringResource {
        switch (isChannel, editor.draft.isPublic) {
        case (true, true): .chatEditChannelPublicFooter
        case (true, false): .chatEditChannelPrivateFooter
        case (false, true): .chatEditGroupPublicFooter
        case (false, false): .chatEditGroupPrivateFooter
        }
    }

    private var savingFooter: LocalizedStringResource {
        switch (isChannel, editor.draft.hasProtectedContent) {
        case (true, false): .chatEditChannelSavingAllowedFooter
        case (true, true): .chatEditChannelSavingRestrictedFooter
        case (false, false): .chatEditGroupSavingAllowedFooter
        case (false, true): .chatEditGroupSavingRestrictedFooter
        }
    }

    private var linkFooter: LocalizedStringResource {
        switch editor.usernameCheck {
        case .checking: .chatEditLinkChecking
        case .available: .chatEditLinkAvailable(editor.draft.username.trimmingCharacters(in: .whitespacesAndNewlines))
        case .tooShort: .chatEditLinkTooShort
        case .invalid: .chatEditLinkInvalid
        case .taken: .chatEditLinkTaken
        case .tooManyPublic: .chatEditLinkTooManyPublic
        case nil: isChannel ? .chatEditChannelLinkFooter : .chatEditGroupLinkFooter
        }
    }

    private var publicLinkSection: some View {
        Section {
            HStack(spacing: 0) {
                Text(verbatim: "t.me/")
                    .foregroundStyle(.secondary)
                TextField(String(localized: .chatEditLinkPlaceholder), text: $editor.draft.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
            }
        } header: {
            Text(.chatEditPublicLink)
        } footer: {
            Text(linkFooter)
        }
    }

    private func inviteLinkSection(_ inviteLink: String) -> some View {
        Section {
            Text(inviteLink)
                .textSelection(.enabled)
            Button(.chatEditCopyLink) {
                UIPasteboard.general.string = inviteLink
            }
            if let url = URL(string: inviteLink) {
                ShareLink(item: url) {
                    Text(.chatEditShareLink)
                }
            }
        } header: {
            Text(.chatEditInviteLink)
        }
    }
}
