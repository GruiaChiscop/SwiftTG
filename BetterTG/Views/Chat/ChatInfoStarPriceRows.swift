// ChatInfoStarPriceRows.swift

import SwiftUI

/// Telegram's price for each paid message: a slider from free to the maximum with the price and
/// its dollar estimate, and a field for an exact price like Telegram's custom amount.
struct ChatInfoStarPriceRows: View {
    // MARK: Internal

    @Binding var starCount: Int64

    let maximum: Int64
    /// The server's `stars_usd_withdraw_rate_x1000`; no estimate without it.
    let dollarRate: Double?

    var body: some View {
        VStack(alignment: .leading) {
            // The slider reads the same, so VoiceOver skips this line.
            HStack {
                Text(priceText)
                Spacer()
                if let estimateText {
                    Text(estimateText)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityHidden(true)
            Slider(value: $position, in: 0...Double(TelegramStarPriceScale.maximumPosition), step: 1) {
                Text(.starPriceTitle)
            }
            .labelsHidden()
            .accessibilityValue(accessibilityValue)
        }
        TextField(value: $starCount, format: .number) {
            Text(.starPriceCustom)
        }
        .keyboardType(.numberPad)
        .onAppear { position = Self.position(for: starCount, maximum: maximum) }
        .onChange(of: position) { _, value in
            // Only a moved slider sets the price, so a typed or saved price isn't rounded.
            if value != Self.position(for: starCount, maximum: maximum) {
                starCount = TelegramStarPriceScale.starCount(at: Int(value), maximum: maximum)
            }
        }
        .onChange(of: starCount) { _, value in
            if value > maximum {
                starCount = maximum
            } else if TelegramStarPriceScale.starCount(at: Int(position), maximum: maximum) != value {
                // A price typed in moves the slider to it.
                position = Self.position(for: value, maximum: maximum)
            }
        }
    }

    // MARK: Private

    @State private var position = 0.0

    private var priceText: String {
        starCount == 0 ? String(localized: .starPriceFree) : String(localized: .starPriceStars(Int(starCount)))
    }

    private var estimateText: String? {
        guard starCount > 0, let dollarRate else { return nil }
        return String(localized: .starPriceEstimate(TelegramStarPriceScale.dollarEstimate(
            starCount,
            rateX1000: dollarRate,
        )))
    }

    private var accessibilityValue: String {
        guard let estimateText else { return priceText }
        return String(localized: .starPriceWithEstimate(priceText, estimateText))
    }

    private static func position(for starCount: Int64, maximum: Int64) -> Double {
        Double(TelegramStarPriceScale.position(for: starCount, maximum: maximum))
    }
}
