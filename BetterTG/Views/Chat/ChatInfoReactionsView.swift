// ChatInfoReactionsView.swift

import SwiftUI

/// Telegram's Reactions screen for a group or channel. Groups choose all, some or no reactions;
/// channels switch reactions on, add custom emoji, and set how many a post can get and whether
/// paid reactions are allowed. The emoji are in an Available Reactions disclosure group. Like
/// Telegram, a group's choice applies on leaving; a channel's on Update Reactions, and leaving
/// with changes asks first.
struct ChatInfoReactionsView: View {
    // MARK: Lifecycle

    init(editor: TelegramCommunityEditor, isChannel: Bool, service: any TelegramService) {
        self.editor = editor
        self.isChannel = isChannel
        self.service = service
        _customEmoji = State(initialValue: TelegramCustomEmojiReactions(chatId: editor.chatId, service: service))
    }

    // MARK: Internal

    @Bindable var editor: TelegramCommunityEditor

    let isChannel: Bool
    let service: any TelegramService

    var body: some View {
        Form {
            if isChannel {
                channelSections
            } else {
                groupSections
            }
        }
        .onReceive(service.activeEmojiReactionsPublisher, perform: receiveActiveEmojis)
        .navigationTitle(Text(.chatInfoReactions))
        .navigationBarTitleDisplayMode(.inline)
        .modifier(ChatInfoUnsavedReactionsGuard(
            isGuarding: isChannel && editor.hasReactionChanges && editor.draft.reactions.mode != .none,
            isApplying: isApplying,
            onApply: { apply() },
            onDiscard: leave,
        ))
        .toolbar {
            if isChannel {
                ToolbarItem(placement: .bottomBar) {
                    Button(.chatReactionsUpdate) { apply() }
                        .disabled(isApplying)
                }
            }
        }
        .navigationDestination(isPresented: $showsCustomPicker) {
            ChatInfoCustomEmojiPickerView(reactions: $editor.draft.reactions, store: customEmoji, service: service)
        }
        .task(id: isChannel) {
            if isChannel {
                await customEmoji.loadBoostLevel()
            }
        }
        .task(id: editor.draft.reactions.customEmojiIds) {
            await customEmoji.loadPicked(editor.draft.reactions.customEmojiIds)
        }
        .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var customEmoji: TelegramCustomEmojiReactions
    @State private var showsCustomPicker = false
    @State private var isApplying = false
    @State private var errorMessage: String?
    @State private var showsError = false

    private var reactions: TelegramReactionSettings { editor.draft.reactions }

    @ViewBuilder private var groupSections: some View {
        Section {
            Picker(.chatInfoReactions, selection: $editor.draft.reactions.mode) {
                Text(.chatReactionsAll).tag(TelegramReactionSettings.Mode.all)
                Text(.chatReactionsSome).tag(TelegramReactionSettings.Mode.some)
                Text(.chatReactionsNone).tag(TelegramReactionSettings.Mode.none)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text(.chatReactionsAvailableHeader)
        } footer: {
            switch reactions.mode {
            case .all: Text(.chatReactionsAllFooter)
            case .some: Text(.chatReactionsSomeFooter)
            case .none: Text(.chatReactionsNoneFooter)
            }
        }
        if reactions.mode == .some {
            Section {
                ChatInfoReactionEmojiGroup(reactions: $editor.draft.reactions, service: service)
            }
        }
    }

    @ViewBuilder private var channelSections: some View {
        Section {
            Toggle(.chatReactionsAllow, isOn: $editor.draft.reactions.isEnabled)
        } footer: {
            Text(.chatReactionsAllowChannelFooter)
        }
        if reactions.mode != .none {
            Section {
                ChatInfoReactionEmojiGroup(reactions: $editor.draft.reactions, service: service)
            } header: {
                Text(.chatReactionsAvailableHeader)
            }
            customEmojiSection
            Section {
                Stepper(
                    value: $editor.draft.reactions.maxReactionCount,
                    in: TelegramReactionSettings.maxReactionCountRange,
                ) {
                    Text(.chatReactionsMaxCountValue(reactions.maxReactionCount))
                }
            } header: {
                Text(.chatReactionsMaxCountHeader)
            } footer: {
                Text(.chatReactionsMaxCountFooter)
            }
            if editor.canEnablePaidReactions {
                Section {
                    Toggle(.chatReactionsPaid, isOn: $editor.draft.reactions.allowsPaid)
                } footer: {
                    Text(.chatReactionsPaidFooter)
                }
            }
        }
    }

    private var customEmojiSection: some View {
        Section {
            ForEach(editor.draft.reactions.customEmojiIds, id: \.self) { id in
                if let sticker = customEmoji.pickedStickers[id] {
                    ChatInfoCustomEmojiRow(sticker: sticker, service: service)
                } else {
                    ProgressView()
                }
            }
            .onDelete { editor.draft.reactions.customEmojiIds.remove(atOffsets: $0) }
            Button(.chatReactionsAddCustom) { showsCustomPicker = true }
        } footer: {
            Text(.chatReactionsCustomFooter)
        }
    }

    /// Update Reactions: applies, then leaves.
    private func apply() {
        isApplying = true
        Task {
            defer { isApplying = false }
            do {
                try await editor.applyReactions()
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }

    private func leave() {
        editor.discardReactions()
        dismiss()
    }

    private func receiveActiveEmojis(_ emojis: [String]) {
        if !emojis.isEmpty {
            editor.setActiveReactionEmojis(emojis)
        }
    }
}
