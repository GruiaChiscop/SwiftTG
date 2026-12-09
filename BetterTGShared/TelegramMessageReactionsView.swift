// TelegramMessageReactionsView.swift

import SwiftUI
import TDLibKit

// MARK: - TelegramMessageReactionsView

/// Telegram's reaction chips (`ReactionButtonListComponent`): a 30pt capsule per reaction, 6pt
/// apart, with its emoji and, above one, its count. Your own reaction is filled. The whole row
/// opens the reaction details.
struct TelegramMessageReactionsView: View {
    static let chipHeight: CGFloat = 30
    static let chipSpacing: CGFloat = 6

    let reactions: [MessageReaction]
    var isOutgoing = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            TelegramReactionChipsLayout(spacing: Self.chipSpacing) {
                ForEach(reactions, id: \.type) { reaction in
                    TelegramReactionChip(reaction: reaction, isOutgoing: isOutgoing)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(telegramReactionDescription(reactions) ?? String(localized: .reactionsTitle))
    }
}

// MARK: - TelegramReactionDetailsView

struct TelegramReactionDetailsView: View {
    // MARK: Internal

    let service: any TelegramService
    let chatId: Int64
    let messageId: Int64
    let canGetAddedReactions: Bool

    var body: some View {
        NavigationStack {
            Group {
                if !canGetAddedReactions {
                    ContentUnavailableView(
                        String(localized: .reactionsHiddenTitle),
                        systemImage: "eye.slash",
                        description: Text(.reactionsHiddenMessage),
                    )
                } else if entries.isEmpty, isLoading {
                    ProgressView(.reactionsLoading)
                } else if entries.isEmpty, let errorMessage {
                    ContentUnavailableView(
                        String(localized: .reactionsLoadFailed),
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorMessage),
                    )
                } else {
                    List {
                        ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                            HStack {
                                Text(entry.senderName)
                                Spacer()
                                Text(telegramReactionSymbol(entry.reaction.type))
                                    .font(.title3)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(.reactionsEntry(entry.senderName, telegramReactionSymbol(entry.reaction.type))))
                            .onAppear {
                                guard index == entries.count - 1 else { return }
                                Task { await loadNextPage() }
                            }
                        }
                        if isLoading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle(Text(.reactionsTitle))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(.commonDone) { dismiss() }
                }
            }
        }
        .frame(minWidth: 320, minHeight: 260)
        .task {
            guard canGetAddedReactions else { return }
            await loadNextPage()
        }
    }

    // MARK: Private

    private struct ReactionEntry {
        let reaction: AddedReaction
        let senderName: String
    }

    @Environment(\.dismiss) private var dismiss
    @State private var entries = [ReactionEntry]()
    @State private var nextOffset: String? = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    @MainActor private func loadNextPage() async {
        guard canGetAddedReactions, !isLoading, let offset = nextOffset else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let page = try await service.getMessageAddedReactions(
                chatId: chatId,
                limit: 100,
                messageId: messageId,
                offset: offset,
                reactionType: nil,
            )
            var newEntries = [ReactionEntry]()
            for reaction in page.reactions {
                let senderName: String =
                    if reaction.isOutgoing {
                        String(localized: .reactionsYou)
                    } else {
                        await TelegramSenderName.displayName(
                            service: service,
                            senderId: reaction.senderId,
                        ) ?? String(localized: .commonUnknown)
                    }
                newEntries.append(ReactionEntry(reaction: reaction, senderName: senderName))
            }
            entries.append(contentsOf: newEntries)
            nextOffset = page.nextOffset.isEmpty ? nil : page.nextOffset
        } catch is CancellationError {
            return
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }
}
