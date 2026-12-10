// ChatInfoInviteLinksView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's Invite Links screen: the primary link with Copy, Share and Revoke, additional links
/// to create and edit, and revoked links to delete. Each change applies at once, like Telegram.
struct ChatInfoInviteLinksView: View {
    // MARK: Lifecycle

    /// `admin` shows another admin's links instead of the current user's.
    /// `publicUsername` replaces the main private link with the public one, like Telegram.
    init(
        chatId: Int64,
        isChannel: Bool,
        publicUsername: String? = nil,
        admin: User? = nil,
        service: any TelegramService,
    ) {
        self.publicUsername = admin == nil ? publicUsername : nil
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
                        onQRCode: { showQRCode(telegramPublicLink(username: publicUsername)) },
                    )
                } else if let link = store.primaryLink {
                    ChatInfoPrimaryInviteLinkSection(
                        link: link,
                        isChannel: isChannel,
                        adminName: adminName,
                        onOpen: { open(link) },
                        onCopy: { copy(link) },
                        onQRCode: { showQRCode(link.inviteLink) },
                        onRevoke: { confirmRevoke(link) },
                    )
                }
                if store.admin == nil || !store.additionalLinks.isEmpty {
                    ChatInfoAdditionalInviteLinksSection(
                        links: store.additionalLinks,
                        onCreate: createAction,
                        onOpen: open,
                        onEdit: edit,
                        onCopy: copy,
                        onQRCode: showLinkQRCode,
                        onRevoke: confirmRevoke,
                    )
                }
                if !store.revokedLinks.isEmpty {
                    ChatInfoRevokedInviteLinksSection(
                        links: store.revokedLinks,
                        onDelete: confirmDelete,
                        onDeleteAll: confirmDeleteAll,
                    )
                }
                if !store.otherAdmins.isEmpty {
                    ChatInfoOtherAdminsInviteLinksSection(admins: store.otherAdmins, onOpen: openAdmin)
                }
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
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .navigationDestination(item: $openedAdminId) { adminId in
            if let admin = store.otherAdmins.first(where: { $0.id == adminId }) {
                ChatInfoInviteLinksView(chatId: store.chatId, isChannel: isChannel, admin: admin.user, service: service)
            }
        }
        .navigationDestination(item: $openedLink) { inviteLink in
            ChatInfoInviteLinkDetailView(
                linksStore: store,
                inviteLink: inviteLink,
                isChannel: isChannel,
                service: service,
            )
        }
        .sheet(item: $qrCode) { qrCode in
            ChatInfoInviteLinkQRCodeView(link: qrCode.link, isChannel: isChannel)
        }
        .sheet(item: $editing) { editing in
            ChatInfoInviteLinkEditView(store: store, link: editing.link, isChannel: isChannel)
        }
        .alert(Text(.inviteLinkRevokeTitle), isPresented: $showsRevokeConfirmation, presenting: revokedLink) { link in
            Button(.inviteLinkRevoke, role: .destructive) { perform { try await store.revoke(link) } }
            Button(.commonCancel, role: .cancel) {}
        } message: { _ in
            Text(isChannel ? .inviteLinkRevokeChannelMessage : .inviteLinkRevokeGroupMessage)
        }
        .alert(Text(.inviteLinkDeleteTitle), isPresented: $showsDeleteConfirmation, presenting: deletedLink) { link in
            Button(.inviteLinkDelete, role: .destructive) { perform { try await store.delete(link) } }
            Button(.commonCancel, role: .cancel) {}
        } message: { _ in
            Text(.inviteLinkDeleteMessage)
        }
        .alert(Text(.inviteLinksDeleteAllRevoked), isPresented: $showsDeleteAllConfirmation) {
            Button(.inviteLinksDeleteAll, role: .destructive) { perform(store.deleteAllRevoked) }
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(.inviteLinksDeleteAllRevokedMessage)
        }
        .alert(Text(.inviteLinkActionFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @State private var store: TelegramInviteLinksStore
    @State private var loadFailed = false
    @State private var editing: ChatInfoInviteLinkEditing?
    @State private var openedLink: String?
    @State private var qrCode: ChatInfoInviteLinkQRCode?
    @State private var openedAdminId: Int64?
    @State private var revokedLink: ChatInviteLink?
    @State private var showsRevokeConfirmation = false
    @State private var deletedLink: ChatInviteLink?
    @State private var showsDeleteConfirmation = false
    @State private var showsDeleteAllConfirmation = false
    @State private var errorMessage: String?
    @State private var showsError = false

    private let isChannel: Bool
    private let publicUsername: String?
    private let service: any TelegramService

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

    private var adminName: String? {
        store.admin.map(telegramUserDisplayName)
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

    private func showQRCode(_ link: String) {
        qrCode = ChatInfoInviteLinkQRCode(link: link)
    }

    private func showLinkQRCode(_ link: ChatInviteLink) {
        showQRCode(link.inviteLink)
    }

    private func copyPublicLink() {
        guard let publicUsername else { return }
        UIPasteboard.general.string = telegramPublicLink(username: publicUsername)
    }

    private func copy(_ link: ChatInviteLink) {
        UIPasteboard.general.string = link.inviteLink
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
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
