// ChatInfoUserChatOpener.swift

import SwiftUI

// MARK: - ChatInfoUserChatOpener

/// Opens the private chat with the user whose id is set, the way the members list does, and says
/// so when it can't.
struct ChatInfoUserChatOpener: ViewModifier {
    // MARK: Internal

    @Binding var userId: Int64?

    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $pushedChat) { customChat in
                ChatView(customChat: customChat)
            }
            .onChange(of: userId) { _, userId in
                guard let userId else { return }
                Task { await open(userId) }
            }
            .alert(Text(.chatInfoCantOpenChat), isPresented: $showsError) {
                Button(.commonOK) {}
            } message: {
                Text(.chatPrivateOrUnavailable)
            }
    }

    // MARK: Private

    @State private var pushedChat: CustomChat?
    @State private var showsError = false

    private func open(_ id: Int64) async {
        let customChat = await RootVM.shared.getPrivateCustomChat(userId: id)
        userId = nil
        if let customChat {
            pushedChat = customChat
        } else {
            showsError = true
        }
    }
}

extension View {
    /// Opens the private chat with the user whose id is set in `userId`, then clears it.
    func opensUserChat(_ userId: Binding<Int64?>) -> some View {
        modifier(ChatInfoUserChatOpener(userId: userId))
    }
}
