// ChatInfoRestrictMemberView.swift

import SwiftUI
import TDLibKit

/// Telegram's Exception screen: what one member of a group may do, for how long, and deleting
/// the exception. In member mode it's Telegram's Member screen, which a group's member list
/// opens: what the member may do and their tag.
struct ChatInfoRestrictMemberView: View {
    // MARK: Lifecycle

    /// `onAdded` gets Telegram's "Exception Added" toast when saving made a new exception.
    init(
        chatId: Int64,
        member: TelegramChatInfoMember,
        service: any TelegramService,
        onAdded: @escaping (String) -> Void,
    ) {
        self.init(
            chatId: chatId,
            memberId: member.id,
            isRestricted: member.standing == .restricted,
            service: service,
            onAdded: onAdded,
        )
    }

    init(
        chatId: Int64,
        memberId: MessageSender,
        isRestricted: Bool = false,
        service: any TelegramService,
        onAdded: @escaping (String) -> Void,
    ) {
        self.memberName = ""
        self.isRestricted = isRestricted
        self.onAdded = onAdded
        _editor = State(initialValue: TelegramRestrictionEditor(chatId: chatId, memberId: memberId, service: service))
    }

    /// Telegram's Member screen for someone in a group's member list.
    init(chatId: Int64, memberSettingsFor member: TelegramChatInfoMember, service: any TelegramService) {
        self.memberName = member.name
        self.isRestricted = member.standing == .restricted
        self.onAdded = { _ in }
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
                        Button(saveTitle) { run(editor.save) }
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
            .opensUserProfile($profileUserId)
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var editor: TelegramRestrictionEditor
    @State private var loadFailed = false
    @State private var errorMessage: String?
    @State private var showsError = false
    @State private var showsDeleteConfirmation = false
    @State private var profileUserId: Int64?

    private let memberName: String
    /// What the list this was opened from knows, until the screen loads.
    private let isRestricted: Bool
    private let onAdded: (String) -> Void

    private var isNewException: Bool { editor.isLoaded ? editor.isNewException : !isRestricted }

    private var saveTitle: LocalizedStringResource {
        isNewException && !editor.isMemberMode ? .addExceptionTitle : .exceptionSaveChanges
    }

    private var title: LocalizedStringResource {
        if editor.isMemberMode {
            return .memberSettingsTitle
        }
        return isNewException ? .exceptionNewTitle : .exceptionTitle
    }

    @ViewBuilder private var content: some View {
        if editor.isLoaded {
            if let user = editor.user {
                Section {
                    Button { profileUserId = user.id } label: {
                        ChatInfoMemberPickRow(member: TelegramChatInfoMember(user: user))
                    }
                    .buttonStyle(.plain)
                }
            }
            Section {
                ChatInfoMemberPermissionToggles(
                    permissions: $editor.permissions,
                    isForum: editor.isForum,
                    lockedReason: { editor.lockedReason(for: $0).map { String(localized: $0) } },
                )
            } header: {
                Text(.exceptionHeader)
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
                    in: Calendar.current.startOfDay(for: .now)...,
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
        let day: TimeInterval = 24 * 60 * 60
        return switch duration {
        case .forever: String(localized: .exceptionForever)
        case .day: telegramIntervalText(day)
        case .week: telegramIntervalText(7 * day)
        case .month: telegramIntervalText(30 * day)
        case .custom: String(localized: .exceptionCustom)
        case .until(let date): telegramIntervalText(date.timeIntervalSinceNow)
        }
    }

    private func load() async {
        // Coming back from the person's profile keeps the changes made so far.
        guard !editor.isLoaded else { return }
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
                if editor.didAddException {
                    onAdded(String(localized: .exceptionAdded))
                }
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
