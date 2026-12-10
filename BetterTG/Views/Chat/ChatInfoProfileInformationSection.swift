// ChatInfoProfileInformationSection.swift

import SwiftUI
import TDLibKit
import UIKit

/// Phone, username, birthdate, personal channel, bio/description, and (for bots) the privacy
/// policy.
struct ChatInfoProfileInformationSection: View {
    // MARK: Internal

    let info: TelegramChatInfoData
    let canAddContact: Bool
    let onAddContact: () -> Void
    let onError: (String) -> Void

    var body: some View {
        if !info.usernames.isEmpty || info.phoneNumber != nil || info.birthdate != nil || info.about != nil
            || info.privacyPolicyURL != nil || info.usesPrivacyCommand || info.personalChatId != 0
            || canAddContact
        {
            Section {
                if let phoneNumber = info.phoneNumber {
                    ChatInfoLabeledValueRow(label: .chatInfoPhone, value: phoneNumber, isAccent: true)
                        .textSelection(.enabled)
                        .contextMenu {
                            Button(.chatInfoCopyPhoneNumber, systemImage: "doc.on.doc") {
                                UIPasteboard.general.string = phoneNumber
                            }
                            if let phoneURL = URL(string: "tel:\(phoneNumber.filter { $0.isNumber || $0 == "+" })") {
                                Link(.chatInfoCallWithPhone, destination: phoneURL)
                            }
                        }
                        .accessibilityAction(named: Text(.chatInfoCopyPhoneNumber)) {
                            UIPasteboard.general.string = phoneNumber
                        }
                }

                if let username = info.usernames.first,
                   let url = URL(string: "https://t.me/\(username)")
                {
                    profileLinkRow(username: username, usernames: info.usernames, url: url)
                }

                if let birthdate = info.birthdate {
                    ChatInfoLabeledValueRow(label: .chatInfoBirthdate, value: birthdate)
                }

                if info.personalChatId != 0 {
                    Button {
                        ChatInfoNavigation.open(chatId: info.personalChatId, dismiss: dismiss)
                    } label: {
                        LabeledContent {
                            Text(info.personalChatTitle ?? String(localized: .chatInfoOpen))
                        } label: {
                            Label(.chatInfoPersonalChannel, systemImage: "megaphone")
                        }
                        .foregroundStyle(.primary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if let about = info.about, !about.text.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(aboutLabel)
                            .font(.subheadline)
                        Text(getAttributedString(from: about, .primary))
                    }
                    .textSelection(.enabled)
                }

                if let policy = info.privacyPolicyURL, let url = URL(string: policy) {
                    Link(destination: url) {
                        Label(.chatInfoPrivacyPolicy, systemImage: "hand.raised")
                    }
                } else if info.usesPrivacyCommand {
                    Button {
                        sendPrivacyCommand()
                    } label: {
                        Label(.chatInfoPrivacyPolicy, systemImage: "hand.raised")
                    }
                    .disabled(isSendingPrivacyCommand)
                }

                if canAddContact {
                    Button(action: onAddContact) {
                        Label(.chatInfoAddToContacts, systemImage: "person.crop.circle.badge.plus")
                    }
                }
            }
        }
    }

    // MARK: Private

    @Environment(ChatVM.self) private var chatVM
    @Environment(\.dismiss) private var dismiss
    @State private var isSendingPrivacyCommand = false

    private var kind: CustomChat.ChatKind { chatVM.customChat.kind }

    private var aboutLabel: LocalizedStringResource {
        if info.isBot {
            return .chatInfoBotInfo
        }
        return kind == .group || kind == .channel ? .chatInfoDescription : .chatInfoBio
    }

    /// Telegram-iOS's username item: "Username" (or "Link" for a public chat) above the
    /// accent-coloured @username or t.me link, with any other usernames on a line below.
    private func profileLinkRow(username: String, usernames: [String], url: URL) -> some View {
        let isPublicChat = kind == .group || kind == .channel
        let title = isPublicChat ? url.absoluteString : "@\(username)"
        let copyValue = isPublicChat ? url.absoluteString : "@\(username)"
        let others = usernames.dropFirst().map { "@\($0)" }.joined(separator: ", ")

        return Link(destination: url) {
            VStack(alignment: .leading, spacing: 3) {
                Text(isPublicChat ? .chatInfoLink : .chatInfoUsername)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                Text(title)
                    .foregroundStyle(.tint)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !others.isEmpty {
                    Text(.chatInfoAlsoUsernames(others))
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if copyValue != url.absoluteString {
                Button(.chatInfoCopyUsername, systemImage: "doc.on.doc") { UIPasteboard.general.string = copyValue }
            }
            Button(.chatInfoCopyLink, systemImage: "link") { UIPasteboard.general.string = url.absoluteString }
        }
        .accessibilityActions {
            Button(.chatInfoCopyLink, systemImage: "link") { UIPasteboard.general.string = url.absoluteString }
            if copyValue != url.absoluteString {
                Button(.chatInfoCopyUsername, systemImage: "doc.on.doc") { UIPasteboard.general.string = copyValue }
            }
        }
    }

    /// For a bot that exposes a `/privacy` command instead of a policy URL: mirrors Telegram's
    /// own behaviour of sending that command to the bot.
    private func sendPrivacyCommand() {
        guard !isSendingPrivacyCommand else { return }
        let service = chatVM.service
        let chatId = chatVM.customChat.id
        isSendingPrivacyCommand = true
        Task {
            defer { isSendingPrivacyCommand = false }
            do {
                _ = try await TelegramMessageSending.send(
                    service: service,
                    chatId: chatId,
                    contents: [TelegramMessageSending.textContent(FormattedText(entities: [], text: "/privacy"))],
                    replyTo: nil,
                )
                dismiss()
            } catch {
                onError(telegramErrorDescription(error))
            }
        }
    }
}
