// TelegramApplePushRegistration.swift

import Combine
import Foundation
import TDLibKit

@MainActor final class TelegramApplePushRegistration {
    // MARK: Lifecycle

    init(service: any TelegramService, isAppSandbox: Bool) {
        self.service = service
        self.isAppSandbox = isAppSandbox
    }

    // MARK: Internal

    func start() {
        guard !isStarted else { return }
        isStarted = true
        observeAuthorizationState()
    }

    func stop() {
        isStarted = false
        authorizationSubscription?.cancel()
        authorizationSubscription = nil
        registrationTask?.cancel()
        registrationTask = nil
        isTelegramReady = false
    }

    func replaceService(_ service: any TelegramService) {
        authorizationSubscription?.cancel()
        registrationTask?.cancel()
        registrationTask = nil
        self.service = service
        serviceGeneration &+= 1
        isTelegramReady = false
        registeredToken = nil
        if isStarted {
            observeAuthorizationState()
        }
    }

    func didRegister(deviceToken: Data) {
        apnsToken = deviceToken.map { String(format: "%02x", $0) }.joined()
        registerTokenIfPossible()
    }

    /// The other accounts logged in on this device. Telegram then tags each push with the account
    /// it is for (`getPushReceiverId`), so several accounts can share one device token.
    func updateOtherUserIds(_ userIds: [Int64]) {
        let userIds = userIds.sorted()
        guard userIds != otherUserIds else { return }
        otherUserIds = userIds
        serviceGeneration &+= 1
        registrationTask?.cancel()
        registrationTask = nil
        registeredToken = nil
        registerTokenIfPossible()
    }

    func process(userInfo: [AnyHashable: Any]) async throws {
        guard let json = Self.payloadJSON(from: userInfo) else {
            throw PushError.invalidPayload
        }
        _ = try await service.processPushNotification(payload: json)
    }

    /// The push as TDLib's push functions expect it.
    static func payloadJSON(from userInfo: [AnyHashable: Any]) -> String? {
        let payload = userInfo.reduce(into: [String: Any]()) { result, item in
            guard let key = item.key as? String else { return }
            result[key] = item.value
        }
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload)
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: Private

    private enum PushError: Swift.Error {
        case invalidPayload
    }

    private var service: any TelegramService
    private let isAppSandbox: Bool
    private var apnsToken: String?
    private var authorizationSubscription: AnyCancellable?
    private var isStarted = false
    private var isTelegramReady = false
    private var registeredToken: String?
    private var registrationTask: Task<Void, Never>?
    private var serviceGeneration: UInt64 = 0
    private var otherUserIds = [Int64]()

    private func observeAuthorizationState() {
        authorizationSubscription = service.authorizationStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self else { return }
                if case .authorizationStateReady = state {
                    isTelegramReady = true
                    registerTokenIfPossible()
                } else if isTelegramReady {
                    isTelegramReady = false
                    serviceGeneration &+= 1
                    registeredToken = nil
                    registrationTask?.cancel()
                    registrationTask = nil
                }
            }
    }

    private func registerTokenIfPossible() {
        guard isTelegramReady,
              let apnsToken,
              registeredToken != apnsToken,
              registrationTask == nil
        else { return }

        let service = service
        let generation = serviceGeneration
        let isAppSandbox = isAppSandbox
        let otherUserIds = otherUserIds
        registrationTask = Task { [weak self] in
            defer {
                if self?.serviceGeneration == generation {
                    self?.registrationTask = nil
                }
            }
            do {
                _ = try await service.registerDevice(
                    deviceToken: .deviceTokenApplePush(.init(
                        deviceToken: apnsToken,
                        isAppSandbox: isAppSandbox,
                    )),
                    otherUserIds: otherUserIds,
                )
                guard self?.serviceGeneration == generation else { return }
                self?.registeredToken = apnsToken
            } catch {
                guard !Task.isCancelled else { return }
                print("TDLib device registration failed: \(error.localizedDescription)")
            }
        }
    }
}
