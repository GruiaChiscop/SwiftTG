// ChatInfoRestrictMemberView.swift

import SwiftUI
import TDLibKit

/// Telegram's Exception screen: what one member of a group may do, for how long, and deleting
/// the exception. In member mode it's Telegram's Member screen, which a group's member list
/// opens: what the member may do and their tag.
struct ChatInfoRestrictMemberView: View {
    // MARK: Lifecycle

    init(chatId: Int64, member: TelegramChatInfoMember, service: any TelegramService) {
        self.init(chatId: chatId, memberId: member.id, service: service)
    }

    init(chatId: Int64, memberId: MessageSender, service: any TelegramService) {
        self.memberName = ""
        _editor = State(initialValue: TelegramRestrictionEditor(chatId: chatId, memberId: memberId, service: service))
    }

    /// Telegram's Member screen for someone in a group's member list.
    init(chatId: Int64, memberSettingsFor member: TelegramChatInfoMember, service: any TelegramService) {
        self.memberName = member.name
        _editor = State(initialValue: TelegramRestrictionEditor(
            chatId: chatId,
            memberId: member.id,
            isMemberMode: true,
            service: service,
        ))
    }

    // MARK: Internal

    var body: some View {
        Form { content }
            .disabled(editor.isSaving)
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if editor.isSaving {
                        ProgressView()
                    } else {
                        Button(.commonDone) { run(editor.save) }
                            .disabled(!editor.isLoaded || !editor.canSave)
                    }
                }
            }
            .task { await load() }
            // Telegram asks first, with only the action and Cancel.
            .alert(Text(.exceptionDelete), isPresented: $showsDeleteConfirmation) {
                Button(.exceptionDelete, role: .destructive) { run(editor.deleteException) }
                Button(.commonCancel, role: .cancel) {}
            }
            .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
                Text(errorMessage ?? "")
            }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var editor: TelegramRestrictionEditor
    @State private var loadFailed = false
    @State private var errorMessage: String?
    @State private var showsError = false
    @State private var showsDeleteConfirmation = false

    private let memberName: String

    private var title: LocalizedStringResource {
        if editor.isMemberMode {
            return .memberSettingsTitle
        }
        return editor.isNewException ? .exceptionNewTitle : .exceptionTitle
    }

    @ViewBuilder private var content: some View {
        if editor.isLoaded {
            Section {
                ChatInfoMemberPermissionToggles(
                    permissions: $editor.permissions,
                    isForum: editor.isForum,
                    lockedReason: { editor.defaultPermissions[keyPath: $0]
                        ? nil
                        : String(localized: .permissionLockedByDefault)
                    },
                )
                // Like Telegram, someone who can't restrict members sees the permissions but
                // can't change them.
                .disabled(!editor.canRestrict)
            } header: {
                Text(.exceptionHeader)
            } footer: {
                Text(.exceptionFooter)
            }
            if editor.isMemberMode {
                if editor.canEditTag {
                    Section {
                        TextField(String(localized: .adminMemberTagPlaceholder), text: $editor.tag)
                            // Like Telegram, the field takes no emoji and at most 16 characters.
                                .onChange(of: editor.tag) { _, newValue in
                                    let sanitized = telegramSanitizedMemberTag(newValue)
                                    if sanitized != newValue {
                                        editor.tag = sanitized
                                    }
                                }
                    } header: {
                        Text(.adminMemberTag)
                    } footer: {
                        Text(.adminMemberTagFooter(memberName))
                    }
                }
            } else {
                durationSection
                if !editor.isNewException {
                    Section {
                        Button(.exceptionDelete, role: .destructive) { showsDeleteConfirmation = true }
                    }
                }
            }
        } else if loadFailed {
            ContentUnavailableView(
                String(localized: .chatInfoUnavailableTitle),
                systemImage: "exclamationmark.triangle",
                description: Text(.chatInfoUnavailableMessage),
            )
        } else {
            ProgressView(.chatInfoLoading)
                .frame(maxWidth: .infinity)
        }
    }

    private var durationSection: some View {
        Section {
            Picker(.exceptionDuration, selection: $editor.duration) {
                ForEach(editor.durations, id: \.self) { duration in
                    Text(title(for: duration)).tag(duration)
                }
            }
            .pickerStyle(.navigationLink)
            if editor.duration == .custom {
                DatePicker(
                    .exceptionCustomEndDate,
                    selection: $editor.customEndDate,
                    in: (Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now)...,
                    displayedComponents: .date,
                )
            }
        } footer: {
            if let name = editor.addedByName, let date = editor.addedDate {
                Text(.exceptionAddedBy(name, telegramSymbolicDate(date)))
            }
        }
    }

    private func title(for duration: TelegramRestrictionEditor.Duration) -> String {
        switch duration {
        case .forever: String(localized: .exceptionForever)
        case .day: String(localized: .exceptionOneDay)
        case .week: String(localized: .exceptionOneWeek)
        case .month: String(localized: .exceptionOneMonth)
        case .custom: String(localized: .exceptionCustom)
        case .until(let date): String(localized: .exceptionUntil(date.formatted(date: .abbreviated, time: .shortened)))
        }
    }

    private func load() async {
        do {
            try await editor.load()
        } catch {
            loadFailed = true
        }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
