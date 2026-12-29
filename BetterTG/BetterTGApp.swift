// BetterTGApp.swift

import AVKit
import Intents
import SwiftUI
import TDLibKit
import UserNotifications

// MARK: - BetterTGApp

@main struct BetterTGApp: App {
    // MARK: Lifecycle

    init() {
        guard !Utils.isRunningTests else { return }
        TDLib.shared.startTdLibUpdateHandler()
        TelegramAccounts.shared.start()

        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
//        UINavigationBar.appearance().compactAppearance = appearance
//        UINavigationBar.appearance().standardAppearance = appearance
//        UINavigationBar.appearance().compactScrollEdgeAppearance = appearance
    }

    // MARK: Internal

    @UIApplicationDelegateAdaptor var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            // The test bundle needs BetterTG.app as its host process just to link against the
            // app's own symbols (see `Utils.isRunningTests`) - it never wants the real app to
            // actually run, which would otherwise stand up a live TDLib client via `RootVM.shared`.
            if Utils.isRunningTests {
                EmptyView()
            } else {
                AccountRootView()
                    .telegramAppearance()
                    // Handles both the Share Extension's `swifttg://share?id=<uuid>` hand-off
                    // (covers both a cold launch and an already-running app, unlike the
                    // hand-rolled `UIWindowSceneDelegate` this replaced, which turned out to never
                    // actually get invoked in practice) and any `tg:`/`t.me` deep link the app is
                    // opened with directly (a share-sheet "Open in SwiftTG", a Shortcut, etc.).
                    .onOpenURL { url in
                        if url.scheme == "swifttg" {
                            RootVM.shared.handleShareURL(url)
                        } else {
                            RootVM.shared.handleDeepLink(url)
                        }
                    }
                    .onContinueUserActivity(NSStringFromClass(INStartCallIntent.self)) { userActivity in
                        _ = handleStartCallActivity(userActivity)
                    }
                    .onContinueUserActivity(legacyStartCallActivityType) { userActivity in
                        _ = handleStartCallActivity(userActivity)
                    }
            }
        }
        // Belt-and-suspenders for the share hand-off: `.authorizationStateReady` (RootVM's other
        // trigger for processPendingShareRequests) only fires once per TDLib session, the first
        // time it authenticates - if the app was merely backgrounded (not force-quit) between two
        // shares, it never fires again, so a share made while backgrounded would sit unprocessed
        // until the next real cold launch. Retrying on every foreground transition closes that gap
        // regardless of whether the extension's own `open(url:)` hand-off actually landed.
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                TelegramCallSession.shared.restoreCallViewFromPictureInPictureIfNeeded()
                RootVM.shared.noteAppBecameActive()
                RootVM.shared.updateOnlinePresence(active: true)
                Task { await RootVM.shared.processPendingShareRequests() }
            case .background:
                RootVM.shared.updateOnlinePresence(active: false)
            case .inactive:
                break
            @unknown default:
                break
            }
        }
    }

    // MARK: Private

    @Environment(\.scenePhase) private var scenePhase
}

// MARK: - Start-call Activity

private let legacyStartCallActivityType = "INStartAudioCallIntent"

@MainActor private func handleStartCallActivity(_ userActivity: NSUserActivity) -> Bool {
    guard let intent = userActivity.interaction?.intent else {
        log("[CallKit] received user activity type=\(userActivity.activityType) without an intent")
        return false
    }
    let intentType = String(describing: type(of: intent))
    log("[CallKit] received user activity type=\(userActivity.activityType) intent=\(intentType)")

    let contacts: [INPerson]?
    let isVideo: Bool
    if let intent = intent as? INStartCallIntent {
        contacts = intent.contacts
        isVideo = intent.callCapability == .videoCall
    } else if userActivity.activityType == legacyStartCallActivityType
        || intentType == legacyStartCallActivityType
    {
        let contactsSelector = NSSelectorFromString("contacts")
        guard intent.responds(to: contactsSelector) else {
            log("[CallKit] legacy start-call intent does not expose contacts")
            return false
        }
        contacts = intent.value(forKey: "contacts") as? [INPerson]
        isVideo = false
    } else {
        log("[CallKit] unsupported start-call intent type=\(intentType)")
        return false
    }
    return CallKitManager.shared.startOutgoingCall(from: contacts, isVideo: isVideo)
}

