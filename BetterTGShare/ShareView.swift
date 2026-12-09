// ShareView.swift

import SwiftUI

// MARK: - ShareAttachmentPreview

/// A file already staged to disk by `ShareViewController.stageFile` - just enough to show the user
/// what's about to be sent, before they've committed to a chat.
struct ShareAttachmentPreview: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let kind: Kind

    enum Kind {
        case photo
        case video
        case document
    }
}

// MARK: - ShareView

struct ShareView: View {
    // MARK: Lifecycle

    init(
        cachedChats: [ShareTargetChat],
        initialComment: String,
        attachments: [ShareAttachmentPreview],
        onSend: @escaping ([Int64], String) -> Void,
        onCancel: @escaping () -> Void,
    ) {
        self.cachedChats = cachedChats
        _comment = State(initialValue: initialComment)
        self.attachments = attachments
        self.onSend = onSend
        self.onCancel = onCancel
    }

    // MARK: Internal

    let cachedChats: [ShareTargetChat]
    let attachments: [ShareAttachmentPreview]
    let onSend: ([Int64], String) -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            List {
                if !attachments.isEmpty {
                    Section {
                        ForEach(attachments) { attachment in
                            attachmentRow(attachment)
                        }
                    }
                }

                Section {
//                    TextField("Add a Caption", text: $comment, axis: .vertical)
                } footer: {
                    // The main app doesn't send this on its own the instant you tap Send here (see
                    // `ShareViewController.send` / `RootVM.processPendingShareRequests`) - a Share
                    // Extension can't launch its containing app, so the request just sits staged in
                    // the App Group container until SwiftTG itself is next opened or foregrounded.
                    Text(.shareExtensionDeliveryNote)
                }

                if cachedChats.isEmpty {
                    Section {
                        ContentUnavailableView(
                            String(localized: .shareExtensionNoChats),
                            systemImage: "bubble.left.and.bubble.right",
                            description: Text(.shareExtensionNoChatsMessage),
                        )
                    }
                } else {
                    Section {
                        ForEach(filteredChats) { chat in
                            chatRow(chat)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: Text(.shareExtensionSearchChats))
            .navigationTitle(Text(.shareExtensionTitle))
            .navigationBarTitleDisplayMode(.inline)
            // Says plainly what the footer note says, since a VoiceOver user easily misses that
            // note: nothing goes until SwiftTG is opened. Sending happens on OK.
            .alert(Text(.shareExtensionOpenAppTitle), isPresented: $showsOpenAppAlert) {
                Button(.shareExtensionOK, action: send)
            } message: {
                Text(.shareExtensionOpenAppMessage)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.shareExtensionCancel, role: .cancel) { onCancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button(.shareExtensionSend) {
                            showsOpenAppAlert = true
                        }
                        .disabled(selectedChatIds.isEmpty)
                    }
                }
            }
        }
    }

    // MARK: Private

    @State private var comment: String
    @State private var isSending = false
    @State private var showsOpenAppAlert = false
    @State private var query = ""
    @State private var selectedChatIds = Set<Int64>()

    private var filteredChats: [ShareTargetChat] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedQuery.isEmpty else { return cachedChats }
        return cachedChats.filter { $0.title.localizedCaseInsensitiveContains(normalizedQuery) }
    }

    private func chatRow(_ chat: ShareTargetChat) -> some View {
        let isSelected = selectedChatIds.contains(chat.id)
        return Button {
            toggle(chat)
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(chat.isSavedMessages
                        ? AnyShapeStyle(Color.accentColor.gradient)
                        : AnyShapeStyle(Color(telegramAvatarId: chat.id)))
                        .overlay {
                            if chat.isSavedMessages {
                                Image(systemName: "bookmark.fill")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                            } else {
                                Text(String(chat.title.prefix(1)).uppercased())
                                    .font(.headline)
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 40, height: 40)
                        .accessibilityHidden(true)

                Text(chat.title)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSending)
    }

    @ViewBuilder
    private func attachmentRow(_ attachment: ShareAttachmentPreview) -> some View {
        switch attachment.kind {
        case .photo, .video:
            // Like Telegram's share sheet: just the picture, no file name.
            ShareAttachmentThumbnail(attachment: attachment)
                .accessibilityElement()
                .accessibilityLabel(Text(attachment.kind == .photo ? .shareExtensionPhotoAttachment : .shareExtensionVideoAttachment))
        case .document:
            HStack(spacing: 12) {
                Image(systemName: "doc.fill")
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)

                Text(attachment.name)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(.shareExtensionDocument(attachment.name)))
        }
    }

    private func send() {
        isSending = true
        onSend(Array(selectedChatIds), comment.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func toggle(_ chat: ShareTargetChat) {
        if !selectedChatIds.insert(chat.id).inserted {
            selectedChatIds.remove(chat.id)
        }
    }
}
