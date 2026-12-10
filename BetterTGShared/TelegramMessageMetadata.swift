// TelegramMessageMetadata.swift

import Foundation
import TDLibKit

func telegramMessageContentDescription(_ message: Message) -> String {
    // `MessageSupergroupChatCreate` covers both supergroups and channels (TDLib doesn't
    // distinguish at the content level - a channel is a supergroup with no visible member
    // list) - `isChannelPost` is set on every message posted in a channel, so it's the only
    // way to tell them apart here.
    if case .messageSupergroupChatCreate = message.content, message.isChannelPost {
        return String(localized: .serviceChannelCreated)
    }
    if case .messageCall(let content) = message.content {
        return TelegramCallMessagePresentation(
            content: content,
            isOutgoing: message.isOutgoing,
        ).contentDescription
    }
    if case .messageGroupCall(let content) = message.content {
        return TelegramGroupCallMessagePresentation(
            content: content,
            isOutgoing: message.isOutgoing,
            messageDate: message.date,
        ).contentDescription
    }
    return telegramMessageContentDescription(message.content)
}

/// The chat list only receives TDLib's last message, not every member of its media album.
/// Match Telegram-iOS by preferring an album caption and otherwise identifying the grouped
/// media as an album, without guessing an item count that isn't available here.
func telegramChatListMessageDescription(_ message: Message) -> String {
    if case .messageCall(let content) = message.content {
        return TelegramCallMessagePresentation(
            content: content,
            isOutgoing: message.isOutgoing,
        ).title
    }
    if case .messageGroupCall(let content) = message.content {
        return TelegramGroupCallMessagePresentation(
            content: content,
            isOutgoing: message.isOutgoing,
            messageDate: message.date,
        ).title
    }
    // Files and music sent together share an album id too, but they aren't an album: like the
    // chat, which groups only photos and videos, describe them as what they are.
    guard message.mediaAlbumId != 0, telegramMessageSupportsVisualAlbum(message) else {
        return telegramMessageContentDescription(message)
    }
    if let caption = telegramMessageFormattedText(message)?.text, !caption.isEmpty {
        return caption
    }
    return String(localized: .contentTypeAlbumNoCount)
}

func telegramMessageFormattedText(_ message: Message) -> FormattedText? {
    switch message.content {
    case .messageAudio(let content): content.caption.text.isEmpty ? nil : content.caption
    case .messageDocument(let content): content.caption.text.isEmpty ? nil : content.caption
    case .messagePhoto(let content): content.caption.text.isEmpty ? nil : content.caption
    case .messageText(let content): content.text.text.isEmpty ? nil : content.text
    case .messageVideo(let content): content.caption.text.isEmpty ? nil : content.caption
    case .messageVideoNote: nil
    case .messageVoiceNote(let content): content.caption.text.isEmpty ? nil : content.caption
    case .messageAnimation(let content): content.caption.text.isEmpty ? nil : content.caption
    default: nil
    }
}

func telegramMessageContentDescription(_ content: MessageContent) -> String {
    if let typed = telegramTypedContent(content) {
        return typed.description(owner: .none)
    }
    return switch content {
    case .messageText(let content):
        if let preview = content.linkPreview {
            [content.text.text, TelegramLinkPreviewPresentation(preview).accessibilityDescription]
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
        } else {
            content.text.text
        }
    case .messageCall:
        String(localized: .messageCall)
    case .messageGroupCall(let content):
        content.wasMissed ? String(localized: .messageGroupCallDeclined) : String(localized: .messageGroupCall)
    case .messageBasicGroupChatCreate, .messageSupergroupChatCreate:
        String(localized: .serviceGroupCreated)
    case .messageChatChangeTitle:
        String(localized: .serviceGroupNameChanged)
    case .messageChatChangePhoto:
        String(localized: .serviceGroupPhotoChanged)
    case .messageChatDeletePhoto:
        String(localized: .serviceGroupPhotoRemoved)
    case .messageChatAddMembers:
        String(localized: .serviceMembersAdded)
    case .messageChatJoinByLink:
        String(localized: .serviceMemberJoinedByLink)
    case .messageChatJoinByRequest:
        String(localized: .serviceMemberJoinedByRequest)
    case .messageChatDeleteMember:
        String(localized: .serviceMemberLeftOrRemoved)
    case .messageChatOwnerChanged, .messageChatOwnerLeft:
        String(localized: .serviceGroupOwnerChanged)
    case .messageChatUpgradeFrom, .messageChatUpgradeTo:
        String(localized: .serviceGroupUpgraded)
    case .messagePinMessage:
        String(localized: .serviceMessagePinned)
    case .messageScreenshotTaken:
        String(localized: .serviceScreenshotTaken)
    case .messageChatSetMessageAutoDeleteTime:
        String(localized: .serviceAutoDeleteChanged)
    case .messageCustomServiceAction(let content):
        content.text
    case .messageUnsupported:
        String(localized: .messageUnsupported)
    default:
        String(localized: .messageGeneric)
    }
}

