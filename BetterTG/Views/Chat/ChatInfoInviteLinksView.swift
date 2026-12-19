// ChatInfoInviteLinksView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's Invite Links screen: the primary link with Copy, Share and Revoke, additional links
/// to create and edit, and revoked links to delete. Each change applies at once, like Telegram.
struct ChatInfoInviteLinksView: View {
    // MARK: Lifecycle

    /// `admin` shows another admin's links instead of the current user's, with how many active
    /// links they have. `publicUsername` replaces the main private link with the public one, like
    /// Telegram; without it, the chat's own username is used once loaded.
    init(
        chatId: Int64,
        isChannel: Bool,
        publicUsername: String? = nil,
        admin: User? = nil,
        adminLinkCount: Int? = nil,
        service: any TelegramService,
    ) {
        self.givenPublicUsername = publicUsername
        self.adminLinkCount = adminLinkCount
        _store = State(initialValue: TelegramInviteLinksStore(chatId: chatId, admin: admin, service: service))
        self.isChannel = isChannel
        self.service = service
    }

    // MARK: Internal

    var body: some View {
        Form {
            if store.isLoaded {
                if let publicUsername {
                    ChatInfoPublicLinkSection(
                        username: publicUsername,
                        isChannel: isChannel,
                        onCopy: copyPublicLink,
                        onShare: { share(telegramPublicLink(username: publicUsername)) },
                        onQRCode: { showQRCode(telegramPublicLink(username: publicUsername)) },
                    )
                } else if let link = store.primaryLink {
                    ChatInfoPrimaryInviteLinkSection(
                        link: link,
                        isChannel: isChannel,
                        adminName: adminName,
                        chatTitle: store.chatTitle,
                        canRevoke: !isBotAdmin,
                        onOpen: { open(link) },
                        onCopy: { copy(link) },
                        onShare: { share(link.inviteLink) },
                        onQRCode: { showQRCode(link.inviteLink) },
                        onRevoke: { confirmRevoke(link) },
                    )
                }
                linkSections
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
        .toast($toast)
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .navigationDestination(item: $openedAdminId) { adminId in
            if let admin = store.otherAdmins.first(where: { $0.id == adminId }) {
                ChatInfoInviteLinksView(
                    chatId: store.chatId,
                    isChannel: isChannel,
                    admin: admin.user,
                    adminLinkCount: admin.linkCount,
                    service: service,
                )
            }
        }
        .navigationDestination(item: $openedLink) { inviteLink in
            ChatInfoInviteLinkDetailView(
                linksStore: store,
                inviteLink: inviteLink,
                isChannel: isChannel,
                service: service,
            ) { toast = $0 }
        }
        .sheet(item: $sharedLink) { shared in
            ChatInfoShareInviteLinkView(link: shared.link, service: service) { toast = $0 }
        }
        .sheet(item: $qrCode) { qrCode in
            ChatInfoInviteLinkQRCodeView(link: qrCode.link, isChannel: isChannel)
        }
        .sheet(item: $editing) { editing in
            ChatInfoInviteLinkEditView(store: store, link: editing.link, isChannel: isChannel)
        }
        // Like Telegram, the confirmations are only its sentence and the action.
        .alert(Text(verbatim: ""), isPresented: $showsRevokeConfirmation, presenting: revokedLink) { link in
            Button(.inviteLinkRevokeLink, role: .destructive) { revoke(link) }
            Button(.commonCancel, role: .cancel) {}
        } message: { _ in
            Text(isChannel ? .inviteLinkRevokeChannelMessage : .inviteLinkRevokeGroupMessage)
        }
        .alert(Text(verbatim: ""), isPresented: $showsDeleteConfirmation, presenting: deletedLink) { link in
            Button(.inviteLinkDelete, role: .destructive) { perform { try await store.delete(link) } }
            Button(.commonCancel, role: .cancel) {}
        } message: { _ in
            Text(.inviteLinkDeleteMessage)
        }
        .alert(Text(verbatim: ""), isPresented: $showsDeleteAllConfirmation) {
            Button(.inviteLinksDeleteAll, role: .destructive) { perform(store.deleteAllRevoked) }
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(.inviteLinksDeleteAllRevokedMessage)
        }
        .alert(Text(verbatim: ""), isPresented: $showsError) {} message: {
            Text(.commonErrorTryLater)
        }
    }

    // MARK: Private

    @State private var store: TelegramInviteLinksStore
    @State private var loadFailed = false
    @State private var editing: ChatInfoInviteLinkEditing?
    @State private var openedLink: String?
    @State private var qrCode: ChatInfoInviteLinkQRCode?
    @State private var sharedLink: ChatInfoSharedInviteLink?
    @State private var openedAdminId: Int64?
    @State private var revokedLink: ChatInviteLink?
    @State private var showsRevokeConfirmation = false
    @State private var deletedLink: ChatInviteLink?
    @State private var showsDeleteConfirmation = false
    @State private var showsDeleteAllConfirmation = false
    @State private var showsError = false
    @State private var toast: String?

    private let isChannel: Bool
    private let givenPublicUsername: String?
    private let adminLinkCount: Int?
    private let service: any TelegramService

    /// Another admin's links never show the public link.
    private var publicUsername: String? {
        guard store.admin == nil else { return nil }
        return givenPublicUsername ?? store.publicUsername
    }

    /// Like Telegram, a public chat's permanent private link is listed with the others.
    private var additionalLinks: [ChatInviteLink] {
        guard publicUsername != nil, let primary = store.primaryLink else { return store.additionalLinks }
        return [primary] + store.additionalLinks
    }

    private var isBotAdmin: Bool {
        if case .userTypeBot = store.admin?.type {
            true
        } else {
            false
        }
    }

    /// Only the owner of the links can create more.
    private var createAction: (() -> Void)? {
        guard store.admin == nil else { return nil }
        return createLink
    }

    private var title: SwiftUI.Text {
        if let adminName {
            return SwiftUI.Text(verbatim: adminName)
        }
        return SwiftUI.Text(.inviteLinksTitle)
    }

    /// Like Telegram, another admin's screen says how many links they have.
    private var subtitle: SwiftUI.Text {
        guard store.admin != nil, let adminLinkCount else { return SwiftUI.Text(verbatim: "") }
        return SwiftUI.Text(.inviteLinksCount(adminLinkCount))
    }

    private var adminName: String? {
        store.admin.map(telegramUserDisplayName)
    }

    /// Only the user's own revoked links can all be deleted, as in Telegram.
    private var deleteAllAction: (() -> Void)? {
        guard store.admin == nil else { return nil }
        return confirmDeleteAll
    }

    @ViewBuilder private var linkSections: some View {
        if store.admin == nil || !additionalLinks.isEmpty {
            ChatInfoAdditionalInviteLinksSection(
                links: additionalLinks,
                onCreate: createAction,
                canEdit: !isBotAdmin,
                onOpen: open,
                onEdit: edit,
                onCopy: copy,
                onShare: { share($0.inviteLink) },
                onQRCode: showLinkQRCode,
                onRevoke: confirmRevoke,
            )
        }
        if !store.revokedLinks.isEmpty {
            ChatInfoRevokedInviteLinksSection(
                links: store.revokedLinks,
                onOpen: open,
                onCopy: copy,
                onDelete: confirmDelete,
                onDeleteAll: deleteAllAction,
            )
        }
        if !store.otherAdmins.isEmpty {
            ChatInfoOtherAdminsInviteLinksSection(admins: store.otherAdmins, onOpen: openAdmin)
        }
    }

    private func load() async {
        do {
            try await store.load()
        } catch {
            loadFailed = true
        }
    }

    private func createLink() {
        editing = .new
    }

    private func openAdmin(_ admin: TelegramInviteLinksStore.OtherAdmin) {
        openedAdminId = admin.id
    }

    private func open(_ link: ChatInviteLink) {
        openedLink = link.inviteLink
    }

    private func edit(_ link: ChatInviteLink) {
        editing = .existing(link)
    }

    private func confirmDeleteAll() {
        showsDeleteAllConfirmation = true
    }

    private func share(_ link: String) {
        sharedLink = ChatInfoSharedInviteLink(link: link)
    }

    private func showQRCode(_ link: String) {
        qrCode = ChatInfoInviteLinkQRCode(link: link)
    }

    private func showLinkQRCode(_ link: ChatInviteLink) {
        showQRCode(link.inviteLink)
    }

    private func copyPublicLink() {
        guard let publicUsername else { return }
        UIPasteboard.general.string = telegramPublicLink(username: publicUsername)
        toast = String(localized: .toastInviteLinkCopied)
    }

    private func copy(_ link: ChatInviteLink) {
        UIPasteboard.general.string = link.inviteLink
        toast = String(localized: .toastInviteLinkCopied)
    }

    private func revoke(_ link: ChatInviteLink) {
        perform {
            try await store.revoke(link)
            toast = String(localized: .toastInviteLinkRevoked)
        }
    }

    private func confirmRevoke(_ link: ChatInviteLink) {
        revokedLink = link
        showsRevokeConfirmation = true
    }

    private func confirmDelete(_ link: ChatInviteLink) {
        deletedLink = link
        showsDeleteConfirmation = true
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                showsError = true
            }
        }
    }
}
