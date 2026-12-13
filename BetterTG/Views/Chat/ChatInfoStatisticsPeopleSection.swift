// ChatInfoStatisticsPeopleSection.swift

import SwiftUI

/// Top Members, Top Admins or Top Inviters. Like Telegram, a long list shows its first ten
/// people until Show More is pressed.
struct ChatInfoStatisticsPeopleSection: View {
    // MARK: Internal

    let title: String
    let period: ClosedRange<Foundation.Date>?
    let people: [TelegramChatStatistics.Person]
    let onOpen: (Int64) -> Void

    var body: some View {
        if !people.isEmpty {
            Section {
                ForEach(isCollapsed ? Array(people.prefix(Self.collapsedCount)) : people) { person in
                    Button {
                        onOpen(person.id)
                    } label: {
                        ChatInfoInviteLinkUserRow(user: person.user, detail: person.detail)
                    }
                    .buttonStyle(.plain)
                }
                if isCollapsed {
                    Button(String(localized: .statisticsShowMore(people.count - Self.collapsedCount)), action: expand)
                }
            } header: {
                ChatInfoStatisticsSectionHeader(title: title, period: period)
            }
        }
    }

    // MARK: Private

    /// Telegram collapses lists longer than twelve people to their first ten.
    private static let collapsedCount = 10
    private static let collapseThreshold = 12

    @State private var isExpanded = false

    private var isCollapsed: Bool {
        !isExpanded && people.count > Self.collapseThreshold
    }

    private func expand() {
        isExpanded = true
    }
}
