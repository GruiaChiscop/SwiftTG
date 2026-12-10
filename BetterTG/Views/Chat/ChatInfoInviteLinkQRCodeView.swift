// ChatInfoInviteLinkQRCodeView.swift

import SwiftUI

/// Telegram's Invite by QR Code sheet: the link as a QR code, with Share QR Code.
struct ChatInfoInviteLinkQRCodeView: View {
    // MARK: Lifecycle

    init(link: String, isChannel: Bool) {
        self.link = link
        self.isChannel = isChannel
        self.image = telegramQrCodeImage(for: link).map { Image($0, scale: 1, label: Text(.inviteLinkQRCodeImage)) }
    }

    // MARK: Internal

    let link: String
    let isChannel: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let image {
                        image
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 260)
                            .padding(12)
                            .background(.white, in: .rect(cornerRadius: 16))
                    }
                    Text(isChannel ? .inviteLinkQRCodeChannelInfo : .inviteLinkQRCodeGroupInfo)
                        .multilineTextAlignment(.center)
                    Text(verbatim: link)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    if let image {
                        ShareLink(
                            item: image,
                            preview: SharePreview(link, image: image),
                        ) {
                            Text(.inviteLinkQRCodeShare)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                }
                .padding()
            }
            .navigationTitle(Text(.inviteLinkQRCodeTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(.commonDone, action: dismiss.callAsFunction)
                }
            }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss

    private let image: Image?
}
