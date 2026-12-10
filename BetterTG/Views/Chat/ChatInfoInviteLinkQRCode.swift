// ChatInfoInviteLinkQRCode.swift

/// The link whose QR code sheet is showing.
struct ChatInfoInviteLinkQRCode: Identifiable {
    let link: String

    var id: String { link }
}
