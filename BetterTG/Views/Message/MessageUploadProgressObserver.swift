// MessageUploadProgressObserver.swift

import Combine
import SwiftUI
import TDLibKit

// MARK: - MessageUploadProgressObserver

/// Reports how much of a sending message's files have uploaded, for "Sending, 45%": one file, or
/// every photo and video of an album together. Draws nothing; lives only while the message is
/// sending, so sent messages don't follow file updates.
struct MessageUploadProgressObserver: View {
    /// The files as the messages carry them, until TDLib reports on each.
    let messageFiles: [File]
    let service: any TelegramService
    let onChange: (Int?) -> Void

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .onReceive(Publishers.MergeMany(messageFiles.map { service.filePublisher(fileId: $0.id) })) { file in
                updatedFiles[file.id] = file
                onChange(telegramUploadPercent(messageFiles.map { updatedFiles[$0.id] ?? $0 }))
            }
    }

    @State private var updatedFiles = [Int: File]()
}
