// MacChatList.swift

import SwiftUI
import TDLibKit

struct MacChatRow: View {
    // MARK: Internal

    @Bindable var model: MacSessionModel

    let chat: ChatListItemState
    let chatList: ChatList

    var body: some View {
        HStack(spacing: 11) {
            chatAvatar

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(chat.displayTitle)
                        .font(.body)
                        .fontWeight(chat.hasUnreadMessages ? .semibold : .regular)
                        .lineLimit(1)
                    if let identityBadge = model.chatIdentityBadges[chat.chatId] ?? nil {
                        Image(systemName: identityBadge.systemImage)
                            .font(.caption)
                            .foregroundStyle(identityBadge.tint)
                    }
                    Spacer()
                    if let previewDate {
                        Text(telegramChatListTimestamp(previewDate))
                            .font(.caption)
                            .foregroundStyle(chat.hasUnreadMessages ? Color.accentColor : .secondary)
                    }
                }

                HStack(spacing: 7) {
                    if let draft = chat.draftMessage {
                        // Split around the draft so "Draft: " alone stays red.
                        let prefix = LocalizedTextSplit(String(localized: .chatListDraft(LocalizedTextSplit.marker)))
                        let reply = TelegramDrafts.replyMessageId(from: draft) == nil
                            ? LocalizedTextSplit(LocalizedTextSplit.marker)
                            : LocalizedTextSplit(String(localized: .chatListDraftReply(LocalizedTextSplit.marker)))
                        HStack(spacing: 0) {
                            Text(prefix.before)
                                .foregroundStyle(.red)
                            Text(reply.before + TelegramDrafts.text(from: draft) + reply.after)
                            Text(prefix.after)
                                .foregroundStyle(.red)
                        }
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    } else {
                        Text(chat.lastMessage.map(telegramChatListMessageDescription) ?? String(localized: .chatListNoMessages))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if isMuted {
                        Image(systemName: "speaker.slash.fill")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    if isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    if chat.unreadCount > 0 {
                        Text("\(chat.unreadCount)")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .frame(minWidth: 24, minHeight: 20)
                            .background(Color.accentColor, in: Capsule())
                    } else if chat.isMarkedAsUnread {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 9, height: 9)
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityActions { chatAccessibilityActions }
        .task(id: chat.chatId) {
            await model.loadIdentityBadge(for: chat)
        }
        .contextMenu { chatActions }
        .alert(Text(.chatListMuteTitle(chat.displayTitle)), isPresented: $showMuteOptions) {
            Button(.commonCancel, role: .cancel) {}
            ForEach(TelegramMutePreset.allCases) { preset in
                Button(preset.title) { model.setMuteDuration(preset.duration, for: chat) }
            }
        }
        .alert(Text(.chatInfoDeleteConfirmTitle(chat.displayTitle)), isPresented: $showDeleteOptions) {
            Button(.commonCancel, role: .cancel) {}
            if chat.actionPolicy.canDeleteCommunity {
                Button(.chatInfoDeleteForEveryone, role: .destructive) {
                    Task { _ = await model.deleteCommunityFromInfo(chat) }
                }
            } else if chat.canBeDeletedOnlyForSelf {
                Button(.chatInfoDeleteOnlyForMe, role: .destructive) {
                    model.deleteChat(chat, forEveryone: false)
                }
            }
            if chat.actionPolicy.membership != .creator, chat.canBeDeletedForAllUsers {
                Button(.chatInfoDeleteForEveryone, role: .destructive) {
                    model.deleteChat(chat, forEveryone: true)
                }
            }
        }
        .alert(Text(.chatInfoClearHistoryConfirmTitle(chat.displayTitle)), isPresented: $showClearHistoryOptions) {
            Button(.commonCancel, role: .cancel) {}
            if chat.canBeDeletedOnlyForSelf {
                Button(.chatInfoClearOnlyForMe, role: .destructive) {
                    model.clearChatHistory(chat, forEveryone: false)
                }
            }
            if chat.canBeDeletedForAllUsers {
                Button(.chatInfoClearForEveryone, role: .destructive) {
                    model.clearChatHistory(chat, forEveryone: true)
                }
            }
        } message: {
            Text(.chatInfoClearHistoryMessage)
        }
        .alert(Text(.chatInfoLeaveConfirmTitle(chat.title)), isPresented: $showLeaveConfirmation) {
            Button(.commonCancel, role: .cancel) {}
            Button(chat.kind == .channel ? .chatInfoLeaveChannel : .chatInfoLeaveGroup, role: .destructive) {
                model.leaveChat(chat)
            }
        } message: {
            Text(.chatInfoLeaveMessage)
        }
    }

    // MARK: Private

    /// Actions common to the context menu and VoiceOver's accessibility actions; kept as one list
    /// so the two presentations (menu buttons with icons vs. plain accessibility actions) can't
    /// drift, mirroring the pattern in `MacMessageRow`'s `rowActions`.
    private enum MacChatRowAction {
        case button(title: String, systemImage: String, role: ButtonRole? = nil, action: () -> Void)
        case divider
    }

    @State private var showClearHistoryOptions = false
    @State private var showDeleteOptions = false
    @State private var showLeaveConfirmation = false
    @State private var showMuteOptions = false

    private var accessibilityLabel: String {
        var parts = [String]()
        if let kind = chat.kind.accessibilityTitle {
            parts.append(kind)
        }
        parts.append(chat.displayTitle)
        if let identityBadge = model.chatIdentityBadges[chat.chatId] ?? nil {
            parts.append(identityBadge.accessibilityLabel)
        }
        if chat.unreadCount > 0 {
            parts.append(String(localized: .chatListUnreadCount(String(chat.unreadCount), unread: chat.unreadCount)))
        }
        if chat.isMarkedAsUnread {
            parts.append(String(localized: .chatListMarkedAsUnread))
        }
        if let draft = chat.draftMessage {
            let isReply = TelegramDrafts.replyMessageId(from: draft) != nil
            let text = TelegramDrafts.text(from: draft)
            let description: LocalizedStringResource =
                switch (isReply, text.isEmpty) {
                case (false, true): .chatListDraftOnly
                case (true, true): .chatListDraftReplyOnly
                case (false, false): .chatListDraft(text)
                case (true, false): .chatListDraftReplyText(text)
                }
            parts.append(String(localized: description))
            parts.append(telegramMessageDateDescription(draft.date))
        } else if let lastMessage = chat.lastMessage {
            parts.append(telegramChatListMessageDescription(lastMessage))
            parts.append(telegramMessageDateDescription(lastMessage.date))
        } else {
            parts.append(String(localized: .chatListNoMessages))
        }
        if isMuted {
            parts.append(String(localized: .chatListMuted))
        }
        if isPinned {
            parts.append(String(localized: .chatListPinned))
        }
        if isArchived {
            parts.append(String(localized: .chatListArchivedStatus))
        }
        return parts.joined(separator: ", ")
    }

    private var isMuted: Bool {
        (chat.notificationSettings?.muteFor ?? 0) > 0
    }

    private var previewDate: Int? {
        TelegramDrafts.previewDate(draft: chat.draftMessage, lastMessage: chat.lastMessage)
    }

    private var isPinned: Bool {
        chat.position(in: chatList)?.isPinned == true
    }

    private var isArchived: Bool {
        chat.position(in: .chatListArchive) != nil
    }

    private var rowActions: [MacChatRowAction] {
        let policy = chat.actionPolicy
        var items: [MacChatRowAction] = [
            .button(
                title: String(localized: chat.hasUnreadMessages ? .chatListMarkAsRead : .chatListMarkAsUnread),
                systemImage: chat.hasUnreadMessages ? "envelope.open" : "envelope.badge",
            ) { model.toggleRead(for: chat) },
            .button(
                title: String(localized: isArchived ? .chatListUnarchive : .chatListArchive),
                systemImage: isArchived ? "tray.and.arrow.up" : "archivebox",
            ) { model.toggleArchived(chat) },
            .button(
                title: String(localized: isPinned ? .chatListUnpin : .chatListPin),
                systemImage: isPinned ? "pin.slash.fill" : "pin.fill",
            ) { model.togglePinned(for: chat, in: chatList) },
            .button(
                title: String(localized: isMuted ? .chatListUnmute : .chatListMute),
                systemImage: isMuted ? "speaker.wave.2" : "speaker.slash",
            ) {
                if isMuted {
                    model.setMuteDuration(0, for: chat)
                } else {
                    showMuteOptions = true
                }
            },
        ]
        if policy.canClearHistory || policy.canLeave || policy.canDeleteChat {
            items.append(.divider)
        }
        if policy.canClearHistory {
            items.append(.button(title: String(localized: .chatListClearHistory), systemImage: "eraser", role: .destructive) {
                showClearHistoryOptions = true
            })
        }
        if let leaveTitle = policy.leaveActionTitle {
            items.append(.button(
                title: leaveTitle,
                systemImage: "rectangle.portrait.and.arrow.right",
                role: .destructive,
            ) { showLeaveConfirmation = true })
        } else if policy.canDeleteChat {
            items.append(.button(title: policy.deleteActionTitle, systemImage: "trash", role: .destructive) {
                showDeleteOptions = true
            })
        }
        return items
    }

    private var chatAvatar: some View {
        ZStack(alignment: .bottomTrailing) {
            if chat.isSavedMessages {
                Circle()
                    .fill(Color.accentColor.gradient)
                    .overlay {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                    }
            } else {
                Circle()
                    .fill(Color(telegramAvatarId: chat.chatId))
                    .overlay {
                        Text(String(chat.title.prefix(1)).uppercased())
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.white)
                    }
            }

            if chat.kind != .privateChat {
                Image(systemName: chat.kind.systemImage)
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(4)
                    .background(Color.accentColor, in: Circle())
                    .overlay(Circle().stroke(.background, lineWidth: 1.5))
            }
        }
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }

    private var chatActions: some View {
        ForEach(Array(rowActions.enumerated()), id: \.offset) { _, item in
            switch item {
            case .button(let title, let systemImage, let role, let action):
                Button(title, systemImage: systemImage, role: role, action: action)
            case .divider:
                Divider()
            }
        }
    }

    /// SwiftUI presents .accessibilityActions in reverse declaration order, so `rowActions` is
    /// reversed here (dividers dropped) to have VoiceOver announce them in the intended order:
    /// Mark as Read -> Archive -> Pin -> Mute -> Clear History -> Leave/Delete.
    @ViewBuilder private var chatAccessibilityActions: some View {
        let buttonItems = rowActions.reversed().compactMap { item -> (title: String, action: () -> Void)? in
            guard case .button(let title, _, _, let action) = item else { return nil }
            return (title, action)
        }
        ForEach(Array(buttonItems.enumerated()), id: \.offset) { _, item in
            Button(item.title, action: item.action)
        }
    }
}
