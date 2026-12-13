// ChatInfoRecentActionRow.swift

import SwiftUI

/// One action on the Recent Actions screen: who did what, what it was about, and when. Tapping
/// opens whoever acted; holding it, or VoiceOver's actions, offer what Telegram's entry links
/// to: the person it was about, the link or sticker set, and for messages Copy, Restrict, Ban and
/// Report False Positive.
struct ChatInfoRecentActionRow: View {
    let entry: TelegramChatEventEntry
    /// False inside a batch of deletions, whose summary says who deleted them.
    var showsSummary = true
    let handlers: ChatInfoRecentActionHandlers

    var body: some View {
        Button {
            handlers.openActor(entry)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                if showsSummary {
                    Text(entry.summary)
                }
                if let detail = entry.detail {
                    Text(detail)
                        .foregroundStyle(showsSummary ? .secondary : .primary)
                }
                if let previous = entry.previous {
                    Text(previous)
                        .foregroundStyle(.secondary)
                }
                Text(entry.date, format: .dateTime.weekday(.wide).hour().minute())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // SwiftUI presents accessibility actions in reverse declaration order, so they're
        // declared last to first.
        .accessibilityActions {
            if entry.isAntiSpam, entry.messageId != nil {
                Button(.recentActionsReportFalsePositive) { handlers.reportFalsePositive(entry) }
            }
            if handlers.canBan(entry) {
                Button(.recentActionsBan) { handlers.ban(entry) }
                Button(.recentActionsRestrict) { handlers.restrict(entry) }
            }
            if let text = entry.messageText {
                Button(.recentActionsCopy) { handlers.copy(text) }
            }
            if let stickerSetId = entry.stickerSetId {
                Button(.recentActionsViewStickerSet) { handlers.viewStickerSet(stickerSetId) }
            }
            if let url = entry.url {
                Button(.recentActionsOpenLink) { handlers.openLink(url) }
            }
            if let memberName = entry.memberName {
                Button(memberName) { handlers.openMember(entry) }
            }
        }
        .contextMenu {
            if let memberName = entry.memberName {
                Button(memberName) { handlers.openMember(entry) }
            }
            if let url = entry.url {
                Button(.recentActionsOpenLink) { handlers.openLink(url) }
            }
            if let stickerSetId = entry.stickerSetId {
                Button(.recentActionsViewStickerSet) { handlers.viewStickerSet(stickerSetId) }
            }
            if let text = entry.messageText {
                Button(.recentActionsCopy) { handlers.copy(text) }
            }
            if handlers.canBan(entry) {
                Button(.recentActionsRestrict) { handlers.restrict(entry) }
                Button(.recentActionsBan, role: .destructive) { handlers.ban(entry) }
            }
            if entry.isAntiSpam, entry.messageId != nil {
                Button(.recentActionsReportFalsePositive) { handlers.reportFalsePositive(entry) }
            }
        }
    }
}