/// Non-text content as a type plus details, so callers that know the sender can fold the owner
/// into the type ("Your photo: …"). `nil` for text, calls and service messages.
func telegramTypedContent(_ content: MessageContent) -> TelegramTypedContent? {
    switch content {
    case .messagePhoto(let content):
        TelegramTypedContent(kind: .photo, detail: content.caption.text)
    case .messageVoiceNote(let content):
        TelegramTypedContent(kind: .voiceMessage, detail: content.caption.text)
    case .messageExpiredVoiceNote:
        TelegramTypedContent(kind: .expiredVoiceMessage)
    case .messageAudio(let content):
        TelegramTypedContent(kind: .audioMessage, detail: telegramAudioDetails(content), detailStyle: .comma)
    case .messageVideo(let content):
        TelegramTypedContent(kind: .video, detail: content.caption.text)
    case .messageVideoNote:
        TelegramTypedContent(kind: .videoMessage)
    case .messageExpiredVideoNote:
        TelegramTypedContent(kind: .expiredVideoMessage)
    case .messageAnimation(let content):
        TelegramTypedContent(kind: .gif, detail: content.caption.text)
    case .messageDocument(let content):
        TelegramTypedContent(
            kind: .file,
            detail: content.caption.text.isEmpty
                ? content.document.fileName
                : "\(content.document.fileName), \(content.caption.text)",
        )
    case .messagePoll(let content):
        TelegramPollPresentation(content).typedContent
    case .messageChecklist(let content):
        TelegramChecklistPresentation(content).typedContent
    case .messageContact(let content):
        TelegramContactPresentation(content).typedContent
    case .messageLiveLocation, .messageLocation, .messageVenue:
        TelegramLocationPresentation(content)?.typedContent ?? TelegramTypedContent(kind: .location)
    case .messageSticker(let content):
        TelegramTypedContent(kind: .sticker, detail: content.sticker.emoji, detailStyle: .space)
    default:
        nil
    }
}

func telegramQuotedMessageExcerpt(_ text: String, characterLimit: Int = 80) -> String {
    let normalized = text.split(whereSeparator: \Character.isWhitespace).joined(separator: " ")
    guard normalized.count > characterLimit else { return normalized }
    return String(normalized.prefix(max(0, characterLimit))).trimmingCharacters(in: .whitespaces) + "…"
}

func telegramMessageDateDescription(_ timestamp: Int) -> String {
    Date(timeIntervalSince1970: TimeInterval(timestamp)).formatted(date: .abbreviated, time: .shortened)
}

/// `nil` for any message TDLib hasn't reported a view count for - in practice that's every
/// message except channel posts, but this gates on the count itself (matching Telegram-iOS's own
/// `impressionCount == 0 ? nil : impressionCount`) rather than on chat kind, so it also covers any
/// other context TDLib ever attaches a view count to. Spells the number out in full rather than
/// abbreviating ("1.2K") to match this app's own convention for member/subscriber counts.
func telegramMessageViewCountDescription(_ message: Message) -> String? {
    guard let viewCount = message.interactionInfo?.viewCount, viewCount > 0 else { return nil }
    return String(localized: .messageViewCount(viewCount))
}

/// Short label for a chat list row's preview date: just the time for today, otherwise the date -
/// showing a bare time for an old message would misread as "sent today".
func telegramChatListTimestamp(
    _ timestamp: Int,
    relativeTo now: Foundation.Date = Foundation.Date(),
    calendar: Calendar = .autoupdatingCurrent,
) -> String {
    let date = Foundation.Date(timeIntervalSince1970: TimeInterval(timestamp))
    if calendar.isDate(date, inSameDayAs: now) {
        return date.formatted(date: .omitted, time: .shortened)
    }
    return date.formatted(.dateTime.month(.abbreviated).day())
}

/// Date label for a Recent Calls row: always carries the time (a call list has few rows and the
/// time matters), with a relative day name for anything within the past week.
func telegramCallListTimestamp(
    _ timestamp: Int,
    relativeTo now: Foundation.Date = Foundation.Date(),
    calendar: Calendar = .autoupdatingCurrent,
) -> String {
    let date = Foundation.Date(timeIntervalSince1970: TimeInterval(timestamp))
    let time = date.formatted(date: .omitted, time: .shortened)
    if calendar.isDateInToday(date) {
        return time
    }
    if calendar.isDateInYesterday(date) {
        return String(localized: .dateYesterdayAtTime(time))
    }
    let dayGap = calendar.dateComponents(
        [.day],
        from: calendar.startOfDay(for: date),
        to: calendar.startOfDay(for: now),
    )
    .day ?? .max
    if (1..<7).contains(dayGap) {
        return String(localized: .dateWeekdayAtTime(date.formatted(.dateTime.weekday(.abbreviated)), time))
    }
    if calendar.isDate(date, equalTo: now, toGranularity: .year) {
        return String(localized: .dateDayAtTime(date.formatted(.dateTime.month(.abbreviated).day()), time))
    }
    return String(localized: .dateDayAtTime(date.formatted(.dateTime.year().month(.abbreviated).day()), time))
}

