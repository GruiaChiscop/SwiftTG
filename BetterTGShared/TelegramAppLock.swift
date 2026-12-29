// TelegramAppLock.swift

import LocalAuthentication
import Observation
import SwiftUI

// MARK: - TelegramAppLockDelay

enum TelegramAppLockDelay: Int, CaseIterable, Identifiable {
    case immediately = 0
    case oneMinute = 60
    case fiveMinutes = 300
    case oneHour = 3600

    // MARK: Internal

    static let defaultsKey = "BetterTG.appLock.delaySeconds"

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .immediately: String(localized: .appLockImmediately)
        case .oneMinute: String(localized: .appLockAfterOneMinute)
        case .fiveMinutes: String(localized: .appLockAfterFiveMinutes)
        case .oneHour: String(localized: .appLockAfterOneHour)
        }
    }

    var seconds: TimeInterval { TimeInterval(rawValue) }

    static func stored() -> Self {
        Self(rawValue: UserDefaults.standard.integer(forKey: defaultsKey)) ?? .immediately
    }
}

// MARK: - TelegramAppLockController

/// Deliberately holds no secret of its own - unlike Telegram-iOS's own passcode (which is always
/// required, with biometrics layered on top only as a shortcut), this gates the app entirely
/// through `LAContext`'s `.deviceOwnerAuthentication` policy: Face ID/Touch ID first, falling
/// back to the device's own passcode automatically if biometrics fail or aren't available. No
/// app-specific code is ever stored - the user's device lock is the whole mechanism.
@MainActor
@Observable final class TelegramAppLockController {
    // MARK: Lifecycle

    private init() {
        // The app starts locked: a fresh launch asks just like a return from the background does.
        let isEnabled = UserDefaults.standard.bool(forKey: Self.enabledDefaultsKey)
        self.isEnabledStorage = isEnabled
        self.isLocked = isEnabled
    }

    // MARK: Internal

    static let shared = TelegramAppLockController()

    private(set) var isLocked = false

    /// Called right after `isLocked` changes, in the same turn. iOS needs that to have its lock
    /// screen up before the system takes the app switcher snapshot.
    @ObservationIgnored var onLockChange: (@MainActor () -> Void)?

    /// Reads a stored property rather than `UserDefaults` directly, so that views showing this
    /// setting update as soon as it changes. Can't be changed while the app is locked.
    var isEnabled: Bool {
        get { isEnabledStorage }
        set {
            guard !isLocked else { return }
            isEnabledStorage = newValue
            UserDefaults.standard.set(newValue, forKey: Self.enabledDefaultsKey)
        }
    }

    var canUseDeviceAuthentication: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    var biometryType: LABiometryType {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        return context.biometryType
    }

    /// Call when the app is about to leave the foreground.
    func noteDidEnterBackground() {
        // On the Mac the unlock prompt itself makes the app inactive. Ignoring that while locked
        // keeps a successful unlock from being followed by another lock.
        guard isEnabled, !isLocked else { return }
        backgroundedAt = .now
    }

    /// Locks right away when Auto-Lock is set to Immediately, instead of on the way back in.
    func lockIfAutoLockIsImmediate() {
        guard isEnabled, TelegramAppLockDelay.stored() == .immediately else { return }
        setLocked(true)
    }

    /// Call when the app is about to return to the foreground. Locks immediately if the
    /// configured auto-lock delay has elapsed since backgrounding.
    func noteWillEnterForeground() {
        defer { backgroundedAt = nil }
        guard isEnabled, let backgroundedAt else { return }
        if backgroundedAt.duration(to: .now) >= .seconds(TelegramAppLockDelay.stored().seconds) {
            setLocked(true)
        }
    }

