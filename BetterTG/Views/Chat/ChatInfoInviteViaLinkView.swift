// ChatInfoInviteViaLinkView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's Invite via Link sheet from a member list (`InviteLinkInviteController`): the main
/// invite link with Copy, Share, QR code and Revoke, and Manage Invite Links.
struct ChatInfoInviteViaLinkView: View {
    // MARK: Lifecycle

    init(chatId: Int64, isChannel: Bool, service: any TelegramService) {
        self.isChannel = isChannel
        self.service = service
        _store = State(initialValue: TelegramInviteLinksStore(chatId: chatId, service: service))
    }

    // MARK: Internal

    var body: some View {
        NavigationStack {
            Form {
                if let link = store.primaryLink {
                    ChatInfoPrimaryInviteLinkSection(
                        link: link,
                        isChannel: isChannel,
                        adminName: nil,
                        onOpen: { openedLink = link.inviteLink },
                        onCopy: { copy(link) },
                        onShare: { sharedLink = ChatInfoSharedInviteLink(link: link.inviteLink) },
                        onQRCode: { qrCode = ChatInfoInviteLinkQRCode(link: link.inviteLink) },
                        onRevoke: { confirmRevoke(link) },
                    )
                    Section {
                        Button(.inviteLinksManage) { showsInviteLinks = true }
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
            .navigationTitle(Text(.inviteLinkPrimaryHeader))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(.commonDone) { dismiss() }
                }
            }
            .task { await load() }
            .toast($toast)
            .navigationDestination(item: $openedLink) { inviteLink in
                ChatInfoInviteLinkDetailView(
                    linksStore: store,
                    inviteLink: inviteLink,
                    isChannel: isChannel,
                    service: service,
                ) { toast = $0 }
            }
            .navigationDestination(isPresented: $showsInviteLinks) {
                ChatInfoInviteLinksView(chatId: store.chatId, isChannel: isChannel, service: service)
            }
            .sheet(item: $sharedLink) { shared in
                ChatInfoShareInviteLinkView(link: shared.link, service: service) { toast = $0 }
            }
            .sheet(item: $qrCode) { qrCode in
                ChatInfoInviteLinkQRCodeView(link: qrCode.link, isChannel: isChannel)
            }
            .alert(
                Text(verbatim: ""),
                isPresented: $showsRevokeConfirmation,
                presenting: revokedLink,
            ) { link in
                Button(.inviteLinkRevokeLink, role: .destructive) { revoke(link) }
                Button(.commonCancel, role: .cancel) {}
            } message: { _ in
                Text(isChannel ? .inviteLinkRevokeChannelMessage : .inviteLinkRevokeGroupMessage)
            }
            // Like Telegram, a failure says so without a title.
            .alert(Text(verbatim: ""), isPresented: $showsError) {} message: {
                Text(.commonErrorTryLater)
            }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var store: TelegramInviteLinksStore
    @State private var loadFailed = false
    @State private var openedLink: String?
    @State private var showsInviteLinks = false
    @State private var qrCode: ChatInfoInviteLinkQRCode?
    @State private var sharedLink: ChatInfoSharedInviteLink?
    @State private var revokedLink: ChatInviteLink?
    @State private var showsRevokeConfirmation = false
    @State private var showsError = false
    @State private var toast: String?

    private let isChannel: Bool
    private let service: any TelegramService

    private func load() async {
        do {
            try await store.load()
        } catch {
            // Leaving the screen cancels the load; that isn't a failure.
            loadFailed = !Task.isCancelled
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

    /// Like Telegram here, revoking says the link was revoked.
    private func revoke(_ link: ChatInviteLink) {
        Task {
            do {
                try await store.revoke(link)
                toast = String(localized: .toastInviteLinkRevoked)
            } catch {
                showsError = true
            }
        }
    }
}
