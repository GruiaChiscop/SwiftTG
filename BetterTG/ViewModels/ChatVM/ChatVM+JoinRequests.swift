// ChatVM+JoinRequests.swift

import Combine
import Foundation
@preconcurrency import TDLibKit

extension ChatVM {
    /// Seeds the Requests to Join bar from the chat snapshot and keeps it live.
    func startJoinRequestsObservation() {
        applyPendingJoinRequests(customChat.chat.pendingJoinRequests)
        let chatId = customChat.chat.id
        service.updatePublisher
            .compactMap { update -> UpdateChatPendingJoinRequests? in
                guard case .updateChatPendingJoinRequests(let value) = update,
                      value.chatId == chatId else { return nil }
                return value
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                Task { @MainActor in self?.applyPendingJoinRequests(value.pendingJoinRequests) }
            }
            .store(in: &cancellables)
    }

    /// Hides the bar until someone new asks to join.
    @MainActor func dismissJoinRequests() {
        guard let pendingJoinRequests else { return }
        TelegramJoinRequestsDismissals.dismiss(chatId: customChat.chat.id, userIds: pendingJoinRequests.userIds)
        joinRequestsBarCount = 0
    }

    @MainActor private func applyPendingJoinRequests(_ requests: ChatJoinRequestsInfo?) {
        pendingJoinRequests = requests
        // Telegram doesn't show the bar inside topics and comment threads.
        guard messageTopic == nil, let requests, requests.totalCount > 0,
              !TelegramJoinRequestsDismissals.isDismissed(chatId: customChat.chat.id, userIds: requests.userIds)
        else {
            joinRequestsBarCount = 0
            return
        }
        joinRequestsBarCount = requests.totalCount
        loadJoinRequestsBarUsers(Array(requests.userIds.prefix(3)))
    }

    /// Fetches the people shown in the bar; TDLib has them cached, since it sent their ids.
    @MainActor private func loadJoinRequestsBarUsers(_ userIds: [Int64]) {
        guard joinRequestsBarUsers.map(\.id) != userIds else { return }
        joinRequestsUsersTask?.cancel()
        let service = service
        joinRequestsUsersTask = Task { [weak self] in
            var users = [User]()
            for userId in userIds {
                if let user = try? await service.getUser(userId: userId) {
                    users.append(user)
                }
            }
            guard !Task.isCancelled else { return }
            self?.joinRequestsBarUsers = users
        }
    }
}
