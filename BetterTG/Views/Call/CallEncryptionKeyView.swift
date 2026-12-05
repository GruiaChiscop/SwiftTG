// CallEncryptionKeyView.swift

import SwiftUI

// MARK: - CallEncryptionKeyView

struct CallEncryptionKeyView: View {
    // MARK: Internal

    let emojis: [String]
    let peerName: String

    var body: some View {
        Button(action: showEncryptionInfo) {
            VStack(spacing: 6) {
                Text(emojis.joined(separator: " "))
                    .font(.title2)
                Text(.callEncryptionKey)
                    .font(.footnote.bold())
                Text(.callEncryptionCompare)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding()
            .background(.ultraThinMaterial, in: .rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showsEncryptionInfo, arrowEdge: .top) {
            CallEncryptionInfoView(peerName: peerName, dismiss: dismissEncryptionInfo)
                .presentationCompactAdaptation(.popover)
        }
    }

    // MARK: Private

    @State private var showsEncryptionInfo = false

    private func showEncryptionInfo() {
        showsEncryptionInfo = true
    }

    private func dismissEncryptionInfo() {
        showsEncryptionInfo = false
    }
}

// MARK: - CallEncryptionInfoView

private struct CallEncryptionInfoView: View {
    let peerName: String
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text(.callEncryptionEncrypted)
                .font(.headline)

            Text(.callEncryptionExplanation(peerName))
                .foregroundStyle(.secondary)

            Divider()

            Button(.commonOK, action: dismiss)
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .multilineTextAlignment(.center)
        .padding()
        .frame(idealWidth: 320)
    }
}
