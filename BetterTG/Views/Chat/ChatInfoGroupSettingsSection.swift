// ChatInfoGroupSettingsSection.swift

import SwiftUI

/// Read-only group/channel settings: linked chat, slow mode, sign messages, reactions, hidden
/// members, restricted saving.
struct ChatInfoGroupSettingsSection: View {
    // MARK: Internal

    let info: TelegramChatInfoData

    var body: some View {
        if showsLinkedChat || showsSlowMode || showsSignMessages || showsProtectedContent
            || showsHiddenMembers || showsReactions
        {
            Section {
                if showsLinkedChat {
                    Button {
                        ChatInfoNavigation.open(chatId: info.linkedChatId, dismiss: dismiss)
                    } label: {
                        LabeledContent(
                            isChannel ? .chatInfoDiscussionGroup : .chatInfoLinkedChannel,
                            value: info.linkedChatTitle ?? String(localized: .chatInfoOpen),
                        )
                        .foregroundStyle(.primary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if showsSlowMode {
                    LabeledContent(.chatInfoSlowMode, value: telegramSlowModeDescription(info.slowModeDelay))
                }
                if showsSignMessages {
                    LabeledContent(.chatInfoSignMessages, value: String(localized: info.signMessages
                            ? .chatInfoOn
                            : .chatInfoOff))
                }
                if showsReactions, let reactionsSummary = info.reactionsSummary {
                    LabeledContent(.chatInfoReactions, value: reactionsSummary)
                }
                if showsHiddenMembers {
                    LabeledContent(.chatInfoMembersVisibility, value: String(localized: .chatInfoMembersHidden))
                }
                if showsProtectedContent {
                    LabeledContent(.chatInfoSavingContent, value: String(localized: .chatInfoSavingContentRestricted))
                }
            }
        }
    }

    // MARK: Private

    @Environment(ChatVM.self) private var chatVM
    @Environment(\.dismiss) private var dismiss

    private var kind: CustomChat.ChatKind { chatVM.customChat.kind }
    private var isChannel: Bool { kind == .channel }
    private var isCommunity: Bool { kind == .group || kind == .channel }

    private var showsLinkedChat: Bool { isCommunity && info.linkedChatId != 0 }
    private var showsSlowMode: Bool { kind == .group && info.slowModeDelay > 0 }
    private var showsSignMessages: Bool { isChannel && info.canChangeInfo }
    private var showsHiddenMembers: Bool { isCommunity && info.canChangeInfo && info.hasHiddenMembers }
    private var showsReactions: Bool { isCommunity && info.reactionsSummary != nil }
    private var showsProtectedContent: Bool { isCommunity && info.hasProtectedContent }
}
