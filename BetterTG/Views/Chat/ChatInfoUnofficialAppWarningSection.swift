// ChatInfoUnofficialAppWarningSection.swift

import SwiftUI

struct ChatInfoUnofficialAppWarningSection: View {
    let info: TelegramChatInfoData

    var body: some View {
        if info.usesUnofficialApp {
            Section {
                Label(
                    .chatInfoUnofficialAppWarning,
                    systemImage: "exclamationmark.triangle",
                )
                .foregroundStyle(.orange)
            }
        }
    }
}
