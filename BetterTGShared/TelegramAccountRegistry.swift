// TelegramAccountRegistry.swift

import Foundation

// MARK: - TelegramAccount

/// One locally known Telegram account. Each account owns its own TDLib directory: TDLib locks a
/// database directory while a client has it open, so two clients can never share one.
struct TelegramAccount: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    /// Relative to the platform's TDLib root (the Documents directory on iOS).
    let directoryName: String
    /// Filled in once the account reaches `authorizationStateReady`. `nil` while logging in.
    var userId: Int64?
    /// The account's own name, for the notification extension, which has no TDLib to look it up.
    var name: String?
}

// MARK: - TelegramAccountRegistry

/// Persists which accounts exist and which one is active. Stored in the App Group so the
/// extensions can later tell accounts apart.
enum TelegramAccountRegistry {
    // MARK: Internal

    struct State: Codable, Equatable, Sendable {
        var accounts: [TelegramAccount]
        var activeAccountId: UUID

        var activeAccount: TelegramAccount? {
            accounts.first { $0.id == activeAccountId }
        }
    }

    /// The same limit as Telegram's official apps without Premium.
    static let maxAccounts = 3

    /// The directory every install used before multiple accounts existed. The first account keeps
    /// it in place, so upgrading never moves or re-downloads an existing TDLib database.
    static let legacyDirectoryName = "td"

    /// Never returns an empty registry: the first call creates the first account on the legacy
    /// directory, which is the existing logged-in account on upgraded installs.
    static func load() -> State {
        lock.withLock {
            if let data = defaults.data(forKey: storageKey),
               let state = try? JSONDecoder().decode(State.self, from: data),
               state.activeAccount != nil
            {
                return state
            }
            let first = TelegramAccount(id: UUID(), directoryName: legacyDirectoryName, userId: nil)
            let state = State(accounts: [first], activeAccountId: first.id)
            saveLocked(state)
            return state
        }
    }

    /// The saved registry, without creating one - for the extensions, which must never make up
    /// an account.
    static func stored() -> State? {
        lock.withLock {
            guard let data = defaults.data(forKey: storageKey) else { return nil }
            return try? JSONDecoder().decode(State.self, from: data)
        }
    }

    static func save(_ state: State) {
        lock.withLock { saveLocked(state) }
    }

    static func makeAccount() -> TelegramAccount {
        let id = UUID()
        return TelegramAccount(id: id, directoryName: "td-\(id.uuidString)", userId: nil)
    }

    // MARK: Private

    private static let storageKey = "BetterTG.accounts.v1"
    private static let lock = NSLock()

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: TelegramShareExtension.appGroupId) ?? .standard
    }

    private static func saveLocked(_ state: State) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