/// Call duration as `m:ss`, or `h:mm:ss` once it passes an hour.
func telegramCallDurationClock(_ seconds: Int) -> String {
    let value = max(0, seconds)
    let hours = value / 3600
    let minutes = (value % 3600) / 60
    let remainingSeconds = value % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
    }
    return String(format: "%d:%02d", minutes, remainingSeconds)
}

func telegramMessageDayHeading(
    _ timestamp: Int,
    relativeTo now: Foundation.Date = Foundation.Date(),
    calendar: Calendar = .autoupdatingCurrent,
) -> String {
    let date = Foundation.Date(timeIntervalSince1970: TimeInterval(timestamp))
    if calendar.isDate(date, inSameDayAs: now) {
        return String(localized: .dateToday)
    }
    if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
       calendar.isDate(date, inSameDayAs: yesterday)
    {
        return String(localized: .dateYesterday)
    }

    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.locale = .autoupdatingCurrent
    formatter.timeZone = calendar.timeZone
    formatter.dateStyle = .long
    formatter.timeStyle = .none
    return formatter.string(from: date)
}

func telegramMessageEditStatus(_ message: Message) -> String? {
    message.editDate > 0 ? String(localized: .messageEdited) : nil
}

/// The file TDLib uploads to send this message, if it has one.
func telegramUploadFile(of content: MessageContent) -> File? {
    switch content {
    case .messagePhoto(let photo):
        photo.photo.sizes.max { $0.width * $0.height < $1.width * $1.height }?.photo
    case .messageVideo(let video):
        video.video.video
    case .messageDocument(let document):
        document.document.document
    case .messageAudio(let audio):
        audio.audio.audio
    case .messageAnimation(let animation):
        animation.animation.animation
    case .messageVoiceNote(let voiceNote):
        voiceNote.voiceNote.voice
    case .messageVideoNote(let videoNote):
        videoNote.videoNote.video
    default:
        nil
    }
}

/// Whole percent of `files` uploaded together, once TDLib knows all their sizes.
func telegramUploadPercent(_ files: [File]) -> Int? {
    guard !files.isEmpty else { return nil }
    let sizes = files.map { file in
        (uploaded: file.remote.uploadedSize, total: max(file.size, file.expectedSize))
    }
    guard sizes.allSatisfy({ $0.total > 0 }) else { return nil }
    let total = sizes.reduce(Int64(0)) { $0 + $1.total }
    let uploaded = sizes.reduce(Int64(0)) { $0 + min($1.uploaded, $1.total) }
    return Int(min(100, uploaded * 100 / total))
}

/// `uploadPercent`: how much of the message's file has uploaded while it's sending, if known.
func telegramMessageDeliveryStatus(
    _ message: Message,
    lastReadOutboxMessageId: Int64,
    uploadPercent: Int? = nil,
) -> String? {
    guard message.isOutgoing else { return nil }
    switch message.sendingState {
    case .messageSendingStatePending:
        if let uploadPercent {
            return String(localized: .messageStatusSendingProgress((Double(uploadPercent) / 100).formatted(.percent)))
        }
        return String(localized: .messageStatusSending)
    case .messageSendingStateFailed:
        return String(localized: .messageStatusFailed)
    case nil:
        return message.id <= lastReadOutboxMessageId
            ? String(localized: .messageStatusSeen)
            : String(localized: .messageStatusSent)
    }
}

func telegramVoicePlaybackDescription(duration: Int, elapsed: Int) -> String {
    String(localized: .voiceMessageDurationPlayed(telegramSpokenDuration(duration), telegramSpokenDuration(elapsed)))
}

func telegramAudioDescription(_ content: MessageAudio) -> String {
    TelegramTypedContent(kind: .audioMessage, detail: telegramAudioDetails(content), detailStyle: .comma)
        .description(owner: .none)
}

/// "Song, by Artist, duration 2:56[, caption]" - what follows "Audio message".
func telegramAudioDetails(_ content: MessageAudio) -> String {
    let title = telegramAudioTitle(content.audio)
    let duration = telegramClockDuration(content.audio.duration)
    let details =
        if content.audio.performer.isEmpty {
            String(localized: .audioMessageDetails(title, duration))
        } else {
            String(localized: .audioMessageDetailsWithPerformer(title, content.audio.performer, duration))
        }
    return content.caption.text.isEmpty ? details : "\(details), \(content.caption.text)"
}

func telegramAudioTitle(_ audio: Audio) -> String {
    if !audio.title.isEmpty {
        return audio.title
    }
    if !audio.fileName.isEmpty {
        return audio.fileName
    }
    return String(localized: .audioUnknownTrack)
}

func telegramClockDuration(_ seconds: Int) -> String {
    String(format: "%d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
}

/// "2 minutes, 56 seconds", in the user's language.
func telegramSpokenDuration(_ seconds: Int) -> String {
    Duration.seconds(max(0, seconds))
        .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
}
