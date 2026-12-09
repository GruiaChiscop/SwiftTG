// MessageUploadProgressObserver.swift

import SwiftUI
import TDLibKit

// MARK: - MessageUploadProgressObserver

/// Reports how much of a sending message's file has uploaded, for "Sending, 45%". Draws nothing;
/// lives only while the message is sending, so sent messages don't follow file updates.
struct MessageUploadProgressObserver: View {
    let fileId: Int
    let service: any TelegramService
    let onChange: (Int?) -> Void

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .onReceive(service.filePublisher(fileId: fileId)) { file in
                onChange(telegramUploadPercent(file))
            }
    }
}
