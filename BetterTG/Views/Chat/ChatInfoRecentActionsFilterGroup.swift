// ChatInfoRecentActionsFilterGroup.swift

import SwiftUI

/// One section of the Recent Actions filter, like Telegram's: a switch for the whole section,
/// how many of its kinds are on, and the kinds themselves when opened.
struct ChatInfoRecentActionsFilterGroup: View {
    // MARK: Internal

    let title: LocalizedStringResource
    let categories: [TelegramChatEventFilter.Category]
    @Binding var isOn: Bool
    @Binding var filter: TelegramChatEventFilter

    let categoryTitle: (TelegramChatEventFilter.Category) -> LocalizedStringResource

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ForEach(categories, id: \.self) { category in
                Toggle(categoryTitle(category), isOn: $filter[includes: category])
            }
        } label: {
            Toggle(isOn: $isOn) {
                LabeledContent(title, value: "\(categories.count { filter[includes: $0] })/\(categories.count)")
            }
        }
    }

    // MARK: Private

    @State private var isExpanded = false
}
