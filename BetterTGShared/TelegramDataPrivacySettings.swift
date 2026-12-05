// TelegramDataPrivacySettings.swift

import SwiftUI
@preconcurrency import TDLibKit

// MARK: - TelegramContactsSyncPreference

/// Whether the app syncs device contacts to Telegram after login (iOS-only). Defaults to on,
/// matching Telegram-iOS's own default - the user turns it off in Data & Privacy to stop syncing.
enum TelegramContactsSyncPreference {
    // MARK: Internal

    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    // MARK: Private

    private static let key = "TelegramContactsSyncPreference.isEnabled"
}

// MARK: - TelegramDataPrivacySettingsView

struct TelegramDataPrivacySettingsView: View {
    // MARK: Internal

    let service: any TelegramService

    var body: some View {
        Form {
            #if os(iOS)
            // Device-contacts sync goes through the global `PermissionsManager.shared` singleton,
            // which only ever wraps the iOS app's single TDLib client - macOS windows each own an
            // independent `MacSessionModel.service` with no equivalent bridge, so this toggle would
            // have nothing to actually turn on there.
            Section {
                Toggle(.dataPrivacySyncContacts, isOn: syncContactsBinding)
                    .disabled(isSyncingContacts)
            } footer: {
                Text(.dataPrivacySyncContactsFooter)
            }
            #endif

            Section {
                Button(.dataPrivacyDeleteSyncedContacts, role: .destructive) {
                    confirmsDeleteContacts = true
                }
                .disabled(isDeletingContacts)
            }

            Section {
                Toggle(.dataPrivacySuggestFrequentContacts, isOn: suggestFrequentContactsBinding)
                    .disabled(!hasLoadedFrequentContactsSetting || isSavingFrequentContactsSetting)
                Button(.dataPrivacyDeleteFrequentContacts, role: .destructive) {
                    confirmsDeleteFrequentContacts = true
                }
                .disabled(isDeletingFrequentContacts)
            } footer: {
                Text(.dataPrivacySuggestFrequentContactsFooter)
            }

            Section {
                Button(.dataPrivacyDeleteCloudDrafts, role: .destructive) {
                    confirmsDeleteDrafts = true
                }
                .disabled(isDeletingDrafts)
            }

            Section {
                Button(.dataPrivacyClearPaymentInfo, role: .destructive) {
                    confirmsClearPaymentInfo = true
                }
                .disabled(isClearingPaymentInfo)
            } footer: {
                Text(.dataPrivacyClearPaymentInfoFooter)
            }
        }
        .navigationTitle(Text(.privacyDataSettings))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .task {
                guard !hasLoaded else { return }
                hasLoaded = true
                await loadFrequentContactsSetting()
            }
            .alert(
                Text(.dataPrivacyDeleteSyncedContactsConfirm),
                isPresented: $confirmsDeleteContacts,
            ) {
                Button(.dataPrivacyDelete, role: .destructive) { Task { await deleteSyncedContacts() } }
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(.dataPrivacyDeleteSyncedContactsMessage)
            }
            .alert(
                Text(.dataPrivacyDeleteFrequentContactsConfirm),
                isPresented: $confirmsDeleteFrequentContacts,
            ) {
                Button(.dataPrivacyDelete, role: .destructive) { Task { await deleteFrequentContacts() } }
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(.dataPrivacyDeleteFrequentContactsMessage)
            }
            .alert(
                Text(.dataPrivacyDeleteCloudDraftsConfirm),
                isPresented: $confirmsDeleteDrafts,
            ) {
                Button(.dataPrivacyDelete, role: .destructive) { Task { await deleteAllCloudDrafts() } }
                Button(.commonCancel, role: .cancel) {}
            } message: {
                Text(.dataPrivacyDeleteCloudDraftsMessage)
            }
            .alert(
                Text(.dataPrivacyClearPaymentInfoConfirm),
                isPresented: $confirmsClearPaymentInfo,
            ) {
                Button(.dataPrivacyClearPaymentOnly, role: .destructive) {
                    Task { await clearPaymentInfo(paymentInfo: true, shippingInfo: false) }
                }
                Button(.dataPrivacyClearShippingOnly, role: .destructive) {
                    Task { await clearPaymentInfo(paymentInfo: false, shippingInfo: true) }
                }
                Button(.dataPrivacyClearBoth, role: .destructive) {
                    Task { await clearPaymentInfo(paymentInfo: true, shippingInfo: true) }
                }
                Button(.commonCancel, role: .cancel) {}
            }
            .alert(statusMessage ?? "", isPresented: statusMessageIsPresented) {
                Button(.commonOK) {}
            }
            .alert(Text(.dataPrivacyRequestFailed), isPresented: errorIsPresented) {
                Button(.commonOK) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    // MARK: Private

    private static let frequentContactsOptionName = "disable_top_chats"
    private static let frequentContactsCategories: [TopChatCategory] = [
        .topChatCategoryUsers,
        .topChatCategoryInlineBots,
    ]

    @State private var confirmsClearPaymentInfo = false
    @State private var confirmsDeleteContacts = false
    @State private var confirmsDeleteDrafts = false
    @State private var confirmsDeleteFrequentContacts = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    @State private var hasLoadedFrequentContactsSetting = false
    @State private var isClearingPaymentInfo = false
    @State private var isDeletingContacts = false
    @State private var isDeletingDrafts = false
    @State private var isDeletingFrequentContacts = false
    @State private var isSavingFrequentContactsSetting = false
    #if os(iOS)
    @State private var isSyncingContacts = false
    @State private var syncContactsEnabled = TelegramContactsSyncPreference.isEnabled
    #endif
    @State private var statusMessage: String?
    @State private var suggestsFrequentContacts = true

    private var errorIsPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    errorMessage = nil
                }
            },
        )
    }

    private var statusMessageIsPresented: Binding<Bool> {
        Binding(
            get: { statusMessage != nil },
            set: { isPresented in
                if !isPresented {
                    statusMessage = nil
                }
            },
        )
    }

    #if os(iOS)
    private var syncContactsBinding: Binding<Bool> {
        Binding(
            get: { syncContactsEnabled },
            set: { newValue in
                syncContactsEnabled = newValue
                TelegramContactsSyncPreference.isEnabled = newValue
                guard newValue else { return }
                Task { await syncContactsNow() }
            },
        )
    }
    #endif

    private var suggestFrequentContactsBinding: Binding<Bool> {
        Binding(
            get: { suggestsFrequentContacts },
            set: { newValue in
                let previousValue = suggestsFrequentContacts
                suggestsFrequentContacts = newValue
                isSavingFrequentContactsSetting = true
                Task {
                    defer { isSavingFrequentContactsSetting = false }
                    do {
                        _ = try await service.setOption(
                            name: Self.frequentContactsOptionName,
                            value: .optionValueBoolean(OptionValueBoolean(value: !newValue)),
                        )
                    } catch {
                        suggestsFrequentContacts = previousValue
                        errorMessage = telegramErrorDescription(error)
                    }
                }
            },
        )
    }

    @MainActor private func loadFrequentContactsSetting() async {
        defer { hasLoadedFrequentContactsSetting = true }
        guard case .optionValueBoolean(let disabled) = try? await service.getOption(
            name: Self.frequentContactsOptionName,
        ) else { return }
        suggestsFrequentContacts = !disabled.value
    }

    #if os(iOS)
    @MainActor private func syncContactsNow() async {
        isSyncingContacts = true
        defer { isSyncingContacts = false }
        let didSync = await PermissionsManager.shared.requestAndSyncContacts()
        guard !didSync else { return }
        syncContactsEnabled = false
        TelegramContactsSyncPreference.isEnabled = false
        errorMessage = PermissionsManager.shared.contactsAuthorizationStatus == .denied
            ? String(localized: .dataPrivacyContactsAccessOff)
            : String(localized: .dataPrivacySyncFailed)
    }
    #endif

    @MainActor private func deleteSyncedContacts() async {
        isDeletingContacts = true
        defer { isDeletingContacts = false }
        do {
            let contacts = try await service.getContacts()
            _ = try await service.removeContacts(userIds: contacts.userIds)
            statusMessage = String(localized: .dataPrivacySyncedContactsDeleted)
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }

    @MainActor private func deleteFrequentContacts() async {
        isDeletingFrequentContacts = true
        defer { isDeletingFrequentContacts = false }
        do {
            for category in Self.frequentContactsCategories {
                let chats = try await service.getTopChats(category: category, limit: 30)
                for chatId in chats.chatIds {
                    _ = try await service.removeTopChat(category: category, chatId: chatId)
                }
            }
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }

    @MainActor private func deleteAllCloudDrafts() async {
        isDeletingDrafts = true
        defer { isDeletingDrafts = false }
        do {
            let mainChatIds = try await service.getChats(chatList: .chatListMain, limit: 200).chatIds
            let archivedChatIds = try await service.getChats(chatList: .chatListArchive, limit: 200).chatIds
            let chatIds = mainChatIds + archivedChatIds
            let draftChatIds = await chatIds.concurrentCompactMap { chatId -> Int64? in
                guard let chat = try? await service.getChat(chatId: chatId), chat.draftMessage != nil else {
                    return nil
                }
                return chatId
            }
            for chatId in draftChatIds {
                _ = try await service.setChatDraftMessage(chatId: chatId, draftMessage: nil, topicId: nil)
            }
            statusMessage = String(localized: .dataPrivacyCloudDraftsDeleted)
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }

    @MainActor private func clearPaymentInfo(paymentInfo: Bool, shippingInfo: Bool) async {
        isClearingPaymentInfo = true
        defer { isClearingPaymentInfo = false }
        do {
            if paymentInfo {
                _ = try await service.deleteSavedCredentials()
            }
            if shippingInfo {
                _ = try await service.deleteSavedOrderInfo()
            }
            statusMessage =
                switch (paymentInfo, shippingInfo) {
                case (true, true): String(localized: .dataPrivacyPaymentAndShippingCleared)
                case (true, false): String(localized: .dataPrivacyPaymentCleared)
                case (false, true): String(localized: .dataPrivacyShippingCleared)
                case (false, false): ""
                }
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }
}
