// ChatInfoMemberTagView.swift

import SwiftUI
import TDLibKit

/// Telegram's Member Tag screen (`ChatParticipantRightsScreen` for a tag): one field, and a
/// button that says what saving does.
struct ChatInfoMemberTagView: View {
    // MARK: Lifecycle

    init(
        chatId: Int64,
        member: TelegramChatInfoMember,
        isCurrentUser: Bool,
        service: any TelegramService,
        onSaved: @escaping (String) -> Void,
    ) {
        self.chatId = chatId
        self.member = member
        self.isCurrentUser = isCurrentUser
        self.service = service
        self.onSaved = onSaved
        _tag = State(initialValue: member.tag)
    }

    // MARK: Internal

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: .memberTagPlaceholder), text: $tag)
                        .onSubmit(save)
                } footer: {
                    Text(isCurrentUser ? .memberTagFooterYou : .adminMemberTagFooter(member.name))
                }
            }
            .disabled(isSaving)
            .navigationTitle(Text(.adminMemberTag))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(saveTitle, action: save)
                    }
                }
            }
            // Like Telegram, the field takes no emoji and at most 16 characters.
            .onChange(of: tag) { _, newValue in
                let sanitized = telegramSanitizedMemberTag(newValue)
                if sanitized != newValue {
                    tag = sanitized
                }
            }
            // Like Telegram, a failure says so without a title.
            .alert(Text(verbatim: ""), isPresented: $showsError) {} message: {
                Text(.commonErrorTryLater)
            }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var tag: String
    @State private var isSaving = false
    @State private var showsError = false

    private let chatId: Int64
    private let member: TelegramChatInfoMember
    private let isCurrentUser: Bool
    private let service: any TelegramService
    private let onSaved: (String) -> Void

    private var trimmedTag: String { tag.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Telegram's button names what happens: Add Later with nothing to save, then Add, Remove
    /// or Edit Tag.
    private var saveTitle: LocalizedStringResource {
        switch (member.tag.isEmpty, trimmedTag.isEmpty) {
        case (true, true): .memberTagAddLater
        case (true, false): .memberTagAdd
        case (false, true): .memberTagRemove
        case (false, false): .memberTagEdit
        }
    }

    private func save() {
        let newTag = trimmedTag
        guard newTag != member.tag, case .messageSenderUser(let user) = member.id else {
            dismiss()
            return
        }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await telegramSetMemberTag(newTag, chatId: chatId, userId: user.userId, service: service)
                // Like Telegram: what changed, and the new tag.
                let message =
                    if newTag.isEmpty {
                        String(localized: .toastMemberTagRemoved)
                    } else if member.tag.isEmpty {
                        String(localized: .toastMemberTagAdded(newTag))
                    } else {
                        String(localized: .toastMemberTagEdited(newTag))
                    }
                onSaved(message)
                dismiss()
            } catch {
                showsError = true
            }
        }
    }
}
