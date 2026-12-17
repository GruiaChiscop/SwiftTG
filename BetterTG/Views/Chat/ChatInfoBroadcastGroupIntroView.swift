// ChatInfoBroadcastGroupIntroView.swift

import SwiftUI

/// Telegram's screen about broadcast groups, before converting a large group: what changes, then
/// Convert, which asks once more, or Leave as regular group.
struct ChatInfoBroadcastGroupIntroView: View {
    // MARK: Internal

    let onConvert: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text(.broadcastGroupIntroTitle)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(.broadcastGroupIntroMessage)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 12) {
                Button { showsConfirmation = true } label: {
                    Text(.broadcastGroupConvert)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button(.broadcastGroupLeave) { dismiss() }
            }
            .padding()
        }
        .navigationBarTitleDisplayMode(.inline)
        .alert(Text(.broadcastGroupConfirmTitle), isPresented: $showsConfirmation) {
            Button(.commonCancel, role: .cancel) {}
            Button(.broadcastGroupConfirmConvert, role: .destructive, action: onConvert)
        } message: {
            Text(.broadcastGroupConfirmMessage)
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var showsConfirmation = false
}
