// ChatInfoChargeForMessagesSection.swift

import SwiftUI

/// Telegram's Charge for Messages switch on a group's Permissions screen, with the price per
/// message while it's on. Each change applies at once. The price field can be typed in, or adjusted
/// with VoiceOver in steps of 50 Stars, which applies once the adjusting stops.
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
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: adjust(by: Self.step)
                        case .decrement: adjust(by: -Self.step)
                        @unknown default: break
                        }
                    }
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
        // Like Telegram's slider, an adjusted price applies once it stops changing.
        .task(id: adjustedPrice) {
            guard let adjustedPrice else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self.adjustedPrice = nil
            apply(adjustedPrice)
        }
        // Leaving before then still applies it.
        .onDisappear {
            if let adjustedPrice {
                self.adjustedPrice = nil
                apply(adjustedPrice)
            }
        }
        .onChange(of: isCharging) { _, isOn in
            guard isOn != (settings.starCount > 0) else { return }
            apply(isOn ? TelegramGroupPaidMessages.defaultStarCount : 0)
        }
    }

    // MARK: Private

    private static let step: Int64 = 50

    @State private var price: Int64 = 0
    /// A price set by adjusting, until it applies.
    @State private var adjustedPrice: Int64?
    @State private var isCharging = false

    private func adjust(by delta: Int64) {
        price = min(max(1, price + delta), settings.maximumStarCount)
        adjustedPrice = price
    }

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
