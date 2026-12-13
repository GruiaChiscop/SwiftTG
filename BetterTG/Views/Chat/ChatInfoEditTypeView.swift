// ChatInfoEditTypeView.swift

import SwiftUI
import TDLibKit
import UIKit

/// Telegram's Group Type / Channel Type screen: public with a t.me link, or private with its
/// invite link, and whether members may save content. Like Telegram, its Done applies them and
/// going back drops them.
struct ChatInfoEditTypeView: View {
    // MARK: Internal

    @Bindable var editor: TelegramCommunityEditor

    let isChannel: Bool
    let service: any TelegramService

    var body: some View {
        Form {
            // Like Telegram, a location-based group is always public, so it only sets its link.
            if editor.location == nil {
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
            }

            if editor.draft.isPublic {
                publicLinkSection
                if editor.showsLinksOrder {
                    linksOrderSection
                }
            } else if let inviteLink = editor.inviteLink {
                inviteLinkSection(inviteLink)
            }

            if editor.canEditJoinToSend {
                Section {
                    Picker(.joinToSendTitle, selection: $editor.draft.joinToSendMessages) {
                        Text(.joinToSendEveryone).tag(false)
                        Text(.joinToSendOnlyMembers).tag(true)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text(.joinToSendTitle)
                }
            }

            if editor.canEditJoinByRequest {
                Section {
                    Toggle(isChannel ? .approveNewSubscribers : .approveNewMembers, isOn: $editor.draft.joinByRequest)
                } footer: {
                    Text(approveFooter)
                        .environment(\.openURL, OpenURLAction { _ in
                            showsGuardBot = true
                            return .handled
                        })
                }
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
        .disabled(editor.isSaving)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if editor.isSaving {
                    ProgressView()
                } else {
                    Button(.commonDone, action: done)
                        .disabled(!editor.canApplyType)
                }
            }
        }
        .onDisappear {
            // Going back drops the changes; opening the guard bot's rights doesn't.
            if !didApply, !showsGuardBot {
                isLeaving = true
                editor.discardType()
            }
        }
        .onAppear { isLeaving = false }
        // Telegram's one-time warning before the first public link.
        .alert(Text(verbatim: ""), isPresented: $showsPublicLinkWarning) {
            Button(.commonCancel, role: .cancel) {}
            Button(.commonOK) {
                hasSeenPublicLinkWarning = true
                apply()
            }
        } message: {
            Text(isChannel ? .chatEditPublicChannelLinkWarning : .chatEditPublicGroupLinkWarning)
        }
        // Like Telegram, too many public links opens the list to revoke one instead.
        .onChange(of: editor.draft.isPublic) { _, isPublic in
            guard isPublic, !didApply, !isLeaving else { return }
            Task {
                guard await !editor.canGoPublic() else { return }
                editor.draft.isPublic = false
                publicLinksLimit = TelegramPublicLinksLimit(service: service)
            }
        }
        .sheet(item: $publicLinksLimit) { store in
            ChatInfoPublicLinksLimitView(store: store)
        }
        // Like Telegram, turning Approve New Members on or off asks about the existing links.
        .onChange(of: editor.draft.joinByRequest) { _, isOn in
            editor.appliesJoinRequestToInviteLinks = false
            if !didApply, !isLeaving, editor.inviteLinkCount > 0 {
                applyToLinksIsOn = isOn
                showsApplyToLinks = true
            }
        }
        .alert(Text(.approveApplyToLinksTitle), isPresented: $showsApplyToLinks) {
            Button(.commonNo, role: .cancel) {}
            Button(.commonYes) { editor.appliesJoinRequestToInviteLinks = true }
        } message: {
            Text(applyToLinksText)
        }
        .alert(Text(linkAlertTitle), isPresented: $showsLinkAlert, presenting: pendingLink) { link in
            Button(.commonCancel, role: .cancel) {}
            Button(link.isActive ? .publicLinkHide : .publicLinkShow) {
                setPublicLink(link, isActive: !link.isActive)
            }
        } message: { link in
            Text(linkAlertMessage(link))
        }
        .alert(Text(verbatim: ""), isPresented: $showsLinkError) {
            Button(.commonOK) {}
        } message: {
            Text(linkErrorMessage ?? "")
        }
        .navigationDestination(isPresented: $showsGuardBot) {
            if let guardBot = editor.guardBot {
                ChatInfoAdminRightsView(chatId: editor.chatId, member: guardBot, service: service)
            }
        }
        .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
        .navigationTitle(Text(title))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(editor.draft.isPublic)|\(editor.draft.username)") {
            // Wait for typing to settle before asking Telegram about the link.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await editor.checkUsername()
        }
    }

