// ChatInfoEditTypeView.swift

import SwiftUI
import TDLibKit
import UIKit

/// Telegram's Group Type / Channel Type screen: public with a t.me link, or private with its
/// invite link, and whether members may save content. Like Telegram, its Done applies them and
/// going back drops them.
struct ChatInfoEditTypeView: View {
    // MARK: Lifecycle

    init(editor: TelegramCommunityEditor, isChannel: Bool, service: any TelegramService) {
        self.editor = editor
        self.isChannel = isChannel
        self.service = service
        _linksStore = State(initialValue: TelegramInviteLinksStore(chatId: editor.chatId, admin: nil, service: service))
    }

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
                    // Like Telegram, a channel's header says Link.
                    Text(isChannel ? .chatEditChannelTypeHeader : .chatEditGroupType)
                } footer: {
                    Text(typeFooter)
                }
            }

            if editor.draft.isPublic {
                publicLinkSection
                if editor.showsLinksOrder {
                    linksOrderSection
                }
            } else if let link = linksStore.primaryLink {
                ChatInfoPrimaryInviteLinkSection(
                    link: link,
                    isChannel: isChannel,
                    adminName: nil,
                    footer: isChannel ? .chatEditChannelPrivateLinkFooter : .chatEditGroupPrivateLinkFooter,
                    onOpen: { openedLink = link.inviteLink },
                    onCopy: { copy(link) },
                    onShare: { sharedLink = ChatInfoSharedInviteLink(link: link.inviteLink) },
                    onQRCode: { qrCode = ChatInfoInviteLinkQRCode(link: link.inviteLink) },
                    onRevoke: { confirmRevoke(link) },
                )
            }

            Section {
                Button(.inviteLinksManage) { showsInviteLinks = true }
            } footer: {
                Text(.inviteLinksManageFooter)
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
                Toggle(.chatEditRestrictSaving, isOn: $editor.draft.hasProtectedContent)
            } header: {
                Text(isChannel ? .chatEditChannelSavingHeader : .chatEditGroupSavingHeader)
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
            // Going back drops the changes; opening a screen from here doesn't.
            if !didApply, !showsGuardBot, !showsInviteLinks, openedLink == nil {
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
            if !didApply, !isLeaving, editor.changesJoinByRequest, editor.inviteLinkCount > 0 {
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
        .task { try? await linksStore.load() }
        .toast($toast)
        .navigationDestination(item: $openedLink) { inviteLink in
            ChatInfoInviteLinkDetailView(
                linksStore: linksStore,
                inviteLink: inviteLink,
                isChannel: isChannel,
                service: service,
            ) { toast = $0 }
        }
        .navigationDestination(isPresented: $showsInviteLinks) {
            ChatInfoInviteLinksView(
                chatId: editor.chatId,
                isChannel: isChannel,
                publicUsername: editor.publicUsername,
                service: service,
            )
        }
        .sheet(item: $sharedLink) { shared in
            ChatInfoShareInviteLinkView(link: shared.link, service: service) { toast = $0 }
        }
        .sheet(item: $qrCode) { qrCode in
            ChatInfoInviteLinkQRCodeView(link: qrCode.link, isChannel: isChannel)
        }
        .alert(Text(verbatim: ""), isPresented: $showsRevokeConfirmation, presenting: revokedLink) { link in
            Button(.inviteLinkRevokeLink, role: .destructive) { revoke(link) }
            Button(.commonCancel, role: .cancel) {}
        } message: { _ in
            Text(isChannel ? .inviteLinkRevokeChannelMessage : .inviteLinkRevokeGroupMessage)
        }
        .navigationDestination(isPresented: $showsGuardBot) {
            if let guardBot = editor.guardBot {
                ChatInfoAdminRightsView(chatId: editor.chatId, member: guardBot, service: service)
            }
        }
        .task(id: showsGuardBot) {
            if !showsGuardBot {
                await editor.reloadJoinRequests()
            }
        }
        .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
        .navigationTitle(Text(title))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(editor.draft.isPublic)|\(editor.draft.username)") {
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
    @State private var linksStore: TelegramInviteLinksStore
    @State private var openedLink: String?
    @State private var showsInviteLinks = false
    @State private var qrCode: ChatInfoInviteLinkQRCode?
    @State private var sharedLink: ChatInfoSharedInviteLink?
    @State private var revokedLink: ChatInviteLink?
    @State private var showsRevokeConfirmation = false
    @State private var toast: String?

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
        case .tooShort: isChannel ? .chatEditChannelLinkTooShort : .chatEditGroupLinkTooShort
        case .startsWithNumber: isChannel ? .chatEditChannelLinkStartsWithNumber : .chatEditGroupLinkStartsWithNumber
        case .startsWithUnderscore:
            isChannel ? .chatEditChannelLinkStartsWithUnderscore : .chatEditGroupLinkStartsWithUnderscore
        case .endsWithUnderscore: isChannel
            ? .chatEditChannelLinkEndsWithUnderscore
            : .chatEditGroupLinkEndsWithUnderscore
        case .invalid: .chatEditLinkInvalid
        case .purchasable, .taken: .chatEditLinkTaken
        case nil:
            if editor.location != nil {
                .chatEditLocationGroupLinkFooter
            } else {
                isChannel ? .chatEditChannelLinkFooter : .chatEditGroupLinkFooter
            }
        }
    }

    /// Telegram's text for a name for sale, whose Learn More opens it on Fragment.
    private var purchasableFooter: AttributedString {
        let username = editor.draft.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = "https://fragment.com/username/\(username)"
        let text = String(localized: .chatEditLinkPurchasable(url))
        return (try? AttributedString(markdown: text)) ?? AttributedString(text)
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
            if editor.usernameCheck == .purchasable {
                Text(purchasableFooter)
            } else {
                Text(linkFooter)
            }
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

    /// Like Telegram, copying says so.
    private func copy(_ link: ChatInviteLink) {
        UIPasteboard.general.string = link.inviteLink
        toast = String(localized: .toastInviteLinkCopied)
    }

    private func confirmRevoke(_ link: ChatInviteLink) {
        revokedLink = link
        showsRevokeConfirmation = true
    }

    /// Like Telegram, revoking replaces the link without a message.
    private func revoke(_ link: ChatInviteLink) {
        Task {
            do {
                try await linksStore.revoke(link)
            } catch {
                linkErrorMessage = telegramErrorDescription(error)
                showsLinkError = true
            }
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
