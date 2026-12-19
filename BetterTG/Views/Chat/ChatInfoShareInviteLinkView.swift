// ChatInfoShareInviteLinkView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's share sheet for an invite link: choose chats and Send it to them, or Copy Link
/// while none is chosen. The share button at the top offers other apps.
struct ChatInfoShareInviteLinkView: View {
    // MARK: Internal

    let link: String
    let service: any TelegramService
    /// Shows the confirmation on the screen below, once this closes.
    let onToast: (String) -> Void

    var body: some View {
        NavigationStack {
            ChatDestinationList(selectedChatIds: $selectedChatIds, isDisabled: isSending)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: link)
                    }
                    ToolbarItem(placement: .bottomBar) {
                        if isSending {
                            ProgressView()
                        } else if selectedChatIds.isEmpty {
                            Button(.shareSheetCopyLink, action: copy)
                        } else {
                            Button(.commonSend, action: send)
                        }
                    }
                }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var selectedChatIds = Set<Int64>()
    @State private var isSending = false

    private func copy() {
        UIPasteboard.general.string = link
        onToast(String(localized: .toastInviteLinkCopied))
        dismiss()
    }

    /// Like Telegram, a message that doesn't go through isn't reported.
    private func send() {
        let chats = RootVM.shared.allChats.filter { selectedChatIds.contains($0.id) }
        guard !chats.isEmpty else { return }
        isSending = true
        let toast = sentToast(chats)
        Task {
            for chat in chats {
                _ = try? await service.sendMessage(
                    chatId: chat.id,
                    inputMessageContent: TelegramMessageSending.textContent(FormattedText(entities: [], text: link)),
                    options: nil,
                    replyMarkup: nil,
                    replyTo: nil,
                    topicId: nil,
                )
            }
            onToast(toast)
            dismiss()
        }
    }

    private func sentToast(_ chats: [CustomChat]) -> String {
        if chats.count == 1, chats[0].isSavedMessages {
            return String(localized: .toastInviteLinkForwardedSavedMessages)
        }
        let names = chats.map(\.displayTitle)
        return switch names.count {
        case 1: String(localized: .toastInviteLinkForwardedOne(names[0]))
        case 2: String(localized: .toastInviteLinkForwardedTwo(names[0], names[1]))
        default: String(localized: .toastInviteLinkForwardedMany(names[0], names.count - 1))
        }
    }
}
