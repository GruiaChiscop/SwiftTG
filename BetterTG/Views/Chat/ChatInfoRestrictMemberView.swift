// ChatInfoRestrictMemberView.swift

import SwiftUI
import TDLibKit

/// Telegram's Exception screen: what one member of a group may do, for how long, and deleting
/// the exception.
struct ChatInfoRestrictMemberView: View {
    // MARK: Lifecycle

    init(chatId: Int64, member: TelegramChatInfoMember, service: any TelegramService) {
        _editor = State(initialValue: TelegramRestrictionEditor(chatId: chatId, memberId: member.id, service: service))
    }

    // MARK: Internal

    var body: some View {
        Form { content }
            .disabled(editor.isSaving)
            .navigationTitle(Text(editor.isNewException ? .exceptionNewTitle : .exceptionTitle))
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

    @ViewBuilder private var content: some View {
        if editor.isLoaded {
            Section {
                ChatInfoMemberPermissionToggles(
                    permissions: $editor.permissions,
                    isForum: editor.isForum,
                    isEnabled: { editor.defaultPermissions[keyPath: $0] },
                )
            } header: {
                Text(.exceptionHeader)
            } footer: {
                Text(.exceptionFooter)
            }
            Section {
                Picker(.exceptionDuration, selection: $editor.duration) {
                    ForEach(editor.durations, id: \.self) { duration in
                        Text(title(for: duration)).tag(duration)
                    }
                }
                .pickerStyle(.navigationLink)
            }
            if !editor.isNewException {
                Section {
                    Button(.exceptionDelete, role: .destructive) { run(editor.deleteException) }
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

    private func title(for duration: TelegramRestrictionEditor.Duration) -> String {
        switch duration {
        case .forever: String(localized: .exceptionForever)
        case .day: String(localized: .exceptionOneDay)
        case .week: String(localized: .exceptionOneWeek)
        case .month: String(localized: .exceptionOneMonth)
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
