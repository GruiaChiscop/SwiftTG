// ChatInfoBroadcastGroupSection.swift

import SwiftUI

/// Telegram's Broadcast Group section on a large group's Permissions screen: what broadcast groups
/// are, then a confirmation before converting.
struct ChatInfoBroadcastGroupSection: View {
    // MARK: Internal

    let settings: TelegramGroupPaidMessages
    let onConverted: () -> Void
    let onError: (String) -> Void

    var body: some View {
        Section {
            Button(.broadcastGroupConvert) { showsIntro = true }
        } header: {
            Text(.broadcastGroupHeader)
        } footer: {
            Text(.broadcastGroupFooter(settings.memberLimit.formatted()))
        }
        .alert(Text(.broadcastGroupIntroTitle), isPresented: $showsIntro) {
            Button(.broadcastGroupConvert) { showsConfirmation = true }
            Button(.broadcastGroupLeave, role: .cancel) {}
        } message: {
            Text(.broadcastGroupIntroMessage)
        }
        .alert(Text(.broadcastGroupConfirmTitle), isPresented: $showsConfirmation) {
            Button(.broadcastGroupConfirmConvert, role: .destructive) { convert() }
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(.broadcastGroupConfirmMessage)
        }
    }

    // MARK: Private

    @State private var showsIntro = false
    @State private var showsConfirmation = false

    private func convert() {
        Task {
            do {
                try await settings.convertToBroadcastGroup()
                onConverted()
            } catch {
                onError(telegramErrorDescription(error))
            }
        }
    }
}
