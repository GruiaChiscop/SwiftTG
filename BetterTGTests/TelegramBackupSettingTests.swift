// TelegramBackupSettingTests.swift

@testable import BetterTG
import Foundation
import Testing

struct TelegramBackupSettingTests {
    // MARK: Internal

    @Test func `directories leave and rejoin backups with the setting`() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        TelegramBackupSetting.apply(includesDataInBackup: false, to: [directory])
        #expect(try isExcludedFromBackup(directory))

        TelegramBackupSetting.apply(includesDataInBackup: true, to: [directory])
        #expect(try !isExcludedFromBackup(directory))
    }

    @Test func `missing directory is skipped`() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let missing = directory.appending(path: "missing", directoryHint: .isDirectory)

        TelegramBackupSetting.apply(includesDataInBackup: false, to: [missing, directory])

        #expect(!FileManager.default.fileExists(atPath: missing.path()))
        #expect(try isExcludedFromBackup(directory))
    }

    // MARK: Private

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "TelegramBackupSettingTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func isExcludedFromBackup(_ directory: URL) throws -> Bool {
        // A fresh URL: resource values are cached on the instance they were read from.
        let url = URL(fileURLWithPath: directory.path(), isDirectory: true)
        return try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup ?? false
    }
}
