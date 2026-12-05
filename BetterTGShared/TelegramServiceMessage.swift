// TelegramServiceMessage.swift

import Foundation
import TDLibKit

enum TelegramServiceMessage {
    // MARK: Internal

    static func isServiceMessage(_ content: MessageContent) -> Bool {
        switch content {
        case .messageBasicGroupChatCreate,
             .messageChatAddMembers,
             .messageChatChangePhoto,
             .messageChatChangeTitle,
             .messageChatDeleteMember,
             .messageChatDeletePhoto,
             .messageChatJoinByLink,
             .messageChatJoinByRequest,
             .messageChatOwnerChanged,
             .messageChatOwnerLeft,
             .messageChatSetMessageAutoDeleteTime,
             .messageChatUpgradeFrom,
             .messageChatUpgradeTo,
             .messageCustomServiceAction,
             .messagePinMessage,
             .messageScreenshotTaken,
             .messageSupergroupChatCreate:
            true
        default:
            false
        }
    }

    static func description(service: any TelegramService, message: Message) async -> String? {
        guard isServiceMessage(message.content) else { return nil }
        let actor: String =
            if message.isOutgoing {
                String(localized: .serviceActorYou)
            } else {
                await TelegramSenderName.displayName(service: service, senderId: message.senderId)
                    ?? String(localized: .serviceActorSomeone)
            }

        switch message.content {
        case .messageBasicGroupChatCreate(let content):
            return String(localized: .serviceCreatedGroup(actor, content.title))
        case .messageSupergroupChatCreate(let content):
            return String(localized: .serviceCreatedChat(actor, content.title))
        case .messageChatChangeTitle(let content):
            return String(localized: .serviceChangedGroupName(actor, content.title))
        case .messageChatChangePhoto:
            return String(localized: .serviceChangedGroupPhoto(actor))
        case .messageChatDeletePhoto:
            return String(localized: .serviceRemovedGroupPhoto(actor))
        case .messageChatOwnerLeft(let content):
            guard content.newOwnerUserId != 0,
                  let newOwner = await userName(service: service, userId: content.newOwnerUserId)
            else { return String(localized: .serviceOwnerLeft) }
            return String(localized: .serviceOwnerLeftNewOwner(newOwner))
        case .messageChatOwnerChanged(let content):
            let newOwner = await userName(service: service, userId: content.newOwnerUserId) ?? String(localized: .serviceAnotherMember)
            return String(localized: .serviceTransferredOwnership(actor, newOwner))
        case .messageChatAddMembers(let content):
            if content.memberUserIds.count == 1,
               case .messageSenderUser(let sender) = message.senderId,
               sender.userId == content.memberUserIds[0]
            {
                return String(localized: .serviceJoinedGroup(actor))
            }
            let names = await userNames(service: service, userIds: content.memberUserIds)
            return names.isEmpty
                ? String(localized: .serviceAddedNewMembers(actor))
                : String(localized: .serviceAddedMembers(actor, names.joined(separator: ", ")))
        case .messageChatJoinByLink:
            return String(localized: .serviceJoinedByLink(actor))
        case .messageChatJoinByRequest:
            return String(localized: .serviceJoinedByRequest(actor))
        case .messageChatDeleteMember(let content):
            if case .messageSenderUser(let sender) = message.senderId, sender.userId == content.userId {
                return String(localized: .serviceLeftGroup(actor))
            }
            let member = await userName(service: service, userId: content.userId) ?? String(localized: .serviceAMember)
            return String(localized: .serviceRemovedMember(actor, member))
        case .messageChatUpgradeTo:
            return String(localized: .serviceUpgraded)
        case .messageChatUpgradeFrom:
            return String(localized: .serviceUpgraded)
        case .messagePinMessage:
            return String(localized: .servicePinned(actor))
        case .messageScreenshotTaken:
            return String(localized: .serviceScreenshot(actor))
        case .messageChatSetMessageAutoDeleteTime(let content):
            if content.messageAutoDeleteTime == 0 {
                return String(localized: .serviceAutoDeleteDisabled(actor))
            }
            return String(localized: .serviceAutoDeleteSet(actor, durationDescription(content.messageAutoDeleteTime)))
        case .messageCustomServiceAction(let content):
            return content.text
        default:
            return nil
        }
    }

    // MARK: Private

    private static func userName(service: any TelegramService, userId: Int64) async -> String? {
        guard let user = try? await service.getUser(userId: userId) else { return nil }
        return telegramUserDisplayName(user)
    }

    private static func userNames(service: any TelegramService, userIds: [Int64]) async -> [String] {
        var names = [String]()
        for userId in userIds.prefix(10) {
            if let name = await userName(service: service, userId: userId) {
                names.append(name)
            }
        }
        if userIds.count > 10 {
            names.append(String(localized: .serviceOthers(userIds.count - 10)))
        }
        return names
    }

    private static func durationDescription(_ seconds: Int) -> String {
        if seconds.isMultiple(of: 86400) {
            let days = seconds / 86400
            return String(localized: .callDurationDays(days))
        }
        if seconds.isMultiple(of: 3600) {
            let hours = seconds / 3600
            return String(localized: .callDurationHours(hours))
        }
        if seconds.isMultiple(of: 60) {
            let minutes = seconds / 60
            return String(localized: .callDurationMinutes(minutes))
        }
        return String(localized: .callDurationSeconds(seconds))
    }
}
