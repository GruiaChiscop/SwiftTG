// TDLib.swift

import Combine
import SwiftUI
import TDLibKit
import UserNotifications

// MARK: - TDLib

/// Owns one `TelegramSession` per account. Every logged-in account stays connected; `service`
/// is the active account's, which is what the UI and most singletons talk to.
final class TDLib: @unchecked Sendable {
    // MARK: Lifecycle

    private init() {
        let state = TelegramAccountRegistry.load()
        var sessions = [UUID: TelegramSession]()
        for account in state.accounts {
            sessions[account.id] = TelegramSession()
        }
        self.sessions = sessions
        self.activeAccountId = state.activeAccountId
    }

    // MARK: Internal

    static let shared = TDLib()

    var service: any TelegramService { activeSession }

    var activeSession: TelegramSession {
        lock.withLock { sessions[activeAccountId]! }
    }

    var currentActiveAccountId: UUID {
        lock.withLock { activeAccountId }
    }

    func session(for accountId: UUID) -> TelegramSession? {
        lock.withLock { sessions[accountId] }
    }

    var allSessions: [TelegramSession] {
        lock.withLock { Array(sessions.values) }
    }

    func accountId(of session: TelegramSession) -> UUID? {
        lock.withLock { sessions.first { $0.value === session }?.key }
    }

    @MainActor func startTdLibUpdateHandler() {
        Self.removeOrphanedAccountDirectories(keeping: TelegramAccountRegistry.load().accounts)
        for account in TelegramAccountRegistry.load().accounts {
            guard let session = session(for: account.id) else { continue }
            Self.start(session, for: account)
        }

        nc.publisher(&cancellables, for: UIApplication.willTerminateNotification) { [weak self] _ in
            guard let self else { return }
            for session in lock.withLock({ Array(sessions.values) }) {
                session.close()
            }
        }

        // Again on every move to the background, which is before any backup can run: a directory
        // that didn't exist at launch (a new account) or that TDLib recreated has no flag yet.
        applyBackupSetting()
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.applyBackupSetting() }
            .store(in: &cancellables)

        rebuildBadgeSubscription()
    }

    /// Marks every account's directory as included in or left out of device backups, following
    /// `TelegramBackupSetting`.
    func applyBackupSetting() {
        guard let documentsURL = Self.documentsURL else { return }
        TelegramBackupSetting.apply(to: TelegramAccountRegistry.load().accounts.map {
            documentsURL.appending(path: $0.directoryName, directoryHint: .isDirectory)
        })
    }

    /// Creates and starts a client for an account that isn't active yet (Add Account).
    @MainActor func addSession(for account: TelegramAccount) -> TelegramSession {
        let session = TelegramSession()
        lock.withLock { sessions[account.id] = session }
        Self.start(session, for: account)
        rebuildBadgeSubscription()
        return session
    }

    /// Closes an account's client for good. Its directory is deleted on the next launch, once
    /// TDLib can no longer be holding it open.
    @MainActor func removeSession(for accountId: UUID) {
        let session = lock.withLock { sessions.removeValue(forKey: accountId) }
        rebuildBadgeSubscription()
        guard let session else { return }
        // `close()` blocks until TDLib finishes closing; keep that off the main thread.
        Task.detached { session.close() }
    }

    @MainActor func setActiveAccount(_ accountId: UUID) {
        lock.withLock {
            guard sessions[accountId] != nil else { return }
            activeAccountId = accountId
        }
    }

    // MARK: Private

    private let lock = NSLock()
    private var sessions: [UUID: TelegramSession]
    private var activeAccountId: UUID
    private var cancellables = Set<AnyCancellable>()
    private var badgeSubscription: AnyCancellable?

    private static var documentsURL: URL? {
        try? FileManager.default.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true,
        )
    }

    @MainActor private static func start(_ session: TelegramSession, for account: TelegramAccount) {
        guard let dir = documentsURL?.appending(path: account.directoryName).path() else { return }
        session.start(configuration: .init(
            apiHash: Secret.apiHash,
            apiId: Secret.apiId,
            applicationVersion: Utils.applicationVersion,
            databaseDirectory: dir,
            deviceModel: Utils.modelName,
            systemLanguageCode: Locale.current.identifier(.bcp47),
            systemVersion: UIDevice.current.systemVersion,
        ))
    }

    /// Directories of accounts that were removed, or whose Add Account login was cancelled.
    /// Runs before any client starts, so none of them can be open.
    private static func removeOrphanedAccountDirectories(keeping accounts: [TelegramAccount]) {
        guard let documentsURL,
              let names = try? FileManager.default.contentsOfDirectory(atPath: documentsURL.path())
        else { return }
        let kept = Set(accounts.map(\.directoryName))
        for name in names where name.hasPrefix("td-") && !kept.contains(name) {
            try? FileManager.default.removeItem(at: documentsURL.appending(path: name))
        }
    }

    /// Matches Telegram-iOS's own Settings > Notifications > "Badge Counter" choice between
    /// unread chats and unread messages (see TelegramBadgeCountPreference), both excluding
    /// muted chats, summed over every account like Telegram-iOS does. TDLib's counters are
    /// authoritative live counters; unlike an APNs `badge`, they also advance immediately when
    /// messages are read in-app. Combining both counters (rather than switching subscriptions on
    /// preference change) means flipping the setting re-applies whichever counter TDLib already
    /// has current, with no stale-cache gap to worry about.
    @MainActor private func rebuildBadgeSubscription() {
        let sessions = lock.withLock { self.sessions }
        let perAccount = sessions.map { accountId, session in
            Publishers.CombineLatest(
                session.unreadChatCountPublisher.map { $0?.unreadUnmutedCount ?? 0 },
                session.unreadMessageCountPublisher.map { $0?.unreadUnmutedCount ?? 0 },
            )
            .map { (accountId, $0, $1) }
        }
        badgeSubscription = Publishers.CombineLatest(
            TelegramBadgeCountPreference.stylePublisher,
            Publishers.MergeMany(perAccount)
                .scan([UUID: (chats: Int, messages: Int)]()) { counts, value in
                    var counts = counts
                    counts[value.0] = (value.1, value.2)
                    return counts
                },
        )
        .map { style, counts in
            counts.values.reduce(0) { $0 + (style == .chats ? $1.chats : $1.messages) }
        }
        .removeDuplicates()
        .sink { count in
            Task { try? await UNUserNotificationCenter.current().setBadgeCount(count) }
        }
    }
}
