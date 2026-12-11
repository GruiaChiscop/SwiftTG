// ChatInfoInviteLinkDetailView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's screen for one invite link: the link with Copy, Share and Revoke, who's asking to
/// join through it, and who joined. Edit opens the link's settings.
struct ChatInfoInviteLinkDetailView: View {
    // MARK: Lifecycle

    init(linksStore: TelegramInviteLinksStore, inviteLink: String, isChannel: Bool, service: any TelegramService) {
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
                    onCopy: copy,
                    onQRCode: showQRCode,
                    onRevoke: confirmRevoke,
                )
                if let creator {
                    ChatInfoInviteLinkCreatorSection(creator: creator, link: link) { openUser(creator.id) }
                }
                if !requestsStore.requests.isEmpty {
                    ChatInfoInviteLinkRequestsSection(
                        store: requestsStore,
                        isChannel: isChannel,
                        onOpen: openUser,
                        onProcess: process,
                    )
                }
                ChatInfoInviteLinkMembersSection(link: link, store: membersStore, onOpen: openUser)
            }
        }
        .navigationTitle(Text(.inviteLinkPrimaryHeader))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if link != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button(.inviteLinkEdit, action: edit)
                }
            }
        }
        .task { await load() }
        .opensUserChat($openedUserId)
        .sheet(isPresented: $showsQRCode) {
            ChatInfoInviteLinkQRCodeView(link: inviteLink, isChannel: isChannel)
        }
        .sheet(isPresented: $showsEdit, onDismiss: editClosed) {
            ChatInfoInviteLinkEditView(store: linksStore, link: link, isChannel: isChannel)
        }
        .alert(Text(.inviteLinkRevokeTitle), isPresented: $showsRevokeConfirmation) {
            Button(.inviteLinkRevoke, role: .destructive, action: revoke)
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(isChannel ? .inviteLinkRevokeChannelMessage : .inviteLinkRevokeGroupMessage)
        }
        .alert(Text(.inviteLinkActionFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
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
    @State private var openedUserId: Int64?
    @State private var showsRevokeConfirmation = false
    @State private var errorMessage: String?
    @State private var showsError = false

    private let linksStore: TelegramInviteLinksStore
    private let inviteLink: String
    private let isChannel: Bool
    private let service: any TelegramService

    /// The link as currently saved; nil once it's revoked.
    private var link: ChatInviteLink? {
        if linksStore.primaryLink?.inviteLink == inviteLink {
            return linksStore.primaryLink
        }
        return linksStore.additionalLinks.first { $0.inviteLink == inviteLink }
    }

    private func load() async {
        if creator == nil, let creatorUserId = link?.creatorUserId {
            creator = try? await service.getUser(userId: creatorUserId)
        }
        try? await requestsStore.load()
        try? await membersStore.load()
    }

    private func editClosed() {
        if link == nil {
            dismiss()
        } else {
            Task { await load() }
        }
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
    }

    private func confirmRevoke() {
        showsRevokeConfirmation = true
    }

    private func revoke() {
        guard let link else { return }
        perform { try await linksStore.revoke(link) }
    }

    private func process(_ request: TelegramJoinRequestsStore.Request, approve: Bool) {
        perform {
            try await requestsStore.process(request, approve: approve)
            if approve {
                try await membersStore.load()
            }
            try await linksStore.load()
        }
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