    @discardableResult func authenticate() async -> Bool {
        guard !isAuthenticating else { return false }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // Turning off the device passcode takes the passcode itself, so its owner did that.
            // With nothing left to ask for, staying locked would shut them out for good.
            guard (error as? LAError)?.code == .passcodeNotSet else { return false }
            setLocked(false)
            return true
        }
        isAuthenticating = true
        authenticationAttempt &+= 1
        let attempt = authenticationAttempt
        let success = await (try? context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: String(localized: .appLockReason),
        )) ?? false
        guard attempt == authenticationAttempt else { return false }
        isAuthenticating = false
        if success {
            setLocked(false)
        }
        return success
    }

    /// Makes a prompt that is still open count for nothing, even if its answer is already on the
    /// way. The system closes the prompt itself when the app goes to the background.
    func cancelAuthentication() {
        authenticationAttempt &+= 1
        isAuthenticating = false
    }

    // MARK: Private

    private static let enabledDefaultsKey = "BetterTG.appLock.enabled"

    private var isEnabledStorage = false
    /// `ContinuousClock` keeps running while the device sleeps and ignores changes to the date.
    private var backgroundedAt: ContinuousClock.Instant?
    private var isAuthenticating = false
    private var authenticationAttempt = 0

    private func setLocked(_ locked: Bool) {
        guard isLocked != locked else { return }
        isLocked = locked
        onLockChange?()
    }
}

extension LABiometryType {
    var displayName: String? {
        switch self {
        case .faceID: "Face ID"
        case .touchID: "Touch ID"
        case .opticID: "Optic ID"
        case .none: nil
        @unknown default: nil
        }
    }
}

// MARK: - TelegramAppLockOverlay

/// Overlay that covers the Mac app's window whenever the app lock is engaged. Attach with
/// `.appLockOverlay()` at the root of the window content. The iOS app shows the same view in a
/// window of its own instead, see `AppLockWindowPresenter`.
struct TelegramAppLockOverlay: ViewModifier {
    @Bindable var controller: TelegramAppLockController

    func body(content: Content) -> some View {
        content
            .disabled(controller.isLocked)
            .accessibilityHidden(controller.isLocked)
            .overlay {
                if controller.isLocked {
                    TelegramAppLockView(controller: controller)
                        .transition(.opacity)
                }
            }
    }
}

extension View {
    func appLockOverlay(controller: TelegramAppLockController = .shared) -> some View {
        modifier(TelegramAppLockOverlay(controller: controller))
    }
}

// MARK: - TelegramAppLockView

struct TelegramAppLockView: View {
    // MARK: Internal

    @Bindable var controller: TelegramAppLockController

    /// Off where something else decides when to show the prompt.
    var authenticatesOnAppear = true

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: lockIconName)
                .font(.system(size: 44))
                .foregroundStyle(.secondary)

            Text(.appLockLocked)
                .font(.title2.bold())

            if let biometryName = controller.biometryType.displayName {
                Text(.appLockUseBiometry(biometryName))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            Button(.appLockUnlock) {
                Task { await controller.authenticate() }
            }
            .buttonStyle(.borderedProminent)

            Spacer()
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .task {
            guard authenticatesOnAppear else { return }
            _ = await controller.authenticate()
        }
    }

    // MARK: Private

    private var lockIconName: String {
        switch controller.biometryType {
        case .faceID: "faceid"
        case .touchID: "touchid"
        default: "lock.fill"
        }
    }
}

// MARK: - TelegramAppLockSettingsView

struct TelegramAppLockSettingsView: View {
    // MARK: Internal

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: .appLockRequire(unlockMethodName)), isOn: Binding(
                    get: { controller.isEnabled },
                    set: { controller.isEnabled = $0 },
                ))
                .disabled(!controller.canUseDeviceAuthentication)
            } footer: {
                if !controller.canUseDeviceAuthentication {
                    Text(.appLockNoPasscode)
                } else {
                    Text(.appLockFooter(unlockMethodName))
                }
            }

            if controller.isEnabled {
                Section {
                    Picker(String(localized: .appLockAutoLock), selection: $autoLockDelay) {
                        ForEach(TelegramAppLockDelay.allCases) { delay in
                            Text(delay.title).tag(delay.rawValue)
                        }
                    }
                }
            }
        }
        .navigationTitle(Text(.privacyAppLock))
        .onChange(of: autoLockDelay) { _, newValue in
            UserDefaults.standard.set(newValue, forKey: TelegramAppLockDelay.defaultsKey)
        }
    }

    // MARK: Private

    @State private var autoLockDelay = TelegramAppLockDelay.stored().rawValue
    @State private var controller = TelegramAppLockController.shared

    private var unlockMethodName: String {
        controller.biometryType.displayName ?? String(localized: .appLockDevicePasscode)
    }
}
