// MainView.swift

import AVFoundation
import SwiftUI

// MARK: - MainView

struct MainView: View {
    // MARK: Internal

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(.mainTabContacts, systemImage: "person.2.fill", value: MainTab.contacts) {
                NavigationStack {
                    ContactsView(service: rootVM.service)
                }
            }

            Tab(.mainTabCalls, systemImage: "phone.fill", value: MainTab.calls) {
                NavigationStack {
                    CallsView(service: rootVM.service)
                }
            }

            Tab(.mainTabChats, systemImage: "bubble.left.and.bubble.right.fill", value: MainTab.chats) {
                NavigationStack(path: $rootVM.path) {
                    MainNavigationRootView()
                        .navigationDestination(for: Route.self) { route in
                            switch route {
                            case .customChat(
                                let customChat,
                                let messageId,
                                let messageTopic,
                                let movesAccessibilityFocus,
                            ):
                                // A forum-enabled supergroup shows its topic list first, matching
                                // Telegram-iOS. A notification/deep link carrying a topic opens
                                // that topic directly instead of stopping at this list.
                                if customChat.supergroup?.isForum == true, messageId == nil, messageTopic == nil {
                                    ForumTopicsListView(customChat: customChat, service: rootVM.service)
                                } else {
                                    ChatView(
                                        customChat: customChat,
                                        initialMessageId: messageId,
                                        movesAccessibilityFocusToInitialMessage: movesAccessibilityFocus,
                                        messageTopic: messageTopic,
                                    )
                                }
                            case .archive(let customFolder):
                                FolderView(folder: customFolder)
                                    .navigationTitle(customFolder.name)
                                    .navigationBarTitleDisplayMode(.inline)
                                    .searchable(
                                        text: $rootVM.query,
                                        placement: .navigationBarDrawer(displayMode: .always),
                                        prompt: Text(.chatListSearchArchivePrompt),
                                    )
                            }
                        }
                }
            }
            .badge(unreadChatCount)
            // `.badge()`'s own VoiceOver integration has been unreliable here (reported as either
            // silent or not appearing at all) - stating both explicitly, as the folder tabs bar
            // below already does, leaves nothing for it to still inject on its own.
            .accessibilityLabel(Text(.mainTabChats))
            .accessibilityValue(unreadChatCount > 0 ? String(localized: .chatListUnreadChats(unreadChatCount.formatted(), unread: unreadChatCount)) : "")

            Tab(.mainTabYou, systemImage: "person.crop.circle", value: MainTab.you) {
                NavigationStack {
                    YouView(service: rootVM.service)
                }
            }
        }
        .onChange(of: rootVM.path) { _, path in
            if !path.isEmpty {
                selectedTab = .chats
            }
        }
    }

    // MARK: Private

    private enum MainTab: Hashable {
        case contacts
        case calls
        case chats
        case you
    }

    @Bindable private var rootVM = RootVM.shared
    @State private var selectedTab = MainTab.chats

    private var unreadChatCount: Int {
        rootVM.allChats.lazy.filter(\.hasUnreadMessages).count
    }
}

// MARK: - MainNavigationRootView

private struct MainNavigationRootView: View {
    // MARK: Internal

    var currentFolder: CustomFolder? {
        rootVM.folders.first(where: { $0.id == rootVM.currentFolder }) ?? rootVM.folders.first
    }

