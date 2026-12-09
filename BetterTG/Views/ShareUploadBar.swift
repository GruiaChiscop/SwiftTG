// ShareUploadBar.swift

import SwiftUI

// MARK: - ShareUploadBar

/// Shows that something shared from another app is still uploading, from opening SwiftTG until
/// it has gone. Hides itself when there's nothing to show, like the other bottom bars.
struct ShareUploadBar: View {
    // MARK: Internal

    var body: some View {
        if tracker.isUploading {
            HStack(spacing: 12) {
                ProgressView(value: tracker.fraction) {
                    Text(.shareUploadBarSending)
                        .font(.subheadline.weight(.semibold))
                }

                Button(.commonCancel, role: .cancel, action: tracker.cancel)
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    // MARK: Private

    @State private var tracker = ShareUploadTracker.shared
}
