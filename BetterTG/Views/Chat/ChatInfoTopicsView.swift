// ChatInfoTopicsView.swift

import SwiftUI

/// Telegram's Topics screen: turning topics on, and whether they show as tabs or a list. Like
/// Telegram, the change applies once, on leaving the screen.
struct ChatInfoTopicsView: View {
    // MARK: Internal

    @Bindable var editor: TelegramCommunityEditor

    /// Gets the chat's id once topics were turned on or off.
    let onToggle: (Int64) -> Void

    var body: some View {
        Form {
            Section {
                Toggle(.topicsEnable, isOn: $editor.draft.isForum)
            } footer: {
                Text(.chatEditTopicsFooter)
            }
            if editor.draft.isForum {
                Section {
                    Picker(.topicsDisplayAs, selection: $editor.draft.hasForumTabs) {
                        Text(.topicsTabs).tag(true)
                        Text(.topicsList).tag(false)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text(.topicsDisplayAs)
                } footer: {
                    Text(.topicsDisplayAsFooter)
                }
            }
        }
        .navigationTitle(Text(.chatEditTopics))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear(perform: apply)
    }

    // MARK: Private

    /// Telegram doesn't report a failure here; the switches go back to what's saved.
    private func apply() {
        Task { [editor, onToggle] in
            if await (try? editor.applyTopics()) == true {
                onToggle(editor.chatId)
            }
        }
    }
}
