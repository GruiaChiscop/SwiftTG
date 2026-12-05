// RootView.swift

import SwiftUI
import UIKit

struct RootView: View {
    // MARK: Internal

    var body: some View {
        ZStack {
            if rootVM.loggedIn {
                // The bars sit below `MainView` in a stack rather than as a `safeAreaInset`: the
                // `TabView` ignored the inset and kept running under them, so pushed screens didn't
                // make room (composer hidden under the player) and its UIKit views sat on top of
                // the bars for VoiceOver touch exploration, which never landed on the player.
                VStack(spacing: 0) {
                    MainView()
                    TelegramLiveLocationBar()
                    TelegramAudioPlayerBar()
                    TelegramVoiceNotePlayerBar()
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    TelegramCallBar()
                }
                .overlay(alignment: .top) {
                    VStack(spacing: 8) {
                        if let unconfirmedSession = rootVM.unconfirmedSession,
                           RootVM.deviceSessionId(unconfirmedSession) != nil
                        {
                            TelegramUnconfirmedSessionBannerView(
                                session: unconfirmedSession,
                                isProcessing: rootVM.isProcessingUnconfirmedSession,
                                onConfirm: { rootVM.confirmUnconfirmedSession() },
                                onDeny: { rootVM.denyUnconfirmedSession() },
                            )
                        }
                        TelegramInAppNotificationBannerView()
                    }
                }
                .animation(.default, value: rootVM.inAppNotificationBanner)
                    .animation(.default, value: rootVM.unconfirmedSession)
            } else {
                LoginView()
            }
        }
        .transition(.opacity)
        .overlay {
            if callSession.callRatingSuccessToken != nil {
                CallFeedbackSuccessView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: callSession.callRatingSuccessToken)
        .task(id: callSession.callRatingSuccessToken) {
            await presentCallRatingSuccessIfNeeded()
        }
        .task(id: rootVM.loggedIn) {
            guard rootVM.loggedIn else { return }
            PushNotificationsManager.shared.registerForRemoteNotifications()
            // A fresh TDLib client starts in the power-saving (offline) mode; assert online here so
            // peer presence updates start streaming without waiting for a scenePhase transition.
            // Login can finish while the app is backgrounded, so preserve the actual scene state.
            rootVM.updateOnlinePresence(active: scenePhase == .active)
            await TelegramKeepMediaPolicy.applyStoredPolicy(service: TDLib.shared.service)
            await TelegramAutoDownloadStore.applyStored(service: TDLib.shared.service)
            // Prompt for notifications, then contacts, directly after login - matches
            // Telegram-iOS's own post-login `DeviceAccess.authorizeAccess` sequence. Contacts
            // sync stays gated on the user's Data & Privacy toggle so an explicit opt-out sticks.
            await PushNotificationsManager.shared.requestAuthorization()
            if TelegramContactsSyncPreference.isEnabled {
                await PermissionsManager.shared.requestAndSyncContacts()
            }
        }
        // Applies everywhere in the subtree - link taps in message text, chat bios, link
        // previews, etc. - so `t.me`/`telegram.me`/`tg:` links resolve in-app instead of always
        // bouncing to Safari. Anything else follows the user's "Open Links In" choice.
        .environment(\.openURL, OpenURLAction { url in
            guard TelegramDeepLink.isTelegramLink(url) else {
                switch TelegramOpenLinksSettings.preference {
                case .inApp:
                    inAppBrowserURL = url
                    return .handled
                case let preference:
                    guard let externalURL = preference.externalURL(for: url),
                          UIApplication.shared.canOpenURL(externalURL)
                    else { return .systemAction }
                    UIApplication.shared.open(externalURL)
                    return .handled
                }
            }
            rootVM.handleDeepLink(url)
            return .handled
        })
        .sheet(isPresented: Binding(
            get: { inAppBrowserURL != nil },
            set: { isPresented in
                if !isPresented { inAppBrowserURL = nil }
            },
        )) {
            if let inAppBrowserURL {
                SafariView(url: inAppBrowserURL)
                    .ignoresSafeArea()
            }
        }
        .alert(
            Text(.rootJoinChat),
            isPresented: Binding(
                get: { rootVM.pendingDeepLinkJoin != nil },
                set: { isPresented in
                    if !isPresented {
                        rootVM.pendingDeepLinkJoin = nil
                    }
                },
            ),
            presenting: rootVM.pendingDeepLinkJoin,
        ) { _ in
            Button(.rootJoin) { rootVM.confirmPendingDeepLinkJoin() }
            Button(.commonCancel, role: .cancel) { rootVM.pendingDeepLinkJoin = nil }
        } message: { pending in
            Text(.rootJoinChatMembers(
                pending.info.title,
                String(pending.info.memberCount),
                members: pending.info.memberCount,
            ))
        }
        .alert(
            Text(.rootJoinVoiceChat),
            isPresented: Binding(
                get: { rootVM.pendingGroupCallJoin != nil },
                set: { isPresented in
                    if !isPresented {
                        rootVM.pendingGroupCallJoin = nil
                    }
                },
            ),
            presenting: rootVM.pendingGroupCallJoin,
        ) { _ in
            Button(.rootJoin, action: rootVM.confirmPendingGroupCallJoin)
            Button(.commonCancel, role: .cancel) { rootVM.pendingGroupCallJoin = nil }
        } message: { pending in
            Text(
                pending.totalCount == 1
                    ? .rootGroupCallOneParticipant
                    : .rootGroupCallParticipants(String(pending.totalCount), participants: pending.totalCount),
            )
        }
        .alert(
            Text(rootVM.pendingVideoChatJoin?.isLiveStream == true ? .rootJoinLiveStreamConfirm : .rootJoinVoiceChatConfirm),
            isPresented: Binding(
                get: { rootVM.pendingVideoChatJoin != nil },
                set: { isPresented in
                    if !isPresented {
                        rootVM.pendingVideoChatJoin = nil
                    }
                },
            ),
            presenting: rootVM.pendingVideoChatJoin,
        ) { pending in
            Button(pending.isLiveStream ? .rootWatch : .rootJoin, action: rootVM.confirmPendingVideoChatJoin)
            Button(.commonCancel, role: .cancel) { rootVM.pendingVideoChatJoin = nil }
        } message: { pending in
            Text(
                pending.isLiveStream
                    ? .rootWatchLiveStream(pending.title)
                    : .rootJoinVoiceChatMuted(pending.title),
            )
        }
        .alert(
            Text(.rootLinkError),
            isPresented: Binding(
                get: { rootVM.deepLinkErrorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        rootVM.deepLinkErrorMessage = nil
                    }
                },
            ),
        ) {
            Button(.commonOK) {}
        } message: {
            Text(rootVM.deepLinkErrorMessage ?? "")
        }
        .alert(
            Text(.rootCouldntCompleteRequest),
            isPresented: Binding(
                get: { rootVM.unconfirmedSessionActionError != nil },
                set: { isPresented in
                    if !isPresented {
                        rootVM.unconfirmedSessionActionError = nil
                    }
                },
            ),
        ) {
            Button(.commonOK) {}
        } message: {
            Text(rootVM.unconfirmedSessionActionError ?? "")
        }
        .alert(
            Text(.rootLoginDenied),
            isPresented: Binding(
                get: { rootVM.showsDeniedSessionNotice },
                set: { rootVM.showsDeniedSessionNotice = $0 },
            ),
        ) {
            Button(.commonOK) {}
        } message: {
            Text(.rootTheSessionWasTerminatedIf)
        }
        .fullScreenCover(isPresented: Binding(
            get: { callSession.shouldShowCallView },
            set: { isPresented in
                if isPresented {
                    callSession.restoreCallView()
                }
            },
        )) {
            CallView()
        }
        .sheet(item: $callSession.pendingCallRating, content: CallRatingView.init)
    }

    // MARK: Private

    @Environment(\.scenePhase) private var scenePhase
    @State private var rootVM = RootVM.shared
    @State private var callSession = TelegramCallSession.shared
    @State private var inAppBrowserURL: URL?

    private func presentCallRatingSuccessIfNeeded() async {
        guard let token = callSession.callRatingSuccessToken else { return }
        do {
            try await Task.sleep(for: .milliseconds(300))
        } catch {
            return
        }
        guard callSession.callRatingSuccessToken == token else { return }
        UIAccessibility.post(notification: .announcement, argument: String(localized: .rootThanksForFeedback))
        do {
            try await Task.sleep(for: .seconds(2))
        } catch {
            return
        }
        callSession.dismissCallRatingSuccess(token: token)
    }
}
