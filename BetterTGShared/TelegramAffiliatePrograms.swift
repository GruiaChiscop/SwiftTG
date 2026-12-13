// TelegramAffiliatePrograms.swift

import Foundation
import Observation
@preconcurrency import TDLibKit

// MARK: - TelegramAffiliatePrograms

/// Telegram's Affiliate Programs screen for a channel: the bots' referral programs it joined, and
/// the ones it can join, sorted like Telegram.
@MainActor
@Observable final class TelegramAffiliatePrograms {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
    }

    // MARK: Internal

    /// A bot's program, joined or not.
    struct Program: Identifiable {
        let botUserId: Int64
        let botName: String
        let commissionPerMille: Int
        /// 0 for a lifetime program.
        let monthCount: Int
        /// Average daily revenue per user, in Stars.
        let revenuePerUser: Double
        /// The referral link, once joined.
        let url: String?
        let userCount: Int64

        var id: Int64 { botUserId }
    }

    enum SortOrder: CaseIterable {
        case profitability
        case revenue
        case date
    }

    let chatId: Int64

    private(set) var connected = [Program]()
    private(set) var suggested = [Program]()
    private(set) var isLoaded = false
    private(set) var sortOrder = SortOrder.profitability

    /// Programs the channel can still join, like Telegram, without the ones it joined.
    var available: [Program] {
        suggested.filter { program in !connected.contains { $0.botUserId == program.botUserId } }
    }

    /// Whether Telegram lets channels join programs, from the app config.
    static func isAllowed(service: any TelegramService) async -> Bool {
        guard case .jsonValueObject(let config) = try? await service.getApplicationConfig(),
              let value = config.members.first(where: { $0.key == "starref_connect_allowed" })?.value
        else { return false }
        return switch value {
        case .jsonValueBoolean(let flag): flag.value
        case .jsonValueNumber(let number): number.value != 0
        default: false
        }
    }

    func load() async throws {
        var programs = [Program]()
        var offset = ""
        repeat {
            let page = try await service.getConnectedAffiliatePrograms(affiliate: affiliate, limit: 100, offset: offset)
            for program in page.programs where !program.isDisconnected {
                await programs.append(connectedProgram(program))
            }
            offset = page.nextOffset
        } while !offset.isEmpty
        connected = programs
        try await loadSuggested(reset: true)
        isLoaded = true
    }

    func sort(by order: SortOrder) async throws {
        guard order != sortOrder else { return }
        sortOrder = order
        try await loadSuggested(reset: true)
    }

    /// The next page of programs, when the list nears its end.
    func loadMoreSuggested() async {
        guard !suggestedOffset.isEmpty, !isLoadingSuggested else { return }
        try? await loadSuggested(reset: false)
    }

    /// Joins a program and returns it with its referral link.
    func join(_ program: Program) async throws -> Program {
        let result = try await service.connectAffiliateProgram(affiliate: affiliate, botUserId: program.botUserId)
        let joined = await connectedProgram(result)
        connected.removeAll { $0.botUserId == joined.botUserId }
        connected.insert(joined, at: 0)
        return joined
    }

    /// Leaves a program, like Telegram's Leave, which asks nothing first.
    func leave(_ program: Program) async throws {
        guard let url = program.url else { return }
        _ = try await service.disconnectAffiliateProgram(affiliate: affiliate, url: url)
        connected.removeAll { $0.botUserId == program.botUserId }
    }

    // MARK: Private

    private let service: any TelegramService
    private var suggestedOffset = ""
    private var isLoadingSuggested = false

    private var affiliate: AffiliateType {
        .affiliateTypeChannel(AffiliateTypeChannel(chatId: chatId))
    }

    private func loadSuggested(reset: Bool) async throws {
        isLoadingSuggested = true
        defer { isLoadingSuggested = false }
        let order: AffiliateProgramSortOrder =
            switch sortOrder {
            case .profitability: .affiliateProgramSortOrderProfitability
            case .revenue: .affiliateProgramSortOrderRevenue
            case .date: .affiliateProgramSortOrderCreationDate
            }
        let requestedOrder = sortOrder
        let page = try await service.searchAffiliatePrograms(
            affiliate: affiliate,
            limit: 100,
            offset: reset ? "" : suggestedOffset,
            sortOrder: order,
        )
        guard requestedOrder == sortOrder else { return }
        var programs = reset ? [] : suggested
        for found in page.programs {
            let revenue = found.info.dailyRevenuePerUserAmount
            await programs.append(Program(
                botUserId: found.botUserId,
                botName: botName(found.botUserId),
                commissionPerMille: found.info.parameters.commissionPerMille,
                monthCount: found.info.parameters.monthCount,
                revenuePerUser: Double(revenue.starCount) + Double(revenue.nanostarCount) / 1_000_000_000,
                url: nil,
                userCount: 0,
            ))
        }
        suggested = programs
        suggestedOffset = page.nextOffset
    }

    private func connectedProgram(_ program: ConnectedAffiliateProgram) async -> Program {
        let users = program.userCount.rawValue
        return await Program(
            botUserId: program.botUserId,
            botName: botName(program.botUserId),
            commissionPerMille: program.parameters.commissionPerMille,
            monthCount: program.parameters.monthCount,
            revenuePerUser: users == 0 ? 0 : Double(program.revenueStarCount) / Double(users),
            url: program.url,
            userCount: users,
        )
    }

    private func botName(_ userId: Int64) async -> String {
        guard let user = try? await service.getUser(userId: userId) else { return "" }
        return [user.firstName, user.lastName].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

// MARK: - Formatting

extension TelegramAffiliatePrograms.Program {
    /// The commission the way Telegram writes it, like "2.5%".
    var commissionText: String {
        (Double(commissionPerMille) / 1000).formatted(.percent.precision(.fractionLength(0...1)))
    }

    /// How long the program pays, like Telegram: lifetime, years or months.
    var durationText: String {
        if monthCount == 0 {
            String(localized: .affiliateDurationLifetime)
        } else if monthCount % 12 == 0 {
            String(localized: .affiliateDurationYears(monthCount / 12))
        } else {
            String(localized: .affiliateDurationMonths(monthCount))
        }
    }

    /// Telegram's daily revenue per user, to one decimal place.
    var revenueText: String {
        revenuePerUser.formatted(.number.precision(.fractionLength(0...1)))
    }
}
