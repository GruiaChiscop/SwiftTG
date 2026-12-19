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
                    Picker(selection: $draft.presetExpiry) {
                        ForEach(expiryChoices, id: \.self) { expiry in
                            Text(title(for: expiry)).tag(Optional(expiry))
                        }
                    } label: {
                        Text(.inviteLinkTimeLimitHeader)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if draft.expiry == .custom {
                        DatePicker(
                            selection: $draft.customExpiry,
                            in: Foundation.Date.now...,
                            displayedComponents: .date,
                        ) {
                            Text(.inviteLinkExpiryDate)
                        }
                        DatePicker(
                            selection: $draft.customExpiry,
                            in: Foundation.Date.now...,
                            displayedComponents: .hourAndMinute,
                        ) {
                            Text(.inviteLinkExpiryTime)
                        }
                    } else {
                        // Like Telegram, tapping the date picks one by hand.
                        Button {
                            draft.chooseCustomExpiry()
                        } label: {
                            LabeledContent(
                                .inviteLinkExpiryDate,
                                value: draft.expiryDate?.formatted(date: .abbreviated, time: .shortened)
                                    ?? String(localized: .inviteLinkExpiryNever),
                            )
                        }
                        .tint(.primary)
                    }
                } header: {
                    Text(.inviteLinkTimeLimitHeader)
                } footer: {
                    Text(.inviteLinkTimeLimitFooter)
                }
                if !draft.createsJoinRequest {
                    Section {
                        Picker(selection: $draft.presetUses) {
                            ForEach(usesChoices, id: \.self) { limit in
                                Text(title(for: limit)).tag(Optional(limit))
                            }
                        } label: {
                            Text(.inviteLinkUsersLimitHeader)
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                        LabeledContent {
                            TextField(
                                String(localized: .inviteLinkNumberOfUses),
                                value: $draft.typedUses,
                                format: .number,
                                prompt: Text(.inviteLinkUnlimited),
                            )
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                        } label: {
                            Text(.inviteLinkNumberOfUses)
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
                    .alert(Text(verbatim: ""), isPresented: $showsRevokeConfirmation) {
                        Button(.inviteLinkRevokeLink, role: .destructive) { run { try await store.revoke(link) } }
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
                // Like Telegram, a close button and a Done that's ready from the start.
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(role: .confirm, action: save)
                            .disabled(!draft.isValid)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isSaving || draft != originalDraft)
        .alert(Text(verbatim: ""), isPresented: $showsError) {} message: {
            Text(.commonErrorTryLater)
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var draft: TelegramInviteLinkDraft
    @State private var isSaving = false
    @State private var showsRevokeConfirmation = false
    @State private var showsError = false

    private let store: TelegramInviteLinksStore
    private let link: ChatInviteLink?
    private let isChannel: Bool
    private let originalDraft: TelegramInviteLinkDraft

    private var approvalUnavailable: Bool {
        store.isPublic && !isChannel && !store.joinsByRequest
    }

    /// Telegram's choices, in its order.
    private var expiryChoices: [TelegramInviteLinkDraft.Expiry] {
        [.hour, .day, .week, .never]
    }

    private var usesChoices: [TelegramInviteLinkDraft.UsesLimit] {
        TelegramInviteLinkDraft.presetUses.map { .preset($0) } + [.unlimited]
    }

    private func title(for expiry: TelegramInviteLinkDraft.Expiry) -> String {
        switch expiry {
        case .hour: String(localized: .inviteLinkExpiryOneHour)
        case .day: String(localized: .inviteLinkExpiryOneDay)
        case .week: String(localized: .inviteLinkExpiryOneWeek)
        case .custom, .never: String(localized: .inviteLinkNoLimit)
        }
    }

    private func title(for limit: TelegramInviteLinkDraft.UsesLimit) -> String {
        switch limit {
        case .preset(let count): count.formatted()
        case .custom, .unlimited: String(localized: .inviteLinkNoLimit)
        }
    }

    private func save() {
        // Like Telegram, saving an unchanged link just closes.
        guard link == nil || draft != originalDraft else {
            dismiss()
            return
        }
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
                showsError = true
            }
        }
    }
}
