// ChatInfoSendInviteLinkView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's `SendInviteLinkScreen`, shown in place of Add Members when some people couldn't be
/// added because of their privacy settings: it offers to send them the invite link in a message.
/// Telegram's Subscribe to Telegram Premium button isn't here: the app can't buy Premium.
struct ChatInfoSendInviteLinkView: View {
    // MARK: Lifecycle

    init(
        peers: [ChatInfoInviteLinkPeer],
        link: String?,
        isChannel: Bool,
        service: any TelegramService,
        onShared: @escaping (String) -> Void,
    ) {
        self.peers = peers
        self.link = link
        self.isChannel = isChannel
        self.service = service
        self.onShared = onShared
        // Like Telegram, everyone who can get the link starts selected.
        let selectable = link == nil ? [] : peers.filter { !$0.failure.premiumRequiredToSendMessages }
        _selectedUserIds = State(initialValue: Set(selectable.map(\.id)))
    }

    // MARK: Internal

    let peers: [ChatInfoInviteLinkPeer]
    /// The chat's main invite link, which only those who may invite people have.
    let link: String?
    let isChannel: Bool
    let service: any TelegramService
    let onShared: (String) -> Void

    var body: some View {
        Form {
            if !premiumPeers.isEmpty {
                Section {
                    Text(premiumText)
                } header: {
                    if hasInviteSection {
                        Text(.sendInviteLinkPremiumTitle)
                    }
                }
            }
            if hasInviteSection {
                Section {
                    Text(inviteText)
                    ForEach(peers) { peer in
                        row(for: peer)
                    }
                }
            }
        }
        .disabled(isSending)
        .navigationTitle(Text(hasInviteSection ? inviteTitle : .sendInviteLinkPremiumTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(.sendInviteLinkClose) { dismiss() }
                    .disabled(isSending)
            }
            if hasInviteSection, link != nil {
                ToolbarItem(placement: .bottomBar) {
                    if isSending {
                        ProgressView()
                    } else {
                        // Like Telegram, the button shows how many people will get the link.
                        Button(action: performMainAction) {
                            if selectedUserIds.isEmpty {
                                Text(.sendInviteLinkSkip)
                            } else {
                                HStack {
                                    Text(.sendInviteLinkSend)
                                    Text(selectedUserIds.count, format: .number)
                                        .monospacedDigit()
                                        .padding(.horizontal, 6)
                                        .background(.tint.opacity(0.2), in: .capsule)
                                }
                            }
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(isSending)
        .alert(
            Text(.paidMessageConfirmTitle),
            isPresented: $showsPayment,
            presenting: pendingPayment,
        ) { payment in
            Button(.paidMessageConfirmPay(1)) { send(paying: payment.stars) }
            Button(.commonCancel, role: .cancel) {}
        } message: { payment in
            Text(paymentText(payment))
        }
    }

    // MARK: Private

    /// The Stars each selected person charges per message, waiting for the user to agree.
    private struct Payment {
        let stars: [Int64: Int64]
        let peers: [ChatInfoInviteLinkPeer]
    }

    @Environment(\.dismiss) private var dismiss
    @State private var selectedUserIds = Set<Int64>()
    @State private var isSending = false
    @State private var pendingPayment: Payment?
    @State private var showsPayment = false

    private var premiumPeers: [ChatInfoInviteLinkPeer] {
        peers.filter(\.failure.premiumWouldAllowInvite)
    }

    /// Telegram leaves the invite part out when nobody could get the link anyway.
    private var hasInviteSection: Bool {
        if premiumPeers.count == peers.count, link == nil {
            false
        } else if link != nil, !premiumPeers.isEmpty, peers.allSatisfy(\.failure.premiumRequiredToSendMessages) {
            false
        } else {
            true
        }
    }

    private var inviteTitle: LocalizedStringResource {
        link != nil ? .sendInviteLinkTitle : .sendInviteLinkUnavailableTitle
    }

    private var inviteText: String {
        if !premiumPeers.isEmpty, link != nil {
            String(localized: .sendInviteLinkSendInstead)
        } else if link != nil, premiumPeers.isEmpty {
            if peers.count == 1 {
                String(localized: .sendInviteLinkAvailableSingle(telegramUserDisplayName(peers[0].user)))
            } else {
                String(localized: .sendInviteLinkAvailableMultiple(peers.count))
            }
        } else if peers.count == 1 {
            String(localized: .sendInviteLinkUnavailableSingle(telegramUserDisplayName(peers[0].user)))
        } else {
            String(localized: .sendInviteLinkUnavailableMultiple(peers.count))
        }
    }

    /// Telegram names up to three people by first name, then says how many more.
    private var premiumText: String {
        let names = premiumPeers.prefix(3).map { compactName($0.user) }
        let list = names.count == 1 ? names[0] : names.formatted(.list(type: .and))
        let extraCount = premiumPeers.count - 3
        if extraCount >= 1 {
            let more = String(localized: .sendInviteLinkMorePeople(extraCount))
            return String(localized: isChannel
                ? .sendInviteLinkPremiumChannelMany(list, more)
                : .sendInviteLinkPremiumGroupMany(list, more))
        }
        return String(localized: isChannel
            ? .sendInviteLinkPremiumChannelOne(list)
            : .sendInviteLinkPremiumGroupOne(list))
    }

    private var selectedPeers: [ChatInfoInviteLinkPeer] {
        peers.filter { selectedUserIds.contains($0.id) }
    }

    @ViewBuilder private func row(for peer: ChatInfoInviteLinkPeer) -> some View {
        if canBeSelected(peer) {
            Button {
                toggle(peer.id)
            } label: {
                rowContent(for: peer, isSelected: selectedUserIds.contains(peer.id))
            }
            .buttonStyle(.plain)
        } else {
            rowContent(for: peer, isSelected: nil)
        }
    }

    private func rowContent(for peer: ChatInfoInviteLinkPeer, isSelected: Bool?) -> some View {
        let displayName = telegramUserDisplayName(peer.user)
        return HStack(spacing: 12) {
            ProfileImageView(
                photo: peer.user.profilePhoto?.small,
                minithumbnail: peer.user.profilePhoto?.minithumbnail,
                title: displayName,
                userId: peer.user.id,
                fontSize: 16,
            )
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(displayName)
                    .lineLimit(1)
                Text(subtitle(for: peer))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let isSelected {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
        }
        .contentShape(.rect)
    }

    private func subtitle(for peer: ChatInfoInviteLinkPeer) -> String {
        if peer.failure.premiumRequiredToSendMessages {
            String(localized: .sendInviteLinkPremiumOnly)
        } else {
            telegramUserPresenceDescription(peer.user.status)
        }
    }

    private func compactName(_ user: User) -> String {
        user.firstName.isEmpty ? telegramUserDisplayName(user) : user.firstName
    }

    private func canBeSelected(_ peer: ChatInfoInviteLinkPeer) -> Bool {
        link != nil && !peer.failure.premiumRequiredToSendMessages
    }

    private func toggle(_ userId: Int64) {
        if !selectedUserIds.insert(userId).inserted {
            selectedUserIds.remove(userId)
        }
    }

    private func performMainAction() {
        guard !selectedUserIds.isEmpty else {
            dismiss()
            return
        }
        isSending = true
        Task {
            let peers = selectedPeers
            let prices = await peers.concurrentCompactMap { peer -> (Int64, Int64)? in
                let price = await (try? service.getUserFullInfo(userId: peer.id))?.outgoingPaidMessageStarCount ?? 0
                return price > 0 ? (peer.id, price) : nil
            }
            let stars = Dictionary(prices) { first, _ in first }
            if stars.isEmpty {
                send(paying: [:])
            } else {
                isSending = false
                pendingPayment = Payment(stars: stars, peers: peers.filter { stars[$0.id] != nil })
                showsPayment = true
            }
        }
    }

    private func paymentText(_ payment: Payment) -> String {
        let total = payment.stars.values.reduce(0, +)
        let messages = String(localized: .paidMessageConfirmMessages(1))
        if payment.peers.count == 1 {
            let price = String(localized: .paidMessageConfirmStars(Int(total)))
            return String(localized: .paidMessageConfirmSingle(
                compactName(payment.peers[0].user),
                price,
                price,
                messages,
            ))
        }
        return String(localized: .paidMessageConfirmMultiple(
            String(localized: .paidMessageConfirmUsers(payment.peers.count)),
            String(localized: .paidMessageConfirmStars(Int(total))),
            messages,
        ))
    }

    /// Sends the link to everyone selected, paying those who charge for messages. Like Telegram,
    /// a message that doesn't go through isn't reported.
    private func send(paying stars: [Int64: Int64]) {
        guard let link else { return }
        isSending = true
        let peers = selectedPeers
        Task {
            for peer in peers {
                await sendLink(link, to: peer.id, stars: stars[peer.id] ?? 0)
            }
            onShared(sharedToast(peers))
            dismiss()
        }
    }

    private func sendLink(_ link: String, to userId: Int64, stars: Int64) async {
        guard let chat = try? await service.createPrivateChat(force: false, userId: userId) else { return }
        let options = stars > 0
            ? MessageSendOptions(
                allowPaidBroadcast: false,
                disableNotification: false,
                effectId: 0,
                fromBackground: false,
                onlyPreview: false,
                paidMessageStarCount: stars,
                protectContent: false,
                schedulingState: nil,
                sendingId: 0,
                suggestedPostInfo: nil,
                updateOrderOfInstalledStickerSets: false,
            )
            : nil
        _ = try? await service.sendMessage(
            chatId: chat.id,
            inputMessageContent: TelegramMessageSending.textContent(FormattedText(entities: [], text: link)),
            options: options,
            replyMarkup: nil,
            replyTo: nil,
            topicId: nil,
        )
    }

    private func sharedToast(_ peers: [ChatInfoInviteLinkPeer]) -> String {
        let names = peers.map { telegramUserDisplayName($0.user) }
        return switch names.count {
        case 1: String(localized: .toastLinkSharedOne(names[0]))
        case 2: String(localized: .toastLinkSharedTwo(names[0], names[1]))
        default: String(localized: .toastLinkSharedMany(names[0], names.count - 1))
        }
    }
}
