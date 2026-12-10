// ChatInfoInviteLinkEditView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's New Link and Edit Link screen: admin approval, a name, an expiry and a member
/// limit, and revoking an existing link.
struct ChatInfoInviteLinkEditView: View {
    // MARK: Lifecycle

    init(store: TelegramInviteLinksStore, link: ChatInviteLink?, isChannel: Bool) {
        self.store = store
        self.link = link
        self.isChannel = isChannel
        let draft = link.map(TelegramInviteLinkDraft.init) ?? TelegramInviteLinkDraft()
        _draft = State(initialValue: draft)
        self.originalDraft = draft
    }

    // MARK: Internal

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(.inviteLinkRequestApproval, isOn: $draft.createsJoinRequest)
                } footer: {
                    Text(approvalFooter)
                }
                Section {
                    TextField(String(localized: .inviteLinkNamePlaceholder), text: $draft.name)
                } header: {
                    Text(.inviteLinkNameHeader)
                } footer: {
                    Text(.inviteLinkNameFooter)
                }
                Section {
                    Picker(.inviteLinkTimeLimit, selection: $draft.expiry) {
                        ForEach(TelegramInviteLinkDraft.Expiry.allCases, id: \.self) { expiry in
                            Text(title(for: expiry)).tag(expiry)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    if draft.expiry == .custom {
                        DatePicker(
                            String(localized: .inviteLinkExpiryDate),
                            selection: $draft.customExpiry,
                            in: Foundation.Date.now...,
                        )
                    }
                } header: {
                    Text(.inviteLinkTimeLimitHeader)
                } footer: {
                    Text(.inviteLinkTimeLimitFooter)
                }
                if !draft.createsJoinRequest {
                    Section {
                        Picker(.inviteLinkNumberOfUses, selection: $draft.usesLimit) {
                            ForEach(usesLimits, id: \.self) { limit in
                                Text(title(for: limit)).tag(limit)
                            }
                        }
                        .pickerStyle(.navigationLink)
                        if draft.usesLimit == .custom {
                            TextField(
                                String(localized: .inviteLinkCustomNumberOfUses),
                                value: $draft.customUses,
                                format: .number,
                            )
                            .keyboardType(.numberPad)
                        }
                    } header: {
                        Text(.inviteLinkUsersLimitHeader)
                    } footer: {
                        Text(.inviteLinkUsersLimitFooter)
                    }
                }
                if let link {
                    Section {
                        Button(.inviteLinkRevoke, role: .destructive) { showsRevokeConfirmation = true }
                    }
                    .alert(Text(.inviteLinkRevokeTitle), isPresented: $showsRevokeConfirmation) {
                        Button(.inviteLinkRevoke, role: .destructive) { run { try await store.revoke(link) } }
                        Button(.commonCancel, role: .cancel) {}
                    } message: {
                        Text(isChannel ? .inviteLinkRevokeChannelMessage : .inviteLinkRevokeGroupMessage)
                    }
                }
            }
            .disabled(isSaving)
            .navigationTitle(Text(link == nil ? .inviteLinkNewTitle : .inviteLinkEditTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel) { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(link == nil ? .inviteLinkCreate : .inviteLinkSave, action: save)
                            .disabled(!canSave)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isSaving || draft != originalDraft)
        .alert(Text(.inviteLinkActionFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var draft: TelegramInviteLinkDraft
    @State private var isSaving = false
    @State private var showsRevokeConfirmation = false
    @State private var errorMessage: String?
    @State private var showsError = false

    private let store: TelegramInviteLinksStore
    private let link: ChatInviteLink?
    private let isChannel: Bool
    private let originalDraft: TelegramInviteLinkDraft

    private var canSave: Bool {
        (link == nil || draft != originalDraft) && draft.isValid
    }

    private var approvalFooter: LocalizedStringResource {
        switch (draft.createsJoinRequest, isChannel) {
        case (true, true): .inviteLinkApprovalOnChannelFooter
        case (true, false): .inviteLinkApprovalOnGroupFooter
        case (false, true): .inviteLinkApprovalOffChannelFooter
        case (false, false): .inviteLinkApprovalOffGroupFooter
        }
    }

    private var usesLimits: [TelegramInviteLinkDraft.UsesLimit] {
        [.unlimited] + TelegramInviteLinkDraft.presetUses.map { .preset($0) } + [.custom]
    }

    private func title(for expiry: TelegramInviteLinkDraft.Expiry) -> String {
        switch expiry {
        case .never: String(localized: .inviteLinkExpiryNever)
        case .hour: String(localized: .inviteLinkExpiryOneHour)
        case .day: String(localized: .inviteLinkExpiryOneDay)
        case .week: String(localized: .inviteLinkExpiryOneWeek)
        case .custom: String(localized: .inviteLinkCustomOption)
        }
    }

    private func title(for limit: TelegramInviteLinkDraft.UsesLimit) -> String {
        switch limit {
        case .unlimited: String(localized: .inviteLinkUnlimited)
        case .preset(let count): count.formatted()
        case .custom: String(localized: .inviteLinkCustomOption)
        }
    }

    private func save() {
        run { try await store.save(draft, editing: link) }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        isSaving = true
        Task {
            defer { isSaving = false }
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
