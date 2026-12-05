// TelegramChatInfoMemberFilter.swift

import Foundation
import TDLibKit

enum TelegramChatInfoMemberFilter: String, Hashable, Identifiable {
    case members
    case administrators
    case restricted
    case banned

    // MARK: Internal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .members: String(localized: .chatInfoMembers)
        case .administrators: String(localized: .chatInfoAdministrators)
        case .restricted: String(localized: .chatInfoRestricted)
        case .banned: String(localized: .chatInfoBanned)
        }
    }

    func loadingTitle(isChannel: Bool) -> LocalizedStringResource {
        switch self {
        case .members: isChannel ? .chatInfoLoadingSubscribers : .chatInfoLoadingMembers
        case .administrators: .chatInfoLoadingAdministrators
        case .restricted: .chatInfoLoadingRestricted
        case .banned: .chatInfoLoadingBanned
        }
    }

    func searchPrompt(isChannel: Bool) -> LocalizedStringResource {
        switch self {
        case .members: isChannel ? .chatInfoSearchSubscribers : .chatInfoSearchMembers
        case .administrators: .chatInfoSearchAdministrators
        case .restricted: .chatInfoSearchRestricted
        case .banned: .chatInfoSearchBanned
        }
    }

    var chatFilter: ChatMembersFilter {
        switch self {
        case .members: .chatMembersFilterMembers
        case .administrators: .chatMembersFilterAdministrators
        case .restricted: .chatMembersFilterRestricted
        case .banned: .chatMembersFilterBanned
        }
    }

    func supergroupFilter(query: String) -> SupergroupMembersFilter {
        switch self {
        case .members:
            query.isEmpty
                ? .supergroupMembersFilterRecent
                : .supergroupMembersFilterSearch(.init(query: query))
        case .administrators:
            .supergroupMembersFilterAdministrators
        case .restricted:
            .supergroupMembersFilterRestricted(.init(query: query))
        case .banned:
            .supergroupMembersFilterBanned(.init(query: query))
        }
    }
}
