// TelegramBackupSetting.swift

import Foundation

// MARK: - TelegramBackupSetting

/// Whether the TDLib directories (chats and downloaded media) are part of device backups. Off
/// unless the user turns it on, like Telegram-iOS, which marks its own data directory as excluded
/// from backup (`performAppGroupUpgrades`).
enum TelegramBackupSetting {
    static let defaultsKey = "BetterTG.storage.includesDataInBackup"

    static var includesDataInBackup: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }

    /// The flag on a directory covers everything inside it, so one write per account directory is
    /// enough. A directory TDLib hasn't created yet is skipped.
    static func apply(includesDataInBackup: Bool = includesDataInBackup, to directories: [URL]) {
        var values = URLResourceValues()
        values.isExcludedFromBackup = !includesDataInBackup
        for var directory in directories {
            try? directory.setResourceValues(values)
        }
    }
}
