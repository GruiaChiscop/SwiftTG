// ScheduledMessagesView.swift

import SwiftUI
import TDLibKit

struct ScheduledMessagesView: View {
    // MARK: Internal

    var body: some View {
        NavigationStack {
            Group {
                if chatVM.isLoadingScheduledMessages, chatVM.scheduledMessages.isEmpty {
                    ProgressView(.scheduledMessagesLoading)
                } else if chatVM.scheduledMessages.isEmpty {
                    ContentUnavailableView(
                        String(localized: .scheduledMessagesEmpty),
                        systemImage: "clock",
                        description: Text(.scheduledMessagesEmptyMessage),
                    )
                } else {
                    List(chatVM.scheduledMessages, id: \.id) { message in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(telegramMessageContentDescription(message))
                                .foregroundStyle(.primary)
                                .lineLimit(3)
                            Text(telegramScheduledMessageTimeDescription(message.schedulingState))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                        .swipeActions(edge: .trailing) {
                            Button(.scheduledMessagesDelete, systemImage: "trash", role: .destructive) {
                                chatVM.deleteScheduledMessage(message)
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button(.scheduledMessagesSendNow, systemImage: "paperplane") {
                                chatVM.sendScheduledMessageNow(message)
                            }
                            .tint(.blue)
                            Button(.scheduledMessagesReschedule, systemImage: "clock") {
                                rescheduledMessage = message
                            }
                            .tint(.orange)
                        }
                        .contextMenu {
                            Button(.scheduledMessagesSendNow, systemImage: "paperplane") {
                                chatVM.sendScheduledMessageNow(message)
                            }
                            Button(.scheduledMessagesReschedule, systemImage: "clock") {
                                rescheduledMessage = message
                            }
                            Button(.scheduledMessagesDelete, systemImage: "trash", role: .destructive) {
                                chatVM.deleteScheduledMessage(message)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(Text(.scheduledMessagesTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(.commonDone, action: dismiss.callAsFunction)
                }
            }
            .alert(
                Text(.scheduledMessagesErrorTitle),
                isPresented: Binding(
                    get: { chatVM.scheduledMessagesError != nil },
                    set: { isPresented in
                        if !isPresented {
                            chatVM.scheduledMessagesError = nil
                        }
                    },
                ),
            ) {
                Button(.commonOK) {}
            } message: {
                Text(chatVM.scheduledMessagesError ?? "")
            }
            .sheet(item: $rescheduledMessage) { message in
                ScheduleSendView(title: .scheduleSendRescheduleTitle, allowsSendWhenOnline: chatVM.customChat.user != nil) {
                    schedulingState in
                    chatVM.rescheduleMessage(message, to: schedulingState)
                }
            }
            .task { chatVM.refreshScheduledMessages() }
            .refreshable { chatVM.refreshScheduledMessages() }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @Environment(ChatVM.self) private var chatVM
    @State private var rescheduledMessage: Message?
}
