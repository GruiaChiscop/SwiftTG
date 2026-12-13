// ChatInfoStatisticsView.swift

import SwiftUI

/// Telegram's Statistics screen for a group or channel: the overview, the graphs, and then a
/// channel's recent posts, or a group's top members, admins and inviters. Like Telegram, a tab
/// switches to the Boosts.
struct ChatInfoStatisticsView: View {
    // MARK: Lifecycle

    /// Whether it's a channel's statistics or a group's comes from TDLib's reply, so `isChannel`
    /// isn't needed to choose the sections.
    /// `showsBoostsFirst` opens on the Boosts tab, as Telegram's Boost menu item does.
    init(chatId: Int64, isChannel _: Bool, showsBoostsFirst: Bool = false, service: any TelegramService) {
        _store = State(initialValue: TelegramChatStatistics(chatId: chatId, service: service))
        _boosts = State(initialValue: TelegramChatBoosts(chatId: chatId, service: service))
        _showsBoosts = State(initialValue: showsBoostsFirst)
    }

    // MARK: Internal

    var body: some View {
        Group {
            if showsBoosts {
                ChatInfoBoostsView(store: boosts)
            } else {
                statisticsList
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker(selection: $showsBoosts) {
                    Text(.statisticsTitle).tag(false)
                    Text(.boostsTitle).tag(true)
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        .navigationTitle(Text(.statisticsTitle))
        .navigationBarTitleDisplayMode(.inline)
        .opensUserProfile($openedProfileId)
    }

    // MARK: Private

    @Environment(\.colorScheme) private var colorScheme
    @State private var store: TelegramChatStatistics
    @State private var errorMessage: String?
    @State private var openedProfileId: Int64?
    /// Telegram's tabs: Statistics, then Boosts.
    @State private var showsBoosts = false

    @State private var boosts: TelegramChatBoosts
    /// The colour scheme the graphs were loaded for, so coming back from Boosts doesn't reload.
    @State private var loadedIsDark: Bool?

    private var statisticsList: some View {
        List {
            if store.isLoaded {
                Section {
                    ForEach(store.overview) { item in
                        ChatInfoStatisticsOverviewRow(item: item)
                    }
                } header: {
                    ChatInfoStatisticsSectionHeader(title: String(localized: .statisticsOverview), period: store.period)
                }
                ForEach(store.graphs) { section in
                    ChatInfoStatisticsGraphSection(section: section) {
                        await store.loadGraph(section.graph)
                    }
                }
                if !store.recentPosts.isEmpty {
                    Section {
                        ForEach(store.recentPosts) { post in
                            ChatInfoStatisticsPostRow(post: post)
                        }
                    } header: {
                        Text(.statisticsRecentPosts)
                    }
                }
                ChatInfoStatisticsPeopleSection(
                    title: String(localized: .statisticsTopMembers),
                    period: store.period,
                    people: store.topMembers,
                    onOpen: openProfile,
                )
                ChatInfoStatisticsPeopleSection(
                    title: String(localized: .statisticsTopAdmins),
                    period: store.period,
                    people: store.topAdmins,
                    onOpen: openProfile,
                )
                ChatInfoStatisticsPeopleSection(
                    title: String(localized: .statisticsTopInviters),
                    period: store.period,
                    people: store.topInviters,
                    onOpen: openProfile,
                )
            }
        }
        .overlay {
            if let errorMessage {
                ContentUnavailableView(
                    String(localized: .chatInfoUnavailableTitle),
                    systemImage: "exclamationmark.triangle",
                    description: Text(errorMessage),
                )
            } else if !store.isLoaded {
                ContentUnavailableView {
                    ProgressView()
                    Text(.statisticsLoadingTitle)
                } description: {
                    Text(.statisticsLoadingText)
                }
            }
        }
        .task(id: colorScheme) { await load() }
    }

    private func load() async {
        let isDark = colorScheme == .dark
        guard loadedIsDark != isDark else { return }
        do {
            try await store.load(isDark: isDark)
            loadedIsDark = isDark
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = telegramErrorDescription(error)
        }
    }

    private func openProfile(_ userId: Int64) {
        openedProfileId = userId
    }
}
