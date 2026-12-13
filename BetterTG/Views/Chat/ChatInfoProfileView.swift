// ChatInfoProfileView.swift

import SwiftUI

/// Someone's profile opened from a list, the way Telegram opens it from member requests: the
/// chat's info screen, without opening the chat itself.
struct ChatInfoProfileView: View {
    // MARK: Lifecycle

    init(customChat: CustomChat) {
        _chatVM = State(initialValue: ChatVM(customChat: customChat))
    }

    // MARK: Internal

    var body: some View {
        ChatInfoView()
            .environment(chatVM)
    }

    // MARK: Private

    @State private var chatVM: ChatVM
}