// MARK: - AppDelegate

@MainActor final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    // MARK: Internal

    func application(
        _: UIApplication,
        didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil,
    ) -> Bool {
        guard !Utils.isRunningTests else { return true }
        AppLockWindowPresenter.shared.start()
        UNUserNotificationCenter.current().delegate = self
        Self.registerNotificationCategories()
        // Cheap to call again on any defaults change (just updates the registered category set) -
        // simplest way for the "Display Names on Lockscreen" settings toggle (a plain @AppStorage
        // Bool in a different module) to take effect without a direct cross-module call.
        userDefaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main,
        ) { _ in
            Task { @MainActor in Self.registerNotificationCategories() }
        }
        PushNotificationsManager.shared.start()
        CallKitManager.shared.start()
        VoipPushManager.shared.start()
        return true
    }

    func application(
        _: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data,
    ) {
        PushNotificationsManager.shared.didRegister(deviceToken: deviceToken)
    }

    func application(
        _: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: any Swift.Error,
    ) {
        PushNotificationsManager.shared.didFailToRegister(error: error)
    }

    func application(
        _: UIApplication,
        supportedInterfaceOrientationsFor _: UIWindow?,
    ) -> UIInterfaceOrientationMask {
        CallOrientationController.supportedOrientations
    }

    func application(
        _: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void,
    ) {
        Task { @MainActor in
            let result = await PushNotificationsManager.shared.process(userInfo: userInfo)
            completionHandler(result)
        }
    }

    /// `willPresent` only ever fires while the app is genuinely foregrounded - a backgrounded or
    /// killed app never reaches this delegate method at all, so the raw system push (pre-rendered
    /// server-side, since there's no live TDLib connection to consult in that state) still shows
    /// exactly as before. While foregrounded, TDLib *is* alive and already knows which chat is open
    /// and what's actually still unread - `RootVM.handleNotificationGroupUpdate` uses that to decide
    /// whether to show the app's own in-app banner instead, mirroring how Telegram-iOS's own
    /// `willPresent` never calls its completion handler for the active account either.
    /// Pushes for the other logged-in accounts have no in-app banner (only the active account's
    /// TDLib notifications drive those), so they keep the system banner instead. So does every
    /// account while the app is locked, when the in-app banner is off.
    nonisolated func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void,
    ) {
        nonisolated(unsafe) let userInfo = notification.request.content.userInfo
        nonisolated(unsafe) let capturedCompletionHandler = completionHandler
        Task { @MainActor in
            let receiver = await PushNotificationsManager.shared.receivingAccount(for: userInfo)
            let isForOtherAccount = receiver.map { $0.accountId != TelegramAccounts.shared.activeAccountId } ?? false
            let usesSystemBanner = isForOtherAccount || TelegramAppLockController.shared.isLocked
            capturedCompletionHandler(usesSystemBanner ? [.banner, .list, .sound] : [])
            _ = await PushNotificationsManager.shared.process(userInfo: userInfo)
        }
    }

    nonisolated func userNotificationCenter(
        _: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void,
    ) {
        let content = response.notification.request.content
        var userInfo = content.userInfo
        if !content.threadIdentifier.isEmpty {
            userInfo["thread-id"] = content.threadIdentifier
        }
        nonisolated(unsafe) let capturedUserInfo = userInfo
        nonisolated(unsafe) let capturedResponse = response
        nonisolated(unsafe) let capturedCompletionHandler = completionHandler
        Task { @MainActor in
            let userInfo = capturedUserInfo
            let response = capturedResponse
            _ = await PushNotificationsManager.shared.process(userInfo: userInfo)
            let receiver = await PushNotificationsManager.shared.receivingAccount(for: userInfo)
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                let accounts = TelegramAccounts.shared
                if let receiver, receiver.accountId != accounts.activeAccountId {
                    accounts.switchTo(receiver.accountId)
                    // The chat belongs to the other account, so it can't open if switching failed.
                    guard accounts.activeAccountId == receiver.accountId else {
                        capturedCompletionHandler()
                        return
                    }
                }
                await RootVM.shared.openChatFromNotification(userInfo: userInfo, receiverUserId: receiver?.userId)
            } else if response.actionIdentifier == Self.replyActionIdentifier,
                      let textResponse = response as? UNTextInputNotificationResponse,
                      !textResponse.userText.isEmpty
            {
                await Self.sendReply(text: textResponse.userText, userInfo: userInfo, receiver: receiver)
            }
            capturedCompletionHandler()
        }
    }

    func application(
        _: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options _: UIScene.ConnectionOptions,
    ) -> UISceneConfiguration {
        let sceneConfig = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        sceneConfig.delegateClass = SceneDelegate.self
        return sceneConfig
    }

    func application(
        _: UIApplication,
        continue userActivity: NSUserActivity,
        restorationHandler _: @escaping ([any UIUserActivityRestoring]?) -> Void,
    ) -> Bool {
        handleStartCallActivity(userActivity)
    }

    // MARK: Private

    private var userDefaultsObserver: NSObjectProtocol?

    /// Same lookup order as `RootVM.customChat(for:)`, for an account that has no `RootVM`.
    private static func notificationChatId(
        for target: TelegramNotificationTarget,
        service: any TelegramService,
    ) async -> Int64? {
        for chatId in target.chatIds {
            if let chat = try? await service.getChat(chatId: chatId) {
                return chat.id
            }
        }
        for userId in target.userIds {
            if let chat = try? await service.createPrivateChat(force: false, userId: userId) {
                return chat.id
            }
        }
        for supergroupId in target.supergroupIds {
            if let chat = try? await service.createSupergroupChat(force: false, supergroupId: supergroupId) {
                return chat.id
            }
        }
        for basicGroupId in target.basicGroupIds + target.chatIds.filter({ $0 > 0 }) {
            if let chat = try? await service.createBasicGroupChat(basicGroupId: basicGroupId, force: false) {
                return chat.id
            }
        }
        return nil
    }

    /// The action identifier within each repliable category below - Telegram's own push payload
    /// already stamps `aps.category` with one of `repliableCategoryIdentifiers` directly (confirmed
    /// by inspecting a real payload), matching the exact identifiers Telegram-iOS itself registers
    /// in its own `AppDelegate.swift`. No Notification Service Extension is needed: we just need to
    /// register actions under the same category identifiers Telegram already sends.
    private static let replyActionIdentifier = "reply"

    /// "r" - private text message, "m" - private media, "gr" - group text, "gm" - group media.
    /// Telegram-iOS also has "c" (channel) and "t" (reaction), left unregistered here since those
    /// aren't repliable and an unregistered category identifier just shows a plain notification.
    private static let repliableCategoryIdentifiers = ["r", "m", "gr", "gm"]

    /// `.hiddenPreviewsShowTitle` keeps the sender/chat name visible on the lock screen even while
    /// iOS's own system-wide "Show Previews: When Unlocked" setting is hiding the message body -
    /// matching how WhatsApp's notifications behave there. Registering it is enough; iOS applies it
    /// to every push tagged with a matching `aps.category`, no server or payload change needed.
    private static func registerNotificationCategories() {
        let options: UNNotificationCategoryOptions = TelegramLockscreenNamePreference.isEnabled
            ? [.hiddenPreviewsShowTitle]
            : []
        let reply = UNTextInputNotificationAction(
            identifier: replyActionIdentifier,
            title: String(localized: .notificationActionReply),
            options: [],
            textInputButtonTitle: String(localized: .notificationActionSend),
            textInputPlaceholder: String(localized: .notificationActionMessagePlaceholder),
        )
        let repliableCategories = repliableCategoryIdentifiers.map { identifier in
            UNNotificationCategory(
                identifier: identifier,
                actions: [reply],
                intentIdentifiers: [],
                hiddenPreviewsBodyPlaceholder: String(localized: .notificationHiddenNewMessage),
                options: options,
            )
        }
        // "c" (channel) and "t" (reaction) aren't repliable (see `repliableCategoryIdentifiers`'s
        // comment) so they get no reply action, but should keep the same lock-screen behavior.
        let nonRepliableCategories = [
            UNNotificationCategory(
                identifier: "c",
                actions: [],
                intentIdentifiers: [],
                hiddenPreviewsBodyPlaceholder: String(localized: .notificationHiddenNewMessage),
                options: options,
            ),
            UNNotificationCategory(
                identifier: "t",
                actions: [],
                intentIdentifiers: [],
                hiddenPreviewsBodyPlaceholder: String(localized: .notificationHiddenNewReaction),
                options: options,
            ),
        ]
        UNUserNotificationCenter.current().setNotificationCategories(Set(repliableCategories + nonRepliableCategories))
    }

    /// Mirrors Telegram-iOS's own reply-from-notification flow: mark the message read as a side
    /// effect of replying (there's no separate "Mark as Read" action, matching the real app), then
    /// send the typed text as a plain message.
    /// Replies from the account the notification is for, which needn't be the active one.
    @MainActor private static func sendReply(
        text: String,
        userInfo: [AnyHashable: Any],
        receiver: (accountId: UUID, userId: Int64)?,
    ) async {
        guard let target = TelegramNotificationPayload.target(from: userInfo, receiverUserId: receiver?.userId)
        else { return }

        let service: any TelegramService
        let chatId: Int64
        if let receiver, receiver.accountId != TelegramAccounts.shared.activeAccountId {
            guard let session = TDLib.shared.session(for: receiver.accountId),
                  let resolved = await notificationChatId(for: target, service: session)
            else { return }
            service = session
            chatId = resolved
        } else {
            guard let customChat = await RootVM.shared.customChat(for: target) else { return }
            service = RootVM.shared.service
            chatId = customChat.chat.id
        }

        if let messageId = target.messageId {
            _ = try? await service.viewMessages(
                chatId: chatId,
                forceRead: true,
                messageIds: [messageId],
                source: .messageSourceChatHistory,
            )
        }

        _ = try? await TelegramMessageSending.send(
            service: service,
            chatId: chatId,
            contents: [TelegramMessageSending.textContent(FormattedText(entities: [], text: text))],
            replyTo: nil,
        )
    }
}

// MARK: - SceneDelegate

@MainActor final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(
        _ scene: UIScene,
        willConnectTo _: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions,
    ) {
        guard let scene = scene as? UIWindowScene else { return }
        Utils.screen = scene.screen
        for userActivity in connectionOptions.userActivities where handleStartCallActivity(userActivity) {
            break
        }
    }

    func scene(_: UIScene, continue userActivity: NSUserActivity) {
        _ = handleStartCallActivity(userActivity)
    }
}

// MARK: - AccountRootView

/// A new identity per account throws away every view (and its `@State`) that belonged to the
/// previous account, so nothing on screen keeps talking to the old account's client. The call
/// screen sits outside it: a call keeps going across a switch.
private struct AccountRootView: View {
    var body: some View {
        RootView()
            .id(accounts.activeAccountId)
            .callPresentation()
    }

    @State private var accounts = TelegramAccounts.shared
}
