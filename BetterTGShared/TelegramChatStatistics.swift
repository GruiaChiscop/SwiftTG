// TelegramChatStatistics.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

/// The statistics of a group or channel, like Telegram's Statistics screen: the overview
/// numbers with how they changed, the graphs (some loaded only when shown), and then a
/// channel's recent posts, or a group's most active members, admins and inviters.
@MainActor @Observable final class TelegramChatStatistics {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
    }

    // MARK: Internal

    /// How a number changed since the previous period, written as Telegram writes it.
    struct Change: Equatable {
        let text: String
        let isIncrease: Bool
    }

    /// One of the overview numbers, such as Followers.
    struct OverviewItem: Identifiable, Equatable {
        let title: String
        let value: String
        let change: Change?

        var id: String { title }
    }

    /// Telegram's graphs, in the order Telegram shows them.
    enum Graph: String, CaseIterable {
        case growth
        case followers
        case notifications
        case viewsByHour
        case viewsBySource
        case followersBySource
        case languages
        case interactions
        case instantViewInteractions
        case reactionsByEmotion
        case storyInteractions
        case storyReactionsByEmotion
        case groupGrowth
        case groupMembers
        case newMembersBySource
        case groupLanguages
        case messages
        case actions
        case topHours
        case topDaysOfWeek

        // MARK: Internal

        var title: String {
            switch self {
            case .groupGrowth, .growth: String(localized: .statisticsGraphGrowth)
            case .followers: String(localized: .statisticsGraphFollowers)
            case .notifications: String(localized: .statisticsGraphNotifications)
            case .viewsByHour: String(localized: .statisticsGraphViewsByHours)
            case .viewsBySource: String(localized: .statisticsGraphViewsBySource)
            case .followersBySource: String(localized: .statisticsGraphFollowersBySource)
            case .languages: String(localized: .statisticsGraphLanguages)
            case .interactions: String(localized: .statisticsGraphInteractions)
            case .instantViewInteractions: String(localized: .statisticsGraphInstantViewInteractions)
            case .reactionsByEmotion: String(localized: .statisticsGraphReactionsByEmotion)
            case .storyInteractions: String(localized: .statisticsGraphStoryInteractions)
            case .storyReactionsByEmotion: String(localized: .statisticsGraphStoryReactionsByEmotion)
            case .groupMembers: String(localized: .statisticsGraphGroupMembers)
            case .newMembersBySource: String(localized: .statisticsGraphNewMembersBySource)
            case .groupLanguages: String(localized: .statisticsGraphGroupLanguages)
            case .messages: String(localized: .statisticsGraphMessages)
            case .actions: String(localized: .statisticsGraphActions)
            case .topHours: String(localized: .statisticsGraphTopHours)
            case .topDaysOfWeek: String(localized: .statisticsGraphTopDaysOfWeek)
            }
        }

        /// Telegram draws these as a pie of each series' share.
        var isPie: Bool {
            self == .languages || self == .groupLanguages || self == .topDaysOfWeek
        }
    }

    enum GraphState: Equatable {
        /// Telegram sends some graphs later: this token loads them.
        case pending(token: String)
        case loaded(TelegramStatisticsChart)
        case failed(String)
    }

    struct GraphSection: Identifiable, Equatable {
        let graph: Graph
        var state: GraphState

        var id: Graph { graph }
    }

    /// A post in Recent Posts: a message or a story, with how people interacted with it.
    struct Post: Identifiable, Equatable {
        enum Kind: Hashable {
            case message(Int64)
            case story(Int)
        }

        let kind: Kind
        let viewCount: Int
        let shareCount: Int
        let reactionCount: Int
        var text: String?
        var date: Foundation.Date?

        var id: Kind { kind }
    }

    /// A person in Top Members, Top Admins or Top Inviters.
    struct Person: Identifiable, Equatable {
        let user: User
        let detail: String

        var id: Int64 { user.id }
    }

    private(set) var isLoaded = false
    private(set) var period: ClosedRange<Foundation.Date>?
    private(set) var overview = [OverviewItem]()
    private(set) var graphs = [GraphSection]()
    private(set) var recentPosts = [Post]()
    private(set) var topMembers = [Person]()
    private(set) var topAdmins = [Person]()
    private(set) var topInviters = [Person]()

    /// Loads the statistics, with the graphs' colours for a dark or light appearance.
    func load(isDark: Bool) async throws {
        let statistics = try await service.getChatStatistics(chatId: chatId, isDark: isDark)
        guard !Task.isCancelled else { return }
        switch statistics {
        case .chatStatisticsChannel(let channel):
            period = Self.period(channel.period)
            overview = Self.overview(channel)
            graphs = await Self.graphSections([
                (.growth, channel.memberCountGraph),
                (.followers, channel.joinGraph),
                (.notifications, channel.muteGraph),
                (.viewsByHour, channel.viewCountByHourGraph),
                (.viewsBySource, channel.viewCountBySourceGraph),
                (.followersBySource, channel.joinBySourceGraph),
                (.languages, channel.languageGraph),
                (.interactions, channel.messageInteractionGraph),
                (.instantViewInteractions, channel.instantViewInteractionGraph),
                (.reactionsByEmotion, channel.messageReactionGraph),
                (.storyInteractions, channel.storyInteractionGraph),
                (.storyReactionsByEmotion, channel.storyReactionGraph),
            ])
            recentPosts = channel.recentInteractions.map(Self.post)
            isLoaded = true
            await loadPostDetails()
        case .chatStatisticsSupergroup(let group):
            period = Self.period(group.period)
            overview = Self.overview(group)
            graphs = await Self.graphSections([
                (.groupGrowth, group.memberCountGraph),
                (.groupMembers, group.joinGraph),
                (.newMembersBySource, group.joinBySourceGraph),
                (.groupLanguages, group.languageGraph),
                (.messages, group.messageContentGraph),
                (.actions, group.actionGraph),
                (.topHours, group.dayGraph),
                (.topDaysOfWeek, group.weekGraph),
            ])
            isLoaded = true
            await loadPeople(group)
        }
    }

    /// Loads a graph Telegram sent only a token for.
    func loadGraph(_ graph: Graph) async {
        guard
            let index = graphs.firstIndex(where: { $0.graph == graph }),
            case .pending(let token) = graphs[index].state
        else { return }
        let state: GraphState
        do {
            let result = try await service.getStatisticalGraph(chatId: chatId, token: token, x: 0)
            state = await Self.state(of: result) ?? .failed("")
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed(telegramErrorDescription(error))
        }
        // The list may have been reloaded while this graph was loading.
        guard let index = graphs.firstIndex(where: { $0.graph == graph }) else { return }
        graphs[index].state = state
    }

    // MARK: Private

    private let chatId: Int64
    private let service: any TelegramService

    private static func period(_ range: DateRange) -> ClosedRange<Foundation.Date> {
        let start = Foundation.Date(timeIntervalSince1970: TimeInterval(range.startDate))
        let end = Foundation.Date(timeIntervalSince1970: TimeInterval(range.endDate))
        return min(start, end)...max(start, end)
    }

    /// Telegram's channel overview: followers and notifications, then per-post and per-story
    /// averages, each shown only when there's something to show.
    private static func overview(_ channel: ChatStatisticsChannel) -> [OverviewItem] {
        var items = [
            OverviewItem(
                title: String(localized: .statisticsFollowers),
                value: compact(channel.memberCount.value),
                change: change(channel.memberCount),
            ),
            OverviewItem(
                title: String(localized: .statisticsEnabledNotifications),
                value: (channel.enabledNotificationsPercentage / 100)
                    .formatted(.percent.precision(.fractionLength(2))),
                change: nil,
            ),
        ]
        let hasMessages = hasValue(channel.meanMessageViewCount)
        let hasStories = hasValue(channel.meanStoryViewCount)

        // Telegram lays these out in two columns, posts beside stories; read row by row.
        var grid = [Int: OverviewItem]()
        if hasMessages {
            grid[0] = item(.statisticsViewsPerPost, channel.meanMessageViewCount)
            grid[hasStories ? 2 : 1] = item(.statisticsSharesPerPost, channel.meanMessageShareCount)
        }
        if hasValue(channel.meanMessageReactionCount) {
            grid[hasStories ? 4 : 2] = item(.statisticsReactionsPerPost, channel.meanMessageReactionCount)
        }
        if hasStories {
            grid[grid[0] == nil ? 0 : 1] = item(.statisticsViewsPerStory, channel.meanStoryViewCount)
            grid[grid[1] == nil ? 1 : 3] = item(.statisticsSharesPerStory, channel.meanStoryShareCount)
            grid[grid[3] == nil ? 2 : 5] = item(.statisticsReactionsPerStory, channel.meanStoryReactionCount)
        }
        items += grid.sorted { $0.key < $1.key }.map(\.value)
        return items
    }

    /// Telegram's group overview: members and messages, then viewing and posting members when
    /// either has a value.
    private static func overview(_ group: ChatStatisticsSupergroup) -> [OverviewItem] {
        var items = [
            item(.statisticsMembers, group.memberCount),
            item(.statisticsMessages, group.messageCount),
        ]
        if hasValue(group.viewerCount) || hasValue(group.senderCount) {
            items.append(item(.statisticsViewingMembers, group.viewerCount))
            items.append(item(.statisticsPostingMembers, group.senderCount))
        }
        return items
    }

    private static func item(_ title: LocalizedStringResource, _ value: StatisticalValue) -> OverviewItem {
        OverviewItem(title: String(localized: title), value: compact(value.value), change: change(value))
    }

    private static func hasValue(_ value: StatisticalValue) -> Bool {
        value.value > 0 || value.value != value.previousValue
    }

    private static func compact(_ value: Double) -> String {
        Int(value).formatted(.number.notation(.compactName))
    }

    /// Like Telegram: the difference from the previous period with its percentage, or nothing
    /// when there's no percentage to give.
    private static func change(_ value: StatisticalValue) -> Change? {
        let difference = value.value - value.previousValue
        guard value.previousValue > 0, difference != 0 else { return nil }
        let amount = compact(abs(difference))
        let percentage = abs(difference / value.previousValue).formatted(.percent.precision(.fractionLength(2)))
        let isIncrease = difference > 0
        let text = isIncrease
            ? String(localized: .statisticsChangeIncrease(amount, percentage))
            : String(localized: .statisticsChangeDecrease(amount, percentage))
        return Change(text: text, isIncrease: isIncrease)
    }

    /// Like Telegram, graphs that failed or have no data are left out.
    private static func graphSections(_ graphs: [(Graph, StatisticalGraph)]) async -> [GraphSection] {
        var sections = [GraphSection]()
        for (graph, data) in graphs {
            if let state = await state(of: data) {
                sections.append(GraphSection(graph: graph, state: state))
            }
        }
        return sections
    }

    private static func state(of graph: StatisticalGraph) async -> GraphState? {
        switch graph {
        case .statisticalGraphData(let data):
            await TelegramStatisticsChart.parse(data.jsonData).map(GraphState.loaded)
        case .statisticalGraphAsync(let async):
            .pending(token: async.token)
        case .statisticalGraphError:
            nil
        }
    }

    private static func post(_ interaction: ChatStatisticsInteractionInfo) -> Post {
        let kind: Post.Kind =
            switch interaction.objectType {
            case .chatStatisticsObjectTypeMessage(let message): .message(message.messageId)
            case .chatStatisticsObjectTypeStory(let story): .story(story.storyId)
            }
        return Post(
            kind: kind,
            viewCount: interaction.viewCount,
            shareCount: interaction.forwardCount,
            reactionCount: interaction.reactionCount,
        )
    }

    /// Fills in each post's text and date, as Telegram shows them.
    private func loadPostDetails() async {
        for index in recentPosts.indices {
            guard !Task.isCancelled else { return }
            switch recentPosts[index].kind {
            case .message(let messageId):
                guard let message = try? await service.getMessage(chatId: chatId, messageId: messageId) else {
                    continue
                }
                let text = telegramMessageFormattedText(message)?.text ?? telegramMessageContentDescription(message)
                guard index < recentPosts.count, recentPosts[index].kind == .message(messageId) else { return }
                recentPosts[index].text = text.split(whereSeparator: \.isNewline).joined(separator: " ")
                recentPosts[index].date = Foundation.Date(timeIntervalSince1970: TimeInterval(message.date))
            case .story:
                recentPosts[index].text = String(localized: .statisticsStory)
            }
        }
    }

    /// Telegram's Top Members, Top Admins and Top Inviters, leaving out anyone with nothing to show.
    private func loadPeople(_ group: ChatStatisticsSupergroup) async {
        var members = [Person]()
        for sender in group.topSenders where sender.sentMessageCount > 0 {
            guard let user = await user(sender.userId) else { continue }
            var parts = [String(localized: .statisticsMemberMessages(sender.sentMessageCount))]
            if sender.averageCharacterCount > 0 {
                parts.append(String(localized: .statisticsMemberCharacters(sender.averageCharacterCount)))
            }
            members.append(Person(user: user, detail: parts.formatted(.list(type: .and, width: .narrow))))
        }
        topMembers = members

        var admins = [Person]()
        for admin in group.topAdministrators {
            // TDLib's banned users are Telegram's kicks, and its restricted users Telegram's bans.
            var parts = [String]()
            if admin.deletedMessageCount > 0 {
                parts.append(String(localized: .statisticsAdminDeletions(admin.deletedMessageCount)))
            }
            if admin.bannedUserCount > 0 {
                parts.append(String(localized: .statisticsAdminKicks(admin.bannedUserCount)))
            }
            if admin.restrictedUserCount > 0 {
                parts.append(String(localized: .statisticsAdminBans(admin.restrictedUserCount)))
            }
            guard !parts.isEmpty, let user = await user(admin.userId) else { continue }
            admins.append(Person(user: user, detail: parts.formatted(.list(type: .and, width: .narrow))))
        }
        topAdmins = admins

        var inviters = [Person]()
        for inviter in group.topInviters {
            guard let user = await user(inviter.userId) else { continue }
            inviters.append(Person(
                user: user,
                detail: String(localized: .statisticsInviterInvitations(inviter.addedMemberCount)),
            ))
        }
        topInviters = inviters
    }

    private func user(_ id: Int64) async -> User? {
        guard !Task.isCancelled else { return nil }
        return try? await service.getUser(userId: id)
    }
}
