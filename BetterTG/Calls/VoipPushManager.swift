// VoipPushManager.swift

import Combine
import Foundation
import PushKit
import TDLibKit

// MARK: - VoipPushManager

/// Registers for VoIP push notifications and wakes the app for incoming calls while it's not
/// otherwise running. Separate from `PushNotificationsManager` (regular APNs) because VoIP tokens
/// are a distinct `PKPushRegistry`/TDLib device-token type, with a stricter contract: every VoIP
/// push must result in a CallKit report (`CallKitManager.reportIncomingPlaceholder()`), synchronously,
/// or the OS can kill the app and eventually revoke its VoIP push entitlement.
@MainActor final class VoipPushManager: NSObject {
    // MARK: Lifecycle

    override private init() {
        super.init()
    }

    // MARK: Internal

    static let shared = VoipPushManager()

    func start() {
        registry.delegate = self
        registry.desiredPushTypes = [.voIP]
        accountsDidChange()
    }

    /// Every logged-in account registers the one VoIP token, each naming the others' user ids, so
    /// Telegram keeps ringing all of them on this device. Call when accounts or their ids change.
    func accountsDidChange() {
        let accounts = TelegramAccounts.shared.accounts
        let accountIds = Set(accounts.map(\.id))
        for accountId in Array(registrations.keys) where !accountIds.contains(accountId) {
            registrations.removeValue(forKey: accountId)?.stop()
        }
        for account in accounts {
            if registrations[account.id] == nil, let session = TDLib.shared.session(for: account.id) {
                registrations[account.id] = makeRegistration(for: account.id, service: session)
            }
            registerTokenIfPossible(for: account.id)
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

    private let registry = PKPushRegistry(queue: .main)
    private var registrations = [UUID: AccountRegistration]()
    private var voipToken: String?

    private nonisolated static func isOngoing(_ state: CallState) -> Bool {
        switch state {
        case .callStateDiscarded, .callStateError: false
        default: true
        }
    }

    private static func currentAuthorizationIsReady(_ service: any TelegramService) async -> Bool {
        guard let state = try? await service.getAuthorizationState() else { return false }
        if case .authorizationStateReady = state {
            return true
        }
        return false
    }

    private nonisolated static func confirmsConferenceInvitation(
        _ update: Update,
        groupCallId: Int64,
        messageId: Int64,
    ) -> Bool {
        switch update {
        case .updateNewMessage(let value):
            guard case .messageGroupCall(let content) = value.message.content else { return false }
            return content.uniqueId.rawValue == groupCallId || value.message.id == messageId
        case .updateMessageContent(let value):
            return value.messageId == messageId
        case .updateDeleteMessages(let value):
            return value.messageIds.contains(messageId)
        default:
            return false
        }
    }

    /// Races the reactive `authorizationStatePublisher` against a bounded timeout, instead of
    /// polling - resolves the instant TDLib actually becomes ready (the common case takes well
    /// under a second once the session is restoring), with the timeout only as a safety bound for
    /// the rare case it doesn't. Mirrors Telegram-iOS's own VoIP push handler (`AppDelegate.swift`,
    /// `pushRegistryImpl`), which subscribes to its account-context Signal rather than sleeping.
    private func waitUntilTelegramReady(timeoutSeconds: Double) async {
        let accountId = TDLib.shared.currentActiveAccountId
        let service = TDLib.shared.service
        if registrations[accountId]?.isReady == true {
            return
        }
        if await Self.currentAuthorizationIsReady(service) {
            markReady(accountId)
            return
        }
        let becameReady = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await state in service.authorizationStatePublisher.values {
                    if case .authorizationStateReady = state {
                        return true
                    }
                }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeoutSeconds))
                return false
            }
            let result = await group.next() ?? false
            group.cancelAll()
            return result
        }
        if becameReady {
            markReady(accountId)
            return
        }
        if await Self.currentAuthorizationIsReady(service) {
            markReady(accountId)
            return
        }
        log("VoIP push: TDLib still not ready after \(timeoutSeconds)s, processing anyway")
    }

    /// The real call never comes from the push payload itself - confirmed directly in TDLib's C++
    /// source (`NotificationManager::process_push_notification_payload` unconditionally requires a
    /// `loc_key` field; phone/video call pushes only ever reach the `PHONE_CALL_`/`VIDEO_CALL_`
    /// branch when that key IS present, and even then TDLib just returns error 406 "connection to
    /// the server is required to fetch new data" - it never carries call data through the push at
    /// all). Telegram's servers send our push in the raw MTProto call shape instead (matching what a
    /// raw-MTProto client parses itself), which TDLib has no code path for, so `processPushNotification`
    /// reliably errors on it - that's expected, not a bug. The only way the real call arrives is via
    /// TDLib's live connection reconnecting and delivering `updateCall`, which `TelegramCallSession`
    /// already reports to CallKit the instant it happens via `onIncomingCall`, independent of this
    /// wait. This is purely a fallback so a placeholder doesn't ring forever if that never happens
    /// (e.g. a stale push for a call already cancelled) - mirrors Telegram-iOS's own
    /// `AppDelegate.pushRegistryImpl`, which drops its CallKit placeholder only on an explicit
    /// `.terminated` call-state signal, with no timeout at all for a real 1:1 call. We can't wait on
    /// that same signal (TDLib discards the raw payload before extracting a call id we could key off
    /// of), so this timeout has to be generous rather than absent - long enough for a real cold
    /// reconnect over a slow network, not tied to how long Telegram-iOS happens to wait.
    private func waitForCallUpdate(timeoutSeconds: Double) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                // Any account's call: `TelegramCallSession` rings for all of them.
                let calls = Publishers.MergeMany(TDLib.shared.allSessions.map(\.callPublisher))
                for await call in calls.values {
                    // `callPublisher` now delivers a call's terminal (discarded/error) state as-is,
                    // not collapsed to nil - see TelegramUpdateStore.publish - so a call that arrived
                    // and immediately ended must not be mistaken here for one still worth waiting on.
                    if let call, Self.isOngoing(call.state) {
                        return
                    }
                    if Task.isCancelled {
                        return
                    }
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeoutSeconds))
            }
            await group.next()
            group.cancelAll()
        }
    }

    /// The conference-invitation counterpart to `waitForCallUpdate`. Invitations arrive as an
    /// `updateNewMessage` carrying `messageGroupCall`, not through `callPublisher`, so this races the
    /// `updatePublisher` (delivering, changing or deleting that message - any of which hands the
    /// lifecycle to `TelegramCallSession.handleConferenceInvitationUpdate`) against the timeout. The
    /// timeout only bounds the stale-push case where the live connection never mentions the message.
    private func waitForConferenceInvitationConfirmation(
        groupCallId: Int64,
        messageId: Int64,
        timeoutSeconds: Double,
    ) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for await update in TDLib.shared.service.updatePublisher.values {
                    if Task.isCancelled {
                        return
                    }
                    if Self.confirmsConferenceInvitation(
                        update,
                        groupCallId: groupCallId,
                        messageId: messageId,
                    ) {
                        return
                    }
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeoutSeconds))
            }
            await group.next()
            group.cancelAll()
        }
    }

    private func makeRegistration(for accountId: UUID, service: any TelegramService) -> AccountRegistration {
        let registration = AccountRegistration(service: service)
        registration.authorizationSubscription = service.authorizationStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                let isReady =
                    if case .authorizationStateReady = state {
                        true
                    } else {
                        false
                    }
                guard let self, let registration = registrations[accountId] else { return }
                if !isReady, registration.isReady {
                    registration.reset()
                }
                registration.isReady = isReady
                if isReady {
                    registerTokenIfPossible(for: accountId)
                }
            }
        Task { [weak self] in
            guard await Self.currentAuthorizationIsReady(service) else { return }
            self?.markReady(accountId)
        }
        return registration
    }

    private func markReady(_ accountId: UUID) {
        guard let registration = registrations[accountId], !registration.isReady else { return }
        registration.isReady = true
        registerTokenIfPossible(for: accountId)
    }

    /// What the account should be registered with right now: the token plus the other accounts.
    private func registrationKey(for accountId: UUID) -> RegistrationKey? {
        guard let voipToken else { return nil }
        let otherUserIds = TelegramAccounts.shared.accounts
            .compactMap { $0.id == accountId ? nil : $0.userId }
            .sorted()
        return RegistrationKey(token: voipToken, otherUserIds: otherUserIds)
    }

    private func registerTokenIfPossible(for accountId: UUID) {
        guard let registration = registrations[accountId],
              registration.isReady,
              registration.task == nil,
              let key = registrationKey(for: accountId),
              registration.registeredKey != key
        else { return }
        let generation = registration.generation
        let service = registration.service
        registration.retryTask?.cancel()
        registration.retryTask = nil
        registration.task = Task { [weak self, weak registration] in
            defer {
                if let registration, registration.generation == generation {
                    registration.task = nil
                    if self?.registrationKey(for: accountId) != key {
                        self?.registerTokenIfPossible(for: accountId)
                    }
                }
            }
            do {
                // `encrypt: true` is load-bearing, not optional: TDLib only decrypts an incoming
                // VoIP push payload (NotificationManager::process_push_notification, checked
                // against td's own C++ source) if it finds a locally-registered encryption key
                // matching the push's receiver id. Without one, TDLib treats the payload as
                // already-plaintext and expects the shape a raw-MTProto client like Telegram-iOS
                // would send itself (call_id/updates/from_id, no loc_key) - which is exactly the
                // shape TDLib's own generic processPushNotification then fails to parse, since it
                // always requires loc_key. `encrypt: true` makes TDLib generate and register its
                // own key, so the server encrypts pushes into the shape TDLib actually expects.
                _ = try await service.registerDevice(
                    deviceToken: .deviceTokenApplePushVoIP(.init(
                        deviceToken: key.token,
                        encrypt: true,
                        isAppSandbox: Self.isAppSandbox,
                    )),
                    otherUserIds: key.otherUserIds,
                )
                if let registration,
                   registration.generation == generation,
                   registration.isReady,
                   self?.registrationKey(for: accountId) == key
                {
                    registration.registeredKey = key
                }
            } catch {
                guard let registration, registration.generation == generation, !Task.isCancelled else { return }
                log("VoIP device registration failed: \(error.localizedDescription)")
                self?.scheduleRegistrationRetry(for: accountId, key: key)
            }
        }
    }

    private func scheduleRegistrationRetry(for accountId: UUID, key: RegistrationKey) {
        guard let registration = registrations[accountId],
              registrationKey(for: accountId) == key,
              registration.registeredKey != key
        else { return }
        registration.retryTask?.cancel()
        registration.retryTask = Task { [weak self, weak registration] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, let registration, !Task.isCancelled, registrationKey(for: accountId) == key
            else { return }
            registration.retryTask = nil
            registerTokenIfPossible(for: accountId)
        }
    }
}

