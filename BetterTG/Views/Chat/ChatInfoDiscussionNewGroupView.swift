// ChatInfoDiscussionNewGroupView.swift

import PhotosUI
import SwiftUI

/// Telegram's New Group screen opened from a channel's Discussion screen: a photo, a name and the
/// auto-delete time, then the new group becomes the channel's discussion group.
struct ChatInfoDiscussionNewGroupView: View {
    // MARK: Lifecycle

    init(discussion: TelegramDiscussionGroup, defaultTitle: String, onCreated: @escaping () -> Void) {
        self.discussion = discussion
        self.onCreated = onCreated
        _title = State(initialValue: defaultTitle)
    }

    // MARK: Internal

    let discussion: TelegramDiscussionGroup
    let onCreated: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                        Text(photoData == nil ? .newChatAddPhoto : .newChatChangePhoto)
                    }
                    TextField(String(localized: .newChatGroupName), text: $title)
                }
                Section {
                    Picker(.discussionNewGroupAutoDelete, selection: $autoDeleteTime) {
                        ForEach(autoDeleteOptions, id: \.self) { seconds in
                            Text(ChatInfoView.autoDeleteLabel(seconds)).tag(seconds)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Button(.autoDeleteSetCustomTime) { showsCustomTime = true }
                } footer: {
                    Text(.discussionNewGroupAutoDeleteFooter)
                }
            }
            .disabled(discussion.isWorking)
            .navigationTitle(Text(.newChatNewGroupTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
        }
        .interactiveDismissDisabled(discussion.isWorking)
        .task(id: pickedPhotoItem) { await loadPickedPhoto() }
        .task { autoDeleteTime = await discussion.defaultAutoDeleteTime() }
        .sheet(isPresented: $showsCustomTime) {
            ChatInfoAutoDeleteCustomTimeView(currentTime: autoDeleteTime) { autoDeleteTime = $0 }
        }
        .sheet(item: $oldChats) { store in
            ChatInfoOldChatsView(store: store)
        }
        // Like Telegram, any other failure says so without a title and closes the screen.
        .alert(Text(verbatim: ""), isPresented: $showsError) {
            Button(.commonOK) { dismiss() }
        } message: {
            Text(.commonErrorTryLater)
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var pickedPhotoItem: PhotosPickerItem?
    @State private var photoData: Data?
    /// Like Telegram, starts at the user's default auto-delete time.
    @State private var autoDeleteTime = 0
    @State private var showsError = false
    @State private var showsCustomTime = false
    @State private var oldChats: TelegramOldChats?

    /// Telegram's presets, plus the default when it's something else.
    private var autoDeleteOptions: [Int] {
        let presets = ChatInfoView.autoDeletePresets.map(\.seconds)
        return presets.contains(autoDeleteTime) ? presets : presets + [autoDeleteTime]
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(.commonCancel) { dismiss() }
                .disabled(discussion.isWorking)
        }
        ToolbarItem(placement: .confirmationAction) {
            if discussion.isWorking {
                ProgressView()
            } else {
                Button(.newChatCreate, action: create)
                    .disabled(trimmedTitle.isEmpty)
            }
        }
    }

    private func loadPickedPhoto() async {
        guard let pickedPhotoItem,
              let data = try? await pickedPhotoItem.loadTransferable(type: Data.self) else { return }
        photoData = data
    }

    private func create() {
        Task {
            do {
                try await discussion.createAndLink(
                    title: trimmedTitle,
                    photoData: photoData,
                    messageAutoDeleteTime: autoDeleteTime,
                )
                onCreated()
                dismiss()
            } catch where TelegramOldChats.isTooManyChats(error) {
                // Like Telegram, too many groups and channels opens the list to leave some.
                oldChats = discussion.oldChats(intent: .create)
            } catch {
                showsError = true
            }
        }
    }
}
