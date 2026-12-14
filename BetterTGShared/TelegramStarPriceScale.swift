// TelegramStarPriceScale.swift

import Foundation
@preconcurrency import TDLibKit

/// Telegram's price slider for paid messages (`MessagePriceItem`): 1000 positions spread over
/// logarithmic steps up to the maximum, and the estimate in dollars.
enum TelegramStarPriceScale {
    // MARK: Internal

    /// The slider's last position.
    static let maximumPosition = 999

    /// The slider position for a price.
    static func position(for starCount: Int64, maximum: Int64) -> Int {
        let steps = steps(maximum: Int(maximum))
        let value = Int(starCount)
        guard let first = steps.first, let last = steps.last, value >= first, value <= last else { return 0 }
        for i in 0..<steps.count - 1 where value >= steps[i] && value <= steps[i + 1] {
            let fraction = Float(value - steps[i]) / Float(steps[i + 1] - steps[i])
            let stepSize = Float(maximumPosition) / Float(steps.count - 1)
            return Int(Float(i) * stepSize) + Int(fraction * stepSize)
        }
        return maximumPosition
    }

    /// The price for a slider position.
    static func starCount(at position: Int, maximum: Int64) -> Int64 {
        let steps = steps(maximum: Int(maximum))
        guard position >= 0, position <= maximumPosition else { return Int64(steps[0]) }
        let scaled = Float(position) / Float(maximumPosition) * Float(steps.count - 1)
        let index = Int(scaled)
        guard index < steps.count - 1 else { return Int64(steps[steps.count - 1]) }
        let fraction = scaled - Float(index)
        return Int64(steps[index] + Int(fraction * Float(steps[index + 1] - steps[index])))
    }

    /// Telegram's dollar estimate, like "$0.65", from the server's `stars_usd_withdraw_rate_x1000`.
    static func dollarEstimate(_ starCount: Int64, rateX1000: Double) -> String {
        let dollars = Double(starCount) * rateX1000 / 1000 / 100
        return "$" + dollars.formatted(.number.precision(.fractionLength(2)))
    }

    /// The server's `stars_usd_withdraw_rate_x1000`, if it sent one.
    static func dollarRate(service: any TelegramService) async -> Double? {
        guard case .jsonValueObject(let config) = try? await service.getApplicationConfig(),
              case .jsonValueNumber(let value) = config.members
                .first(where: { $0.key == "stars_usd_withdraw_rate_x1000" })?
                .value
        else { return nil }
        return value.value
    }

    // MARK: Private

    private static func steps(maximum: Int) -> [Int] {
        var steps = [0, 10, 50, 100, 500, 1000, 2000, 5000, 7500, 10000]
        steps.removeAll { $0 >= maximum }
        steps.append(maximum)
        return steps
    }
}