// MARK: @MainActor PKPushRegistryDelegate

extension VoipPushManager: @MainActor PKPushRegistryDelegate {
    func pushRegistry(_: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType) {
        guard type == .voIP else { return }
        let updatedToken = pushCredentials.token.map { String(format: "%02x", $0) }.joined()
        if voipToken != updatedToken {
            for registration in registrations.values {
                registration.retryTask?.cancel()
                registration.retryTask = nil
            }
        }
        voipToken = updatedToken
        for accountId in registrations.keys {
            registerTokenIfPossible(for: accountId)
        }
    }

    func pushRegistry(_: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        guard type == .voIP else { return }
        voipToken = nil
        for registration in registrations.values {
            registration.reset()
        }
    }

    func pushRegistry(
        _: PKPushRegistry,
        didReceiveIncomingPushWith payload: PKPushPayload,
        for type: PKPushType,
        completion: @escaping () -> Void,
    ) {
        guard type == .voIP else {
            completion()
            return
        }
        // Required within a very tight window of every VoIP push, well before there's time to
        // fetch the real call/caller - CallKitManager reconciles this placeholder with the real
        // call once TDLib's own updateCall arrives from processing the push below.
        let userInfo = payload.dictionaryPayload
        let didReportPlaceholder = CallKitManager.shared.reportIncomingPlaceholder(
            callUniqueId: Self.callUniqueId(from: userInfo),
            userId: Self.int64Value(userInfo["from_id"]),
            displayName: userInfo["from_title"] as? String,
        )
        let conferenceInvitation = Self.conferenceInvitation(from: userInfo)
        if let conferenceInvitation {
            TelegramCallSession.shared.receiveConferenceInvitationPayload(
                chatId: conferenceInvitation.inviterUserId,
                messageId: conferenceInvitation.messageId,
                uniqueId: conferenceInvitation.groupCallId,
                inviterUserId: conferenceInvitation.inviterUserId,
                displayTitle: conferenceInvitation.displayTitle,
                isVideo: conferenceInvitation.isVideo,
            )
        }
        // PushKit only requires that CallKit has been reported synchronously. Network/TDLib work
        // must not hold the system completion handler for several seconds.
        completion()

        Task { [weak self] in
            // A VoIP push can wake the app from a cold launch, before TDLib has finished restoring
            // its session - wait for that first, in case processPushNotification needs it (its own
            // doc comment says it can be called before authorization, so this may not be the actual
            // failure cause; kept as a no-cost precaution while the real cause is still open).
            await self?.waitUntilTelegramReady(timeoutSeconds: 8)
            let jsonPayload: String
            do {
                jsonPayload = try Self.jsonPayload(from: userInfo)
            } catch {
                log("VoIP push processing failed: \(error)")
                return
            }
            log("VoIP push received; asking TDLib to reconnect/process it")
            // The encrypted push only says which account it is for once decrypted, so every
            // account gets it: the right one reconnects, the others just fail to decrypt it.
            await withTaskGroup(of: Void.self) { group in
                for session in TDLib.shared.allSessions {
                    group.addTask {
                        do {
                            // Reliably fails for call pushes - see the doc comment on
                            // `waitForCallUpdate` for why that's expected. Still worth calling:
                            // TDLib's own C++ handling forces its connection online as a side
                            // effect of this call, before the parse even fails.
                            _ = try await session.processPushNotification(payload: jsonPayload)
                        } catch let error as TDLibKit.Error {
                            // `TDLibKit.Error` isn't `LocalizedError`, so `.localizedDescription`
                            // always prints the generic "(TDLibKit.Error error 1.)" bridging
                            // fallback - read the fields directly instead.
                            log(
                                "VoIP push processing failed (expected for call pushes): code=\(error.code) message=\(error.message)",
                            )
                        } catch {
                            log("VoIP push processing failed: \(error)")
                        }
                    }
                }
            }
            if let conferenceInvitation {
                // A conference invitation reaches the app as an `updateNewMessage`, not through
                // `callPublisher`. Wait (bounded) for TDLib's live connection to deliver or retire
                // that message; if it never does - a stale push for an invitation the server already
                // retired - `endConferenceInvitationIfUnconfirmed` stops the ring.
                await self?.waitForConferenceInvitationConfirmation(
                    groupCallId: conferenceInvitation.groupCallId,
                    messageId: conferenceInvitation.messageId,
                    timeoutSeconds: 30,
                )
                TelegramCallSession.shared.endConferenceInvitationIfUnconfirmed(
                    uniqueId: conferenceInvitation.groupCallId,
                )
            } else if didReportPlaceholder {
                await self?.waitForCallUpdate(timeoutSeconds: 25)
                CallKitManager.shared.endPlaceholderIfStillPending()
            }
        }
    }

