// ChatInfoInviteLinkEditView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's New Link and Edit Link screen, in its order: a name, admin approval, an expiry
/// and a member limit, and revoking an existing link.
struct ChatInfoInviteLinkEditView: View {
    // MARK: Lifecycle

    init(store: TelegramInviteLinksStore, link: ChatInviteLink?, isChannel: Bool) {
        self.store = store
        self.link = link
        self.isChannel = isChannel
        let draft = link.map { TelegramInviteLinkDraft($0) } ?? TelegramInviteLinkDraft()
        _draft = State(initialValue: draft)
        self.originalDraft = draft
    }

    // MARK: Internal

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: .inviteLinkNamePlaceholder), text: $draft.name)
                        .onChange(of: draft.name) { _, name in
                            // Telegram's field stops at the longest name it accepts.
                            if name.count > TelegramInviteLinkDraft.maximumNameLength {
                                draft.name = String(name.prefix(TelegramInviteLinkDraft.maximumNameLength))
                            }
                        }
                } header: {
                    Text(.inviteLinkNameHeader)
                } footer: {
                    Text(.inviteLinkNameFooter)
                }
                // Like Telegram: a public channel has no approval, and a public group only when
                // it already asks for it.
                if !(store.isPublic && isChannel) {
                    Section {
                        Toggle(
                            isChannel ? .inviteLinkApproveSubscribers : .inviteLinkApproveMembers,
                            isOn: $draft.createsJoinRequest,
                        )
                        .disabled(approvalUnavailable)
                    } footer: {
                        Text(approvalUnavailable
                            ? .inviteLinkApprovalPublicGroupUnavailable
                            : .inviteLinkApprovalFooter)
                    }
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
                    } else {
                        LabeledContent(
                            .inviteLinkExpiryDate,
                            value: draft.expiryDate?.formatted(date: .abbreviated, time: .shortened)
                                ?? String(localized: .inviteLinkExpiryNever),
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
                        Button(.inviteLinkRevokeLink, role: .destructive) { showsRevokeConfirmation = true }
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

    private var approvalUnavailable: Bool {
        store.isPublic && !isChannel && !store.joinsByRequest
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
