// ChatInfoReactionsView.swift

import SwiftUI

/// Telegram's Reactions screen for a group or channel. Groups choose all, some or no reactions;
/// channels switch reactions on and also set how many a post can get and whether paid reactions
/// are allowed. The emoji are in an Available Reactions disclosure group. Part of the Edit
/// screen, so changes apply on its Done.
struct ChatInfoReactionsView: View {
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
    }

    // MARK: Private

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
            }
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

    private func receiveActiveEmojis(_ emojis: [String]) {
        if !emojis.isEmpty {
            editor.setActiveReactionEmojis(emojis)
        }
    }
}