    private static func callUniqueId(from userInfo: [AnyHashable: Any]) -> Int64? {
        int64Value(userInfo["call_id"]) ?? int64Value(userInfo["group_call_id"])
    }

    private static func conferenceInvitation(
        from userInfo: [AnyHashable: Any],
    ) -> ConferenceInvitationPayload? {
        guard let inviterUserId = int64Value(userInfo["from_id"]),
              let groupCallId = int64Value(userInfo["group_call_id"]),
              let serverMessageId = int64Value(userInfo["msg_id"]),
              serverMessageId > 0
        else { return nil }
        return ConferenceInvitationPayload(
            inviterUserId: inviterUserId,
            groupCallId: groupCallId,
            // The VoIP payload carries a raw MTProto server message id. TDLib's
            // `declineGroupCallInvitation` / `inputGroupCallMessage` expect a TDLib message id, which
            // is the server id shifted left by `MessageId::SERVER_ID_SHIFT` (20). The in-app
            // `updateNewMessage` path already delivers this shifted form via `message.id`.
            messageId: serverMessageId << 20,
            displayTitle: userInfo["from_title"] as? String,
            isVideo: boolValue(userInfo["video"]),
        )
    }

    private static func int64Value(_ value: Any?) -> Int64? {
        if let value = value as? String {
            return Int64(value)
        }
        return (value as? NSNumber)?.int64Value
    }

