// YouView.swift

import SwiftUI
import TDLibKit

struct YouView: View {
    // MARK: Lifecycle

    init(service: any TelegramService) {
        self.service = service
    }

    // MARK: Internal

    var body: some View {
        List {
            Section {
                if let user {
                    profileHeader(user)
                } else if isLoading {
                    HStack {
                        Spacer()
                        ProgressView(.youLoadingProfile)
                        Spacer()
                    }
                }
            }

            accountsSection

            Section {
                Button {
                    showsEditProfile = true
                } label: {
                    Label(.youEditProfile, systemImage: "person.crop.circle")
                }
                .foregroundStyle(.primary)
            }

            if let proxyStatus = proxyStatusStore.shortcutStatus {
                Section {
                    NavigationLink {
                        TelegramProxySettingsView(service: service)
                    } label: {
                        LabeledContent {
                            Text(proxyStatus.value)
                        } label: {
                            Label(.youProxy, systemImage: "network")
                        }
                    }
                }
            }

            Section {
                NavigationLink {
                    ActiveSessionsView(service: service)
                } label: {
                    Label(.youDevices, systemImage: "checkmark.shield")
                }

                NavigationLink {
                    TelegramChatFoldersView(service: service)
                } label: {
                    Label(.youChatFolders, systemImage: "folder")
                }
            }

            Section {
                NavigationLink {
                    TelegramNotificationsView(service: service)
                } label: {
                    Label(.youNotifications, systemImage: "bell")
                }

                NavigationLink {
                    TelegramPrivacyView(service: service)
                } label: {
                    Label(.youPrivacy, systemImage: "hand.raised")
                }

                NavigationLink {
                    TelegramStorageSettingsView(service: service) { chatId, chatTitle in
                        AnyView(
                            SharedMediaView(chatId: chatId, chatTitle: chatTitle, service: service) { messageId in
                                Task { @MainActor in
                                    guard let customChat = await rootVM.getCustomChat(from: chatId) else { return }
                                    rootVM.navigate(to: .customChat(customChat, messageId: messageId))
                                }
                            },
                        )
                    }
                } label: {
                    Label(.youDataAndStorage, systemImage: "internaldrive")
                }

                NavigationLink {
                    TelegramAppearanceSettingsView()
                } label: {
                    Label(.youAppearance, systemImage: "paintpalette")
                }

                NavigationLink {
                    TelegramPowerSavingSettingsView()
                } label: {
                    Label(.youPowerSaving, systemImage: "battery.25")
                }
            }

            Section {
                Button(.youLogOut, role: .destructive) {
                    showsLogoutConfirmation = true
                }
                .disabled(isLoggingOut)
            }

            #if DEBUG
            Section("Developer") {
                NavigationLink {
                    ConferenceLabView()
                } label: {
                    Label("Conference Lab", systemImage: "person.3")
                }
                NavigationLink {
                    ChatScrollLogView()
                } label: {
                    Label("Chat Scroll Log", systemImage: "scroll")
                }
            }
            #endif
        }
        .navigationTitle(Text(.youTitle))
        .task {
            await loadProfile()
            await proxyStatusStore.refresh(service: service)
        }
        .refreshable {
            await loadProfile()
            await proxyStatusStore.refresh(service: service)
        }
        .sheet(isPresented: $showsEditProfile, onDismiss: { Task { await loadProfile() } }) {
            EditProfileView(service: service, showsCancelButton: true)
        }
        .sheet(isPresented: $accounts.isAddingAccount, onDismiss: { accounts.cancelAddAccount() }) {
            if let pendingService = accounts.pendingService {
                NavigationStack {
                    LoginView(service: pendingService)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(.commonCancel) { accounts.cancelAddAccount() }
                            }
                        }
                }
            }
        }
        .alert(Text(.youAccountLimitTitle), isPresented: $showsAccountLimit) {
            Button(.commonOK) {}
        } message: {
            Text(.youAccountLimitMessage(TelegramAccountRegistry.maxAccounts))
        }
        .alert(Text(.youProfileLoadFailed), isPresented: errorIsPresented) {
            Button(.commonOK) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert(Text(.youLogOutConfirm), isPresented: $showsLogoutConfirmation) {
            Button(.commonCancel, role: .cancel) {}
            Button(.youLogOut, role: .destructive) { logOut() }
        } message: {
            Text(.youLogOutMessage)
        }
    }

    // MARK: Private

    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var isLoggingOut = false
    @State private var rootVM = RootVM.shared
    @State private var showsEditProfile = false
    @State private var showsAccountLimit = false
    @State private var accounts = TelegramAccounts.shared
    @State private var showsLogoutConfirmation = false
    @State private var user: User?

    private let service: any TelegramService
    private let proxyStatusStore = TelegramProxyStatusStore.shared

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

    private var accountsSection: some View {
        Section {
            ForEach(accounts.accounts) { account in
                if let summary = accounts.summaries[account.id], let name = summary.name {
                    accountRow(account, name: name, unreadCount: summary.unreadCount)
                }
            }

            Button {
                if accounts.canAddAccount {
                    accounts.beginAddAccount()
                } else {
                    showsAccountLimit = true
                }
            } label: {
                Label(.youAddAccount, systemImage: "plus")
            }
            .foregroundStyle(.primary)
        } header: {
            Text(.youAccountsHeader)
        }
    }

    private func accountRow(_ account: TelegramAccount, name: String, unreadCount: Int) -> some View {
        let isActive = account.id == accounts.activeAccountId
        return Button {
            accounts.switchTo(account.id)
        } label: {
            // Same layout as the other ticked lists (see TelegramOpenLinksSettingsView).
            HStack {
                Text(name)
                Spacer()
                if isActive {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                } else if unreadCount > 0 {
                    Text("\(unreadCount)")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .frame(minWidth: 24, minHeight: 22)
                        .background(.tint, in: Capsule())
                        .accessibilityLabel(Text(.chatListUnreadCount(String(unreadCount), unread: unreadCount)))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .disabled(!isActive && !accounts.canSwitchAccounts)
    }

    private func profileHeader(_ user: User) -> some View {
        let displayName = telegramUserDisplayName(user)
        return HStack(spacing: 14) {
            ProfileImageView(
                photo: user.profilePhoto?.small,
                minithumbnail: user.profilePhoto?.minithumbnail,
                title: displayName,
                userId: user.id,
                fontSize: 30,
            )
            .frame(width: 72, height: 72)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(displayName)
                    .font(.title2.bold())
                if let username = user.usernames?.activeUsernames.first {
                    Text("@\(username)")
                        .foregroundStyle(.secondary)
                }
                if !user.phoneNumber.isEmpty {
                    Text("+\(user.phoneNumber)")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 8)
    }

    @MainActor private func loadProfile() async {
        isLoading = user == nil
        defer { isLoading = false }
        do {
            user = try await service.getMe()
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }

    @MainActor private func logOut() {
        guard !isLoggingOut else { return }
        isLoggingOut = true
        Task {
            defer { isLoggingOut = false }
            do {
                // On success TDLib returns to the phone-number state and `RootView` swaps to the
                // login screen on its own.
                _ = try await service.logOut()
            } catch {
                errorMessage = telegramErrorDescription(error)
            }
        }
    }
}
