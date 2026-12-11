// ChatInfoDiscussionNewGroupView.swift

import PhotosUI
import SwiftUI

/// Telegram's Create New Group from a channel's Discussion screen: a photo and a name, then the
/// new group becomes the channel's discussion group.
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
                        Text(photoData == nil ? .chatEditSetNewPhoto : .chatEditChooseDifferentPhoto)
                    }
                    TextField(String(localized: .newChatGroupName), text: $title)
                } footer: {
                    Text(.discussionFooter)
                }
            }
            .disabled(discussion.isWorking)
            .navigationTitle(Text(.discussionCreateGroup))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
        }
        .interactiveDismissDisabled(discussion.isWorking)
        .task(id: pickedPhotoItem) { await loadPickedPhoto() }
        .alert(Text(.newChatCouldntCreateGroup), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var pickedPhotoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var errorMessage: String?
    @State private var showsError = false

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
                try await discussion.createAndLink(title: trimmedTitle, photoData: photoData)
                onCreated()
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