    private static func boolValue(_ value: Any?) -> Bool {
        if let value = value as? Bool {
            return value
        }
        if let value = value as? String {
            return value == "1" || value.caseInsensitiveCompare("true") == .orderedSame
        }
        return (value as? NSNumber)?.boolValue ?? false
    }

    private static func jsonPayload(from userInfo: [AnyHashable: Any]) throws -> String {
        let payload = userInfo.reduce(into: [String: Any]()) { result, item in
            guard let key = item.key as? String else { return }
            result[key] = item.value
        }
        guard JSONSerialization.isValidJSONObject(payload) else {
            throw VoipPushError.invalidPayload
        }
        let data = try JSONSerialization.data(withJSONObject: payload)
        guard let json = String(data: data, encoding: .utf8) else {
            throw VoipPushError.invalidPayload
        }
        return json
    }
}

// MARK: - RegistrationKey

private struct RegistrationKey: Equatable {
    let token: String
    let otherUserIds: [Int64]
}

// MARK: - AccountRegistration

/// One account's VoIP registration state.
@MainActor private final class AccountRegistration {
    // MARK: Lifecycle

    init(service: any TelegramService) {
        self.service = service
    }

    // MARK: Internal

    let service: any TelegramService
    var authorizationSubscription: AnyCancellable?
    var isReady = false
    var registeredKey: RegistrationKey?
    var generation: UInt64 = 0
    var task: Task<Void, Never>?
    var retryTask: Task<Void, Never>?

    func reset() {
        generation &+= 1
        registeredKey = nil
        task?.cancel()
        task = nil
        retryTask?.cancel()
        retryTask = nil
    }

    func stop() {
        authorizationSubscription?.cancel()
        authorizationSubscription = nil
        reset()
    }
}

// MARK: - ConferenceInvitationPayload

private struct ConferenceInvitationPayload {
    let inviterUserId: Int64
    let groupCallId: Int64
    let messageId: Int64
    let displayTitle: String?
    let isVideo: Bool
}

// MARK: - VoipPushError

private enum VoipPushError: Swift.Error {
    case invalidPayload
}
