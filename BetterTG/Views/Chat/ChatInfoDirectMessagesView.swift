// ChatInfoDirectMessagesView.swift

import SwiftUI

/// Telegram's Direct Messages screen for a channel: letting people message it, the price of each
/// message, and the link to them. Like Telegram, it applies when the screen closes.
struct ChatInfoDirectMessagesView: View {
    // MARK: Internal

    let settings: TelegramChannelDirectMessages
    let onError: (String) -> Void

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(.directMessagesAllow, isOn: $settings.isEnabled)
            } header: {
                Text(.directMessagesInfo)
                    .textCase(nil)
            }
            if settings.isEnabled {
                Section {
                    ChatInfoStarPriceRows(
                        starCount: $settings.starCount,
                        maximum: settings.maximumStarCount,
                        dollarRate: settings.dollarRate,
                    )
                } header: {
                    Text(.directMessagesPrice)
                } footer: {
                    // Like Telegram, there's nothing to earn from free messages.
                    if settings.starCount > 0 {
                        Text(.directMessagesPriceFooter(settings.earningsPercent))
                    }
                }
            }
            if settings.isEnabled, let username = settings.publicUsername,
               let url = URL(string: "https://t.me/\(username)?direct")
            {
                Section {
                    Text(verbatim: "t.me/\(username)?direct")
                        .textSelection(.enabled)
                    Button(.chatEditCopyLink) {
                        UIPasteboard.general.url = url
                        toast = String(localized: .toastLinkCopied)
                    }
                    ShareLink(item: url) {
                        Text(.chatEditShareLink)
                    }
                } header: {
                    Text(.directMessagesLink)
                }
            }
        }
        .toast($toast)
        .navigationTitle(Text(.directMessagesTitle))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            Task {
                do {
                    try await settings.apply()
                } catch {
                    onError(telegramErrorDescription(error))
                }
            }
        }
    }

    // MARK: Private

    @State private var toast: String?
}
