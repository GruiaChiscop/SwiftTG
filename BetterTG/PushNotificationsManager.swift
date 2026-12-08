// PushNotificationsManager.swift

import UIKit
import UserNotifications

@MainActor final class PushNotificationsManager {
    // MARK: Lifecycle

    private init() {}

    // MARK: Internal

    static let shared = PushNotificationsManager()

    /// Registers every account's client for pushes, so all accounts keep getting notifications.
    func start() {
        isStarted = true
        for account in TelegramAccounts.shared.accounts {
            accountDidAppear(account.id)
        }
    }

    func accountDidAppear(_ accountId: UUID) {
        guard isStarted, registrations[accountId] == nil,
              let service = TDLib.shared.session(for: accountId)
        else { return }
        let registration = TelegramApplePushRegistration(service: service, isAppSandbox: Self.isAppSandbox)
        registrations[accountId] = registration
        registration.start()
        if let deviceToken {
            registration.didRegister(deviceToken: deviceToken)
        }
    }

    func accountDidDisappear(_ accountId: UUID) {
        registrations.removeValue(forKey: accountId)?.stop()
    }

    /// Must run on every launch while signed in: iOS only delivers the APNs device token to
    /// `AppDelegate.didRegisterForRemoteNotificationsWithDeviceToken` in response to this call, and
    /// that callback is the only place `TelegramApplePushRegistration` learns the token it hands to
    /// TDLib's `registerDevice`. It never prompts - that's `requestAuthorization()` - so calling it
    /// regardless of authorization status is both safe and required.
    func registerForRemoteNotifications() {
        UIApplication.shared.registerForRemoteNotifications()
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await notificationCenter.notificationSettings().authorizationStatus
    }

    @discardableResult func requestAuthorization() async -> Bool {
        let granted = await (try? notificationCenter.requestAuthorization(
            options: [.alert, .badge, .sound],
        )) == true
        guard granted else { return false }
        UIApplication.shared.registerForRemoteNotifications()
        return true
    }

    func didRegister(deviceToken: Data) {
        self.deviceToken = deviceToken
        for registration in registrations.values {
            registration.didRegister(deviceToken: deviceToken)
        }
    }

    func didFailToRegister(error: any Swift.Error) {
        print("APNs registration failed: \(error.localizedDescription)")
    }

    func process(userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        do {
            // Handed to the active account's client until pushes are routed by receiver id.
            guard let registration = registrations[TDLib.shared.currentActiveAccountId] else { return .noData }
            try await registration.process(userInfo: userInfo)
            return .newData
        } catch {
            print("TDLib push processing failed: \(error.localizedDescription)")
            return .failed
        }
    }

    // MARK: Private

    private static var isAppSandbox: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    private let notificationCenter = UNUserNotificationCenter.current()
    private var registrations = [UUID: TelegramApplePushRegistration]()
    private var deviceToken: Data?
    private var isStarted = false
}
