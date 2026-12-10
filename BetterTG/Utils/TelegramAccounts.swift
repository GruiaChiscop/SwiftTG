// TelegramAccounts.swift

import Combine
import SwiftUI
@preconcurrency import TDLibKit

// MARK: - TelegramAccounts

/// The account list the UI shows, and the one place that adds, removes and switches accounts.
/// Every account's client stays connected (`TDLib` owns them); switching only changes which one
/// the UI and the account-bound singletons talk to.
@MainActor @Observable final class TelegramAccounts {
    // MARK: Lifecycle

    private init() {
        let state = TelegramAccountRegistry.load()
        self.accounts = state.accounts
        self.activeAccountId = state.activeAccountId
    }

    // MARK: Internal

    struct Summary: Equatable {
        var name: String?
        var unreadCount = 0
    }

    static let shared = TelegramAccounts()

    private(set) var accounts: [TelegramAccount]
    private(set) var activeAccountId: UUID
    private(set) var summaries = [UUID: Summary]()
    /// Drives the Add Account sheet.
    var isAddingAccount = false
    @ObservationIgnored private(set) var pendingService: (any TelegramService)?

    var canAddAccount: Bool {
        accounts.count < TelegramAccountRegistry.maxAccounts
    }

    /// Call once, after `TDLib.startTdLibUpdateHandler()`.
    func start() {
        for account in accounts {
            observe(account.id)
        }
    }

    func switchTo(_ accountId: UUID) {
        guard accountId != activeAccountId,
              accounts.contains(where: { $0.id == accountId }),
              let newSession = TDLib.shared.session(for: accountId)
        else { return }

        // Playback and presence belong to the account being left.
        TelegramAudioPlayer.shared.stop()
        TelegramVideoNotePlayer.shared.stop()
        Media.shared.stop()
        let oldService = TDLib.shared.service
        Task { await telegramSetOnlinePresence(false, service: oldService) }
        TelegramCurrentUserCache.shared.reset()

        TDLib.shared.setActiveAccount(accountId)
        saveRegistry(activeAccountId: accountId)
        RootVM.shared = RootVM(service: newSession)
        // Last: `RootView` rebuilds its whole tree on this, so everything above must be in place.
        activeAccountId = accountId
    }

    func beginAddAccount() {
        guard canAddAccount, pendingAccount == nil else { return }
        let account = TelegramAccountRegistry.makeAccount()
        pendingAccount = account
        pendingService = TDLib.shared.addSession(for: account)
        observe(account.id)
        isAddingAccount = true
    }

    /// Also runs when the sheet is swiped away.
    func cancelAddAccount() {
        isAddingAccount = false
        guard let account = pendingAccount else { return }
        pendingAccount = nil
        pendingService = nil
        stopObserving(account.id)
        TDLib.shared.removeSession(for: account.id)
    }

    // MARK: Private

    @ObservationIgnored private var pendingAccount: TelegramAccount?
    @ObservationIgnored private var subscriptions = [UUID: Set<AnyCancellable>]()

    private func observe(_ accountId: UUID) {
        guard let session = TDLib.shared.session(for: accountId) else { return }
        var bag = Set<AnyCancellable>()
        session.authorizationStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                self?.handle(state, for: accountId, session: session)
            }
            .store(in: &bag)
        session.unreadChatCountPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.summaries[accountId, default: Summary()].unreadCount = value?.unreadUnmutedCount ?? 0
            }
            .store(in: &bag)
        subscriptions[accountId] = bag
    }

    private func stopObserving(_ accountId: UUID) {
        subscriptions.removeValue(forKey: accountId)
        summaries.removeValue(forKey: accountId)
    }

    private func handle(_ state: AuthorizationState, for accountId: UUID, session: TelegramSession) {
        switch state {
        case .authorizationStateReady:
            Task {
                guard let me = try? await session.getMe() else { return }
                accountDidBecomeReady(accountId, user: me, session: session)
            }
        case .authorizationStateWaitPhoneNumber:
            // A logged-out account (here or from another device) is dropped when others remain,
            // like Telegram-iOS. The only account keeps showing the login screen instead.
            guard let account = accounts.first(where: { $0.id == accountId }),
                  account.userId != nil,
                  accounts.count > 1
            else { return }
            remove(accountId)
        default:
            break
        }
    }

    private func accountDidBecomeReady(_ accountId: UUID, user: User, session: TelegramSession) {
        // Every account caches its own notification sounds, not only the one on screen, so a
        // notification for any of them plays that account's sound.
        Task { await TelegramNotificationSoundCacheRefresh.refreshAll(service: session) }
        if pendingAccount?.id == accountId {
            finishAddAccount(user: user, session: session)
            return
        }
        guard let index = accounts.firstIndex(where: { $0.id == accountId }) else { return }
        let name = telegramUserDisplayName(user)
        summaries[accountId, default: Summary()].name = name
        if accounts[index].name != name {
            accounts[index].name = name
            saveRegistry(activeAccountId: activeAccountId)
        }
        if accounts[index].userId != user.id {
            accounts[index].userId = user.id
            saveRegistry(activeAccountId: activeAccountId)
            PushNotificationsManager.shared.accountsDidChange()
            VoipPushManager.shared.accountsDidChange()
        }
    }

    private func finishAddAccount(user: User, session: TelegramSession) {
        guard var account = pendingAccount else { return }
        pendingAccount = nil
        pendingService = nil
        isAddingAccount = false

        // Logging in to an account that's already here: drop the duplicate session and go to
        // the existing one instead.
        if let existing = accounts.first(where: { $0.userId == user.id }) {
            stopObserving(account.id)
            Task {
                _ = try? await session.logOut()
                TDLib.shared.removeSession(for: account.id)
            }
            switchTo(existing.id)
            return
        }

        account.userId = user.id
        account.name = telegramUserDisplayName(user)
        accounts.append(account)
        summaries[account.id, default: Summary()].name = telegramUserDisplayName(user)
        saveRegistry(activeAccountId: activeAccountId)
        PushNotificationsManager.shared.accountDidAppear(account.id)
        VoipPushManager.shared.accountsDidChange()
        TelegramCallSession.shared.accountsDidChange()
        switchTo(account.id)
    }

    private func remove(_ accountId: UUID) {
        if accountId == activeAccountId {
            guard let next = accounts.first(where: { $0.id != accountId }) else { return }
            switchTo(next.id)
            // Keep the account if it couldn't be left.
            guard activeAccountId != accountId else { return }
        }
        stopObserving(accountId)
        accounts.removeAll { $0.id == accountId }
        saveRegistry(activeAccountId: activeAccountId)
        PushNotificationsManager.shared.accountDidDisappear(accountId)
        VoipPushManager.shared.accountsDidChange()
        TDLib.shared.removeSession(for: accountId)
        TelegramCallSession.shared.accountsDidChange()
    }

    private func saveRegistry(activeAccountId: UUID) {
        TelegramAccountRegistry.save(.init(accounts: accounts, activeAccountId: activeAccountId))
    }
}

