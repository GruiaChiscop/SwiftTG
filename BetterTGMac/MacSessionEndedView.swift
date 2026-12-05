// MacSessionEndedView.swift

import SwiftUI

// MARK: - MacSessionEndedView

struct MacSessionEndedView: View {
    let canReauthenticate: Bool
    let reauthenticate: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.crop.circle.badge.exclamationmark")
                .font(.system(size: 48))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            Text(.macSessionEndedTitle)
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)

            Text(.macSessionEndedMessage)
            .multilineTextAlignment(.center)

            Text(TelegramLoginGuidance.smsWarning)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if canReauthenticate {
                Button(.macSessionEndedReauthenticate) { reauthenticate() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            } else {
                ProgressView(.macSessionEndedPreparing)
            }
        }
        .frame(maxWidth: 520)
        .padding(40)
    }
}
