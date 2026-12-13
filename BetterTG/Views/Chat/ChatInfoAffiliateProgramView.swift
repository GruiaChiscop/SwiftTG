// ChatInfoAffiliateProgramView.swift

import SwiftUI

/// Telegram's sheet for one affiliate program: before joining, what the bot shares and the Join
/// button; after, the referral link to copy and how many people used it.
struct ChatInfoAffiliateProgramView: View {
    // MARK: Internal

    let program: TelegramAffiliatePrograms.Program
    let chatTitle: String
    let onJoin: () -> Void
    let onCopy: () -> Void
    let onOpenBot: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(AttributedString(localized: summary))
                    if program.url == nil, program.revenuePerUser != 0 {
                        Text(.affiliateDailyRevenue(program.revenueText))
                    }
                }

                if let url = program.url {
                    Section {
                        Button {
                            dismiss()
                            onCopy()
                        } label: {
                            Text(url.replacing(/^https?:\/\//, with: ""))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    } footer: {
                        Text(userCountText)
                    }
                    Section {
                        Button(.affiliateViewBot(program.botName)) {
                            dismiss()
                            onOpenBot()
                        }
                    }
                } else {
                    Section {
                        LabeledContent(String(localized: .affiliateCommissionDestination), value: chatTitle)
                    } footer: {
                        Text(AttributedString(localized: .affiliateJoinTerms))
                    }
                }
            }
            .toast($toast)
            // Like Telegram, joining turns the sheet into the referral link with a note.
            .onChange(of: program.url) { old, new in
                if old == nil, new != nil {
                    toast = String(localized: .affiliateJoinedToast)
                }
            }
            .navigationTitle(Text(program.url == nil ? .affiliateJoinTitle : .affiliateLinkTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel, role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if program.url == nil {
                        Button(.affiliateJoin, action: onJoin)
                    } else {
                        Button(.affiliateCopyLink) {
                            dismiss()
                            onCopy()
                        }
                    }
                }
            }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var toast: String?

    /// Telegram's text: what the bot shares and for how long.
    private var summary: LocalizedStringResource {
        let commission = program.commissionText
        let bot = program.botName
        let isLifetime = program.monthCount == 0
        if program.url == nil {
            return isLifetime
                ? .affiliateJoinTextLifetime(bot, commission)
                : .affiliateJoinText(bot, commission, program.durationText)
        }
        return isLifetime
            ? .affiliateLinkTextLifetime(commission, bot)
            : .affiliateLinkText(commission, bot, program.durationText)
    }

    private var userCountText: String {
        program.userCount == 0
            ? String(localized: .affiliateLinkNoUsers(program.botName))
            : String(localized: .affiliateLinkUserCount(program.botName, users: Int(program.userCount)))
    }
}