    // MARK: Private

    @AppStorage("hasSeenPublicLinkWarning") private var hasSeenPublicLinkWarning = false
    @Environment(\.dismiss) private var dismiss
    @State private var showsPublicLinkWarning = false
    @State private var didApply = false
    @State private var errorMessage: String?
    @State private var showsError = false
    @State private var showsApplyToLinks = false
    @State private var applyToLinksIsOn = false
    @State private var showsGuardBot = false
    @State private var isLeaving = false
    @State private var pendingLink: TelegramPublicLink?
    @State private var publicLinksLimit: TelegramPublicLinksLimit?
    @State private var showsLinkAlert = false
    @State private var linkErrorMessage: String?
    @State private var showsLinkError = false

    private var linkAlertTitle: LocalizedStringResource {
        pendingLink?.isActive == true ? .publicLinkDeactivateTitle : .publicLinkActivateTitle
    }

    /// Telegram's explanation, naming the guard bot as a link to its admin rights.
    private var approveFooter: AttributedString {
        let info = String(localized: isChannel ? .approveNewSubscribersInfo : .approveNewMembersInfo)
        guard let username = editor.guardBotUsername else { return AttributedString(info) }
        let managedBy = String(localized: .approveManagedBy("[@\(username)](bettertg-guardbot:)"))
        return (try? AttributedString(markdown: "\(info) \(managedBy)")) ?? AttributedString(info)
    }

    private var applyToLinksText: String {
        let links = String(localized: .approveExistingLinks(editor.inviteLinkCount))
        return switch (isChannel, applyToLinksIsOn) {
        case (false, true): String(localized: .approveApplyToLinksEnableGroup(links))
        case (false, false): String(localized: .approveApplyToLinksDisableGroup(links))
        case (true, true): String(localized: .approveApplyToLinksEnableChannel(links))
        case (true, false): String(localized: .approveApplyToLinksDisableChannel(links))
        }
    }

    private var title: LocalizedStringResource {
        if editor.location != nil {
            return .chatEditPublicLink
        }
        return isChannel ? .chatEditChannelType : .chatEditGroupType
    }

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
        case nil:
            if editor.location != nil {
                .chatEditLocationGroupLinkFooter
            } else {
                isChannel ? .chatEditChannelLinkFooter : .chatEditGroupLinkFooter
            }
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

    /// Telegram's Links Order: the active links can be moved, and tapping a collectible one asks to
    /// show or hide it.
    private var linksOrderSection: some View {
        Section {
            ForEach(editor.publicLinks.filter(\.isActive)) { link in
                publicLinkRow(link)
            }
            .onMove { source, destination in
                Task { try? await editor.moveActivePublicLinks(from: source, to: destination) }
            }
            ForEach(editor.publicLinks.filter { !$0.isActive }) { link in
                publicLinkRow(link)
            }
        } header: {
            Text(.linksOrderTitle)
        } footer: {
            Text(isChannel ? .linksOrderChannelFooter : .linksOrderGroupFooter)
        }
    }

    @ViewBuilder private func publicLinkRow(_ link: TelegramPublicLink) -> some View {
        let label = VStack(alignment: .leading) {
            Text(verbatim: "t.me/\(link.username)")
            Text(link.isActive ? .publicLinkActive : .publicLinkInactive)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        if link.isEditable {
            label
        } else {
            Button {
                pendingLink = link
                showsLinkAlert = true
            } label: {
                label
            }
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

    private func linkAlertMessage(_ link: TelegramPublicLink) -> LocalizedStringResource {
        switch (isChannel, link.isActive) {
        case (false, false): .publicLinkActivateGroup
        case (false, true): .publicLinkDeactivateGroup
        case (true, false): .publicLinkActivateChannel
        case (true, true): .publicLinkDeactivateChannel
        }
    }

    private func setPublicLink(_ link: TelegramPublicLink, isActive: Bool) {
        Task {
            do {
                try await editor.setPublicLink(link, isActive: isActive)
            } catch {
                // Like Telegram: its own text for too many active links.
                linkErrorMessage = (error as? TDLibKit.Error)?.message == "USERNAMES_ACTIVE_TOO_MUCH"
                    ? String(localized: .publicLinkActiveLimit)
                    : telegramErrorDescription(error)
                showsLinkError = true
            }
        }
    }

    private func done() {
        if editor.setsNewPublicLink, !hasSeenPublicLinkWarning {
            showsPublicLinkWarning = true
        } else {
            apply()
        }
    }

    private func apply() {
        Task {
            do {
                try await editor.applyType()
                didApply = true
                dismiss()
            } catch is CancellationError {
                // Too many chats: Edit opens the Limit Reached screen instead.
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
