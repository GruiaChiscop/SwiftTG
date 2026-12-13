// ChatInfoUserProfileOpener.swift

import SwiftUI

// MARK: - ChatInfoUserProfileOpener

/// Opens the profile of the user whose id is set, and says so when it can't.
struct ChatInfoUserProfileOpener: ViewModifier {
    // MARK: Internal

    @Binding var userId: Int64?

    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $profileChat) { customChat in
                ChatInfoProfileView(customChat: customChat)
            }
            .onChange(of: userId) { _, userId in
                guard let userId else { return }
                Task { await open(userId) }
            }
            .alert(Text(.chatInfoCantOpenChat), isPresented: $showsError) {} message: {
                Text(.chatPrivateOrUnavailable)
            }
    }

    // MARK: Private

    @State private var profileChat: CustomChat?
    @State private var showsError = false

    private func open(_ id: Int64) async {
        let customChat = await RootVM.shared.getPrivateCustomChat(userId: id)
        userId = nil
        if let customChat {
            profileChat = customChat
        } else {
            showsError = true
        }
    }
}

extension View {
    /// Opens the profile of the user whose id is set in `userId`, then clears it.
    func opensUserProfile(_ userId: Binding<Int64?>) -> some View {
        modifier(ChatInfoUserProfileOpener(userId: userId))
    }
}
