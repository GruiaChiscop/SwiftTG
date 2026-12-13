// ChatInfoChargeForMessagesSection.swift

import SwiftUI

/// Telegram's Charge for Messages switch on a group's Permissions screen, with the price per
/// message while it's on. Each change applies at once.
struct ChatInfoChargeForMessagesSection: View {
    // MARK: Internal

    let settings: TelegramGroupPaidMessages
    let onError: (String) -> Void

    var body: some View {
        Section {
            Toggle(.chargeForMessages, isOn: $isCharging)
            if settings.starCount > 0 {
                TextField(String(localized: .chargeForMessagesPrice), value: $price, format: .number)
                    .keyboardType(.numberPad)
                    .onSubmit { apply(price) }
                Button(.chargeForMessagesSetPrice) { apply(price) }
                    .disabled(price == settings.starCount)
            }
        } footer: {
            if settings.starCount > 0 {
                Text(.chargeForMessagesPriceFooter(settings.earningsPercent))
            } else {
                Text(.chargeForMessagesFooter)
            }
        }
        .onAppear {
            price = settings.starCount
            isCharging = settings.starCount > 0
        }
        .onChange(of: settings.starCount) { _, count in
            price = count
            isCharging = count > 0
        }
        .onChange(of: isCharging) { _, isOn in
            guard isOn != (settings.starCount > 0) else { return }
            apply(isOn ? TelegramGroupPaidMessages.defaultStarCount : 0)
        }
    }

    // MARK: Private

    @State private var price: Int64 = 0
    @State private var isCharging = false

    private func apply(_ count: Int64) {
        Task {
            do {
                try await settings.setStarCount(count)
            } catch {
                onError(telegramErrorDescription(error))
            }
        }
    }
}
