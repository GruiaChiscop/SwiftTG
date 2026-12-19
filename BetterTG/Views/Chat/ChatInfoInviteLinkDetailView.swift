// ChatInfoInviteLinkDetailView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's screen for one invite link: the link with Copy, Share and Revoke, who's asking to
/// join through it, and who joined. Edit opens the link's settings.
struct ChatInfoInviteLinkDetailView: View {
    // MARK: Lifecycle

    /// `onToast` shows a confirmation on the screen below, after this one closes.
    init(
        linksStore: TelegramInviteLinksStore,
        inviteLink: String,
        isChannel: Bool,
        service: any TelegramService,
        onToast: @escaping (String) -> Void,
    ) {
        self.onToast = onToast
        self.linksStore = linksStore
        self.inviteLink = inviteLink
        self.isChannel = isChannel
        self.service = service
        _requestsStore = State(initialValue: TelegramJoinRequestsStore(
            chatId: linksStore.chatId,
            inviteLink: inviteLink,
            service: service,
        ))
        _membersStore = State(initialValue: TelegramInviteLinkMembersStore(
            chatId: linksStore.chatId,
            inviteLink: inviteLink,
            service: service,
        ))
    }

    // MARK: Internal

    var body: some View {
        Form {
            if let link {
                ChatInfoInviteLinkSection(
                    link: link,
                    now: now,
                    canRevoke: !creatorIsBot,
                    onCopy: copy,
                    onShare: { sharedLink = ChatInfoSharedInviteLink(link: inviteLink) },
                    onQRCode: showQRCode,
                    onReactivate: edit,
                    onRevoke: confirmRevoke,
                    onDelete: confirmDelete,
                )
                if let creator {
                    ChatInfoInviteLinkCreatorSection(
                        creator: creator,
                        link: link,
                        onOpen: opener(for: creator.id),
                    )
                }
                if !requestsStore.requests.isEmpty {
                    ChatInfoInviteLinkRequestsSection(
                        store: requestsStore,
                        currentUserId: currentUserId,
                        onOpen: openUser,
                    )
                }
                ChatInfoInviteLinkMembersSection(
                    link: link,
                    store: membersStore,
                    currentUserId: currentUserId,
                    onOpen: openUser,
                )
            }
        }
        .navigationTitle(title)
        .navigationSubtitle(SwiftUI.Text(verbatim: link.flatMap { telegramInviteLinkDetailStatus($0, now: now) } ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        // Like Telegram, the status counts down while the link is about to expire.
        .task(id: link.map { telegramInviteLinkIsCountingDown($0) } ?? false) {
            while let link, telegramInviteLinkIsCountingDown(link) {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                now = .now
            }
        }
        .toolbar {
            // Like Telegram, permanent and revoked links can't be edited.
            if let link, !link.isPrimary, !link.isRevoked {
                ToolbarItem(placement: .primaryAction) {
                    Button(.inviteLinkEdit, action: edit)
                }
            }
        }
        .toast($toast)
        .task { await load() }
        .opensUserProfile($openedUserId)
        .sheet(item: $sharedLink) { shared in
            ChatInfoShareInviteLinkView(link: shared.link, service: service) { toast = $0 }
        }
        .sheet(isPresented: $showsQRCode) {
            ChatInfoInviteLinkQRCodeView(link: inviteLink, isChannel: isChannel)
        }
        .sheet(isPresented: $showsEdit, onDismiss: editClosed) {
            ChatInfoInviteLinkEditView(store: linksStore, link: link, isChannel: isChannel)
        }
        .alert(Text(verbatim: ""), isPresented: $showsRevokeConfirmation) {
            Button(.inviteLinkRevokeLink, role: .destructive, action: revoke)
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(isChannel ? .inviteLinkRevokeChannelMessage : .inviteLinkRevokeGroupMessage)
        }
        .alert(Text(verbatim: ""), isPresented: $showsDeleteConfirmation) {
            Button(.inviteLinkDelete, role: .destructive, action: delete)
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(.inviteLinkDeleteMessage)
        }
        .alert(Text(verbatim: ""), isPresented: $showsError) {} message: {
            Text(.commonErrorTryLater)
        }
        .onChange(of: link == nil) { _, isGone in
            // The link was revoked here. Revoking from Edit closes this after the sheet.
            if isGone, !showsEdit {
                dismiss()
            }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var requestsStore: TelegramJoinRequestsStore
    @State private var membersStore: TelegramInviteLinkMembersStore
    @State private var creator: User?
    @State private var showsEdit = false
    @State private var showsQRCode = false
    @State private var sharedLink: ChatInfoSharedInviteLink?
    @State private var openedUserId: Int64?
    @State private var showsRevokeConfirmation = false
    @State private var showsError = false
    @State private var now = Foundation.Date.now
    @State private var currentUserId: Int64?
    @State private var showsDeleteConfirmation = false
    @State private var toast: String?

    private let linksStore: TelegramInviteLinksStore
    private let onToast: (String) -> Void
    private let inviteLink: String
    private let isChannel: Bool
    private let service: any TelegramService

    /// The link as currently saved, revoked or not; nil once it's deleted.
    private var link: ChatInviteLink? {
        if linksStore.primaryLink?.inviteLink == inviteLink {
            return linksStore.primaryLink
        }
        return (linksStore.additionalLinks + linksStore.revokedLinks).first { $0.inviteLink == inviteLink }
    }

    /// Telegram's title: the link's name, otherwise Invite Link, or Expired Link once it's past
    /// its expiry.
    private var title: SwiftUI.Text {
        let name = link?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty {
            return SwiftUI.Text(verbatim: name)
        }
        return SwiftUI.Text(isExpired ? .inviteLinkExpiredTitle : .inviteLinkPrimaryHeader)
    }

    private var isExpired: Bool {
        guard let link, link.expirationDate > 0, !link.isRevoked,
              link.memberLimit == 0 || link.memberCount < link.memberLimit
        else { return false }
        return link.expirationDate <= Int(now.timeIntervalSince1970)
    }

    private var creatorIsBot: Bool {
        if case .userTypeBot = creator?.type {
            true
        } else {
            false
        }
    }

    /// Like Telegram, your own row doesn't open anything.
    private func opener(for userId: Int64) -> (() -> Void)? {
        guard userId != currentUserId else { return nil }
        return { openUser(userId) }
    }

    private func load() async {
        if currentUserId == nil {
            currentUserId = await TelegramCurrentUserCache.shared.userId(service: service)
        }
        if creator == nil, let creatorUserId = link?.creatorUserId {
            creator = try? await service.getUser(userId: creatorUserId)
        }
        try? await requestsStore.load()
        try? await membersStore.load()
    }

    /// Like Telegram, revoking from Edit closes this screen and says the link was revoked.
    private func editClosed() {
        guard let link, !link.isRevoked else {
            if link != nil {
                onToast(String(localized: .toastInviteLinkRevoked))
            }
            dismiss()
            return
        }
        Task { await load() }
    }

    private func edit() {
        showsEdit = true
    }

    private func openUser(_ userId: Int64) {
        openedUserId = userId
    }

    private func showQRCode() {
        showsQRCode = true
    }

    private func copy() {
        UIPasteboard.general.string = inviteLink
        toast = String(localized: .toastInviteLinkCopied)
    }

    private func confirmDelete() {
        showsDeleteConfirmation = true
    }

    private func delete() {
        guard let link else { return }
        perform { try await linksStore.delete(link) }
    }

    private func confirmRevoke() {
        showsRevokeConfirmation = true
    }

    private func revoke() {
        guard let link else { return }
        // Like Telegram, the screen closes and the list says it's revoked.
        dismiss()
        perform {
            try await linksStore.revoke(link)
            onToast(String(localized: .toastInviteLinkRevoked))
        }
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
