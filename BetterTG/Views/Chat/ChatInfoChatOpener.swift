// ChatInfoChatOpener.swift

import SwiftUI

// MARK: - ChatInfoChatOpener

/// Opens the group or channel whose id is set, inside the current screen's navigation, and says
/// so when it can't.
struct ChatInfoChatOpener: ViewModifier {
    // MARK: Internal

    @Binding var chatId: Int64?

    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $pushedChat) { customChat in
                ChatView(customChat: customChat)
            }
            .onChange(of: chatId) { _, chatId in
                guard let chatId else { return }
                Task { await open(chatId) }
            }
            .alert(Text(.chatInfoCantOpenChat), isPresented: $showsError) {} message: {
                Text(.chatPrivateOrUnavailable)
            }
    }

    // MARK: Private

    @State private var pushedChat: CustomChat?
    @State private var showsError = false

    private func open(_ id: Int64) async {
        let customChat = await RootVM.shared.getCustomChat(from: id)
        chatId = nil
        if let customChat {
            pushedChat = customChat
        } else {
            showsError = true
        }
    }
}

extension View {
    /// Opens the chat whose id is set in `chatId`, then clears it.
    func opensChat(_ chatId: Binding<Int64?>) -> some View {
        modifier(ChatInfoChatOpener(chatId: chatId))
    }
}