    var body: some View {
        VStack(spacing: 0) {
            if rootVM.folders.count > 1 {
                folderTabsBar
            }

            if let currentFolder {
                FolderView(folder: currentFolder)
                    .id(currentFolder.id)
                    .transition(.opacity)
            }
        }
        .animation(.default, value: rootVM.currentFolder)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(Text(.chatListTitle))
        .nativeNavigationBackButtonTitle(unreadBackButtonTitle)
        .searchable(
            text: $rootVM.query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: Text(.chatListSearchChatsPrompt),
        )
        .alert(
            Text(rootVM.confirmChatDelete.chat.map { .chatInfoDeleteConfirmTitle($0.title) } ?? .chatListDeleteChatConfirmTitle),
            isPresented: $rootVM.confirmChatDelete.show,
        ) {
            if rootVM.confirmChatDelete.deletesCommunity {
                Button(.chatInfoDeleteForEveryone, role: .destructive) {
                    rootVM.deleteSelectedChat(forAll: true)
                }
            } else if rootVM.confirmChatDelete.chat?.canBeDeletedOnlyForSelf == true {
                Button(.chatInfoDeleteOnlyForMe, role: .destructive) {
                    rootVM.deleteSelectedChat(forAll: false)
                }
            }
            if !rootVM.confirmChatDelete.deletesCommunity,
               rootVM.confirmChatDelete.chat?.canBeDeletedForAllUsers == true
            {
                Button(.chatInfoDeleteForEveryone, role: .destructive) {
                    rootVM.deleteSelectedChat(forAll: true)
                }
            }
            Button(.commonCancel, role: .cancel) {
                rootVM.confirmChatDelete = ConfirmChatDelete(chat: nil, show: false)
            }
        }
        .alert(
            Text(
                rootVM.confirmChatClearHistory.chat.map { .chatInfoClearHistoryConfirmTitle($0.title) }
                    ?? .chatListClearHistoryChatConfirmTitle,
            ),
            isPresented: $rootVM.confirmChatClearHistory.show,
        ) {
            if rootVM.confirmChatClearHistory.chat?.canBeDeletedOnlyForSelf == true {
                Button(.chatInfoClearOnlyForMe, role: .destructive) {
                    rootVM.clearSelectedChatHistory(forAll: false)
                }
            }
            if rootVM.confirmChatClearHistory.chat?.canBeDeletedForAllUsers == true {
                Button(.chatInfoClearForEveryone, role: .destructive) {
                    rootVM.clearSelectedChatHistory(forAll: true)
                }
            }
            Button(.commonCancel, role: .cancel) {
                rootVM.confirmChatClearHistory = ConfirmChatClearHistory(chat: nil, show: false)
            }
        } message: {
            Text(.chatInfoClearHistoryMessage)
        }
        .alert(
            Text(rootVM.confirmChatLeave.chat.map { .chatInfoLeaveConfirmTitle($0.title) } ?? .chatListLeaveChatConfirmTitle),
            isPresented: $rootVM.confirmChatLeave.show,
        ) {
            Button(rootVM.confirmChatLeave.isChannel ? .chatInfoLeaveChannel : .chatInfoLeaveGroup, role: .destructive) {
                rootVM.leaveSelectedChat()
            }
            Button(.commonCancel, role: .cancel) {
                rootVM.confirmChatLeave = ConfirmChatLeave(chat: nil, isChannel: false, show: false)
            }
        } message: {
            Text(.chatInfoLeaveMessage)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                TelegramNewChatMenu(service: rootVM.service) { chat in
                    Task {
                        guard let customChat = await rootVM.getCustomChat(from: chat.id) else { return }
                        rootVM.navigate(to: .customChat(customChat, messageId: nil))
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                whatsNewLink
            }
        }
        .onAppear {
                if rootVM.currentFolder == nil {
                    rootVM.currentFolder = rootVM.folders.first?.id
                }
            }
            .onChange(of: rootVM.folders) {
                guard rootVM.currentFolder == nil else { return }
                rootVM.currentFolder = rootVM.folders.first?.id
            }
    }

    var folderTabsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(rootVM.folders) { folder in
                    let isSelected = rootVM.currentFolder == folder.id
                    let unreadChatCount = folder.unreadChatCount
                    Button {
                        withAnimation { rootVM.currentFolder = folder.id }
                    } label: {
                        HStack(spacing: 5) {
                            Text(folder.name)
                                .font(.subheadline)
                                .fontWeight(isSelected ? .semibold : .regular)
                            if unreadChatCount > 0 {
                                Text("\(unreadChatCount)")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(isSelected ? .white.opacity(0.3) : Color.accentColor, in: Capsule())
                            }
                        }
                        .foregroundStyle(isSelected ? .white : .gray)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background {
                            if isSelected {
                                Capsule().fill(.blue)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        unreadChatCount > 0
                            ? [
                                folder.name,
                                String(localized: .chatListUnreadChats(String(unreadChatCount), unread: unreadChatCount)),
                            ].joined(separator: ", ")
                            : folder.name,
                    )
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    // MARK: Private

    @Bindable private var rootVM = RootVM.shared

    private var whatsNewLink: some View {
        Link(destination: TelegramSwiftTGNewsChannel.url) {
            Label(.chatListWhatsNew, systemImage: "megaphone.fill")
        }
    }

    private var unreadBackButtonTitle: String {
        let count = rootVM.allChats.lazy.filter(\.hasUnreadMessages).count
        return count > 0 ? "\(count)" : String(localized: .chatListTitle)
    }
}
