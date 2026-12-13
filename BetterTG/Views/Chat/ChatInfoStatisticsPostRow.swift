// ChatInfoStatisticsPostRow.swift

import SwiftUI

/// A post in Recent Posts, like Telegram's: its text and date, with its views, shares and
/// reactions on the other side.
struct ChatInfoStatisticsPostRow: View {
    let post: TelegramChatStatistics.Post

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(post.text ?? "")
                    .lineLimit(1)
                if let date = post.date {
                    Text(date, format: .dateTime.day().month().year().hour().minute())
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 2) {
                Text(post.viewCount == 0 ? .statisticsPostNoViews : .statisticsPostViews(post.viewCount))
                if post.shareCount > 0 {
                    Text(.statisticsPostShares(post.shareCount))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if post.reactionCount > 0 {
                    Text(.statisticsPostReactions(post.reactionCount))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
