// ChatInfoChannelSignaturesSection.swift

import SwiftUI

/// Telegram's Sign Messages and Show Authors' Profiles at the bottom of a channel's
/// Administrators list.
struct ChatInfoChannelSignaturesSection: View {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        _signatures = State(initialValue: TelegramChannelSignatures(chatId: chatId, service: service))
    }

    // MARK: Internal

    var body: some View {
        Section {
            if signatures.isAvailable {
                Toggle(.chatEditSignMessages, isOn: $signatures.signMessages)
                if signatures.signMessages {
                    Toggle(.channelShowAuthorProfiles, isOn: $signatures.showsAuthorProfiles)
                }
            }
        } footer: {
            if signatures.isAvailable, signatures.signMessages {
                Text(.channelShowAuthorProfilesFooter)
            }
        }
        .task { await signatures.load() }
        .onChange(of: signatures.signMessages) { apply() }
        .onChange(of: signatures.showsAuthorProfiles) { apply() }
        .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @State private var signatures: TelegramChannelSignatures
    @State private var errorMessage: String?
    @State private var showsError = false

    private func apply() {
        Task {
            do {
                try await signatures.apply()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
