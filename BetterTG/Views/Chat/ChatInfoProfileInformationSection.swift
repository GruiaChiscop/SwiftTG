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
                    LabeledContent(.chatInfoPhone, value: phoneNumber)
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
                    LabeledContent(.chatInfoBirthdate, value: birthdate)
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
                    VStack(alignment: .leading, spacing: 4) {
                        Text(aboutLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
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

    private func profileLinkRow(username: String, usernames: [String], url: URL) -> some View {
        let isPublicChat = kind == .group || kind == .channel
        let title = isPublicChat ? url.absoluteString : "@\(username)"
        let subtitle = linkSubtitle(usernames, isPublicChat: isPublicChat)
        let copyValue = isPublicChat ? url.absoluteString : "@\(username)"

        return Link(destination: url) {
            HStack(spacing: 12) {
                Image(systemName: isPublicChat ? "link" : "at")
                    .frame(width: 20)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.forward")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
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

    private func linkSubtitle(_ usernames: [String], isPublicChat: Bool) -> String {
        guard usernames.count > 1 else {
            return String(localized: isPublicChat ? .chatInfoLink : .chatInfoUsername)
        }
        let others = usernames.dropFirst().map { "@\($0)" }.joined(separator: ", ")
        return String(localized: isPublicChat ? .chatInfoLinkAlso(others) : .chatInfoUsernameAlso(others))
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
