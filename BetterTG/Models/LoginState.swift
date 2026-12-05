// LoginState.swift

enum LoginState {
    case phoneNumber, code, twoFactor, passwordRecovery, emailAddress, emailCode, registration

    // MARK: Internal

    var title: String {
        switch self {
        case .phoneNumber: String(localized: .loginStepPhoneNumber)
        case .code: String(localized: .loginStepEnterCode)
        case .twoFactor: String(localized: .loginStepPassword)
        case .passwordRecovery: String(localized: .loginStepResetPassword)
        case .emailAddress: String(localized: .loginStepAddEmail)
        case .emailCode: String(localized: .loginStepCheckEmail)
        case .registration: String(localized: .loginStepYourInfo)
        }
    }
}
