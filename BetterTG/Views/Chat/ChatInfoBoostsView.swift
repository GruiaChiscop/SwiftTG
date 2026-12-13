// ChatInfoBoostsView.swift

import SwiftUI
import TDLibKit

/// Telegram's Boosts tab for a group or channel: the level's progress, the overview, the boosts
/// (and gift boosts on their own tab), and the link for boosting.
struct ChatInfoBoostsView: View {
    // MARK: Lifecycle

    /// The store comes from the Statistics screen, so switching tabs keeps what's loaded.
    init(store: TelegramChatBoosts) {
        self.store = store
    }

    // MARK: Internal

    var body: some View {
        List {
            if let status = store.status {
                levelSection(status)
                overviewSection(status)
                boostersSection
                linkSection(status)
            }
        }
        .overlay {
            if let errorMessage {
                ContentUnavailableView(
                    String(localized: .chatInfoUnavailableTitle),
                    systemImage: "exclamationmark.triangle",
                    description: Text(errorMessage),
                )
            } else if store.status == nil {
                ProgressView(.chatInfoLoading)
            }
        }
        .task {
            if store.status == nil {
                await load()
            }
        }
        .toast($toast)
        .opensUserProfile($openedProfileId)
    }

    // MARK: Private

    @State private var showsGifts = false
    @State private var errorMessage: String?
    @State private var toast: String?
    @State private var openedProfileId: Int64?

    private let store: TelegramChatBoosts

    private var list: TelegramChatBoosts.List { showsGifts ? store.gifts : store.boosts }

    private var boostersSection: some View {
        Section {
            if store.boosts.totalCount == 0 {
                Text(store.isGroup ? .boostsGroupNoBoostersYet : .boostsNoBoostersYet)
                    .foregroundStyle(.secondary)
            } else {
                if store.showsTabs {
                    Picker(selection: $showsGifts) {
                        Text(.boostsTabBoosts(store.boosts.totalCount)).tag(false)
                        Text(.boostsTabGifts(store.gifts.totalCount)).tag(true)
                    } label: {
                        EmptyView()
                    }
                    .pickerStyle(.segmented)
                }
                ForEach(store.shown(list), id: \.id) { boost in
                    boostRow(boost)
                }
                let more = store.moreCount(list)
                if more > 0 {
                    Button(String(localized: .boostsShowMore(more)), action: loadMore)
                        .disabled(store.isLoadingMore)
                }
            }
        } header: {
            if store.boosts.totalCount > 0 {
                Text(.boostsBoostCount(store.boosts.totalCount))
            } else {
                Text(.boostsHeader)
            }
        } footer: {
            if store.boosts.totalCount > 0 {
                Text(store.isGroup ? .boostsGroupBoostersInfo : .boostsBoostersInfo)
            }
        }
    }

    private func levelSection(_ status: ChatBoostStatus) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: progress(status)) {
                    Text(.boostsBoostCount(status.boostCount))
                }
                HStack {
                    Text(.boostsLevel(status.level))
                    Spacer()
                    if status.nextLevelBoostCount > 0 {
                        Text(.boostsLevel(status.level + 1))
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func overviewSection(_ status: ChatBoostStatus) -> some View {
        let percentage = status.premiumMemberPercentage.formatted(.number.precision(.fractionLength(2))) + "%"
        return Section {
            ChatInfoStatisticsOverviewRow(item: .init(
                title: String(localized: .boostsLevelTitle),
                value: status.level.formatted(),
                change: nil,
            ))
            ChatInfoStatisticsOverviewRow(item: .init(
                title: String(localized: store.isGroup ? .boostsPremiumMembers : .boostsPremiumSubscribers),
                value: "~\(status.premiumMemberCount) (\(percentage))",
                change: nil,
            ))
            ChatInfoStatisticsOverviewRow(item: .init(
                title: String(localized: .boostsExistingBoosts),
                value: status.boostCount.formatted(),
                change: nil,
            ))
            ChatInfoStatisticsOverviewRow(item: .init(
                title: String(localized: .boostsToLevelUp),
                value: max(status.nextLevelBoostCount - status.boostCount, 0).formatted(),
                change: nil,
            ))
        } header: {
            Text(.boostsOverview)
        }
    }

    private func linkSection(_ status: ChatBoostStatus) -> some View {
        Section {
            Text(verbatim: status.boostUrl)
                .textSelection(.enabled)
            Button(.chatEditCopyLink) { copy(status.boostUrl) }
            if let url = URL(string: status.boostUrl) {
                ShareLink(item: url) {
                    Text(.chatEditShareLink)
                }
            }
        } header: {
            Text(.boostsLinkHeader)
        } footer: {
            Text(store.isGroup ? .boostsGroupLinkInfo : .boostsLinkInfo)
        }
    }

    @ViewBuilder private func boostRow(_ boost: ChatBoost) -> some View {
        let userId = TelegramChatBoosts.userId(boost.source)
        let user = userId.flatMap { store.users[$0] }
        if let userId, user != nil {
            Button {
                openedProfileId = userId
            } label: {
                ChatInfoBoostRow(boost: boost, user: user)
            }
            .buttonStyle(.plain)
        } else {
            ChatInfoBoostRow(boost: boost, user: nil)
        }
    }

    private func progress(_ status: ChatBoostStatus) -> Double {
        let span = status.nextLevelBoostCount - status.currentLevelBoostCount
        guard status.nextLevelBoostCount > 0, span > 0 else { return 1 }
        return min(max(Double(status.boostCount - status.currentLevelBoostCount) / Double(span), 0), 1)
    }

    private func load() async {
        do {
            try await store.load()
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }

    private func loadMore() {
        Task {
            do {
                try await store.loadMore(onlyGifts: showsGifts)
            } catch {
                toast = telegramErrorDescription(error)
            }
        }
    }

    private func copy(_ url: String) {
        UIPasteboard.general.string = url
        toast = String(localized: .toastLinkCopied)
    }
}
