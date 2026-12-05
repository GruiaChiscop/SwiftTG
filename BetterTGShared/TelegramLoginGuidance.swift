// TelegramLoginGuidance.swift

import Foundation
import TDLibKit

enum TelegramLoginGuidance {
    static var smsWarning: String { String(localized: .loginSMSWarning) }

    static func errorDescription(_ error: Swift.Error) -> String {
        guard let error = error as? TDLibKit.Error else {
            return error.localizedDescription
        }

        switch error.message.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "PHONE_NUMBER_INVALID":
            return String(localized: .loginErrorPhoneInvalid)
        case "PHONE_CODE_EMPTY":
            return String(localized: .loginErrorCodeEmpty)
        case "PHONE_CODE_INVALID":
            return String(localized: .loginErrorCodeInvalid)
        case "PHONE_CODE_EXPIRED":
            return String(localized: .loginErrorCodeExpired)
        case "PASSWORD_HASH_INVALID":
            return String(localized: .loginErrorPasswordInvalid)
        case let message where message.hasPrefix("FLOOD_WAIT"):
            return String(localized: .loginErrorFlood)
        default:
            return telegramErrorDescription(error)
        }
    }
}
