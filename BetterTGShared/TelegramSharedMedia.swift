// TelegramSharedMedia.swift

import Foundation
import Observation
import TDLibKit

// MARK: - TelegramSharedMediaCategory

enum TelegramSharedMediaCategory: String, CaseIterable, Identifiable, Sendable {
    case media
    case files
    case links
    case music
    case voice

    // MARK: Internal

    var id: Self { self }

    var title: String {
        switch self {
        case .media: String(localized: .sharedMediaCategoryMedia)
        case .files: String(localized: .sharedMediaCategoryFiles)
        case .links: String(localized: .sharedMediaCategoryLinks)
        case .music: String(localized: .sharedMediaCategoryMusic)
        case .voice: String(localized: .sharedMediaCategoryVoice)
        }
    }

    var loadingTitle: LocalizedStringResource {
        switch self {
        case .media: .sharedMediaLoadingMedia
        case .files: .sharedMediaLoadingFiles
        case .links: .sharedMediaLoadingLinks
        case .music: .sharedMediaLoadingMusic
        case .voice: .sharedMediaLoadingVoice
        }
    }

    var loadFailedTitle: LocalizedStringResource {
        switch self {
        case .media: .sharedMediaLoadFailedMedia
        case .files: .sharedMediaLoadFailedFiles
        case .links: .sharedMediaLoadFailedLinks
        case .music: .sharedMediaLoadFailedMusic
        case .voice: .sharedMediaLoadFailedVoice
        }
    }

    var emptyTitle: LocalizedStringResource {
        switch self {
        case .media: .sharedMediaEmptyMedia
        case .files: .sharedMediaEmptyFiles
        case .links: .sharedMediaEmptyLinks
        case .music: .sharedMediaEmptyMusic
        case .voice: .sharedMediaEmptyVoice
        }
    }

    func emptyMessage(chatTitle: String) -> LocalizedStringResource {
        switch self {
        case .media: .sharedMediaEmptyMessageMedia(chatTitle)
        case .files: .sharedMediaEmptyMessageFiles(chatTitle)
        case .links: .sharedMediaEmptyMessageLinks(chatTitle)
        case .music: .sharedMediaEmptyMessageMusic(chatTitle)
        case .voice: .sharedMediaEmptyMessageVoice(chatTitle)
        }
    }

    var systemImage: String {
        switch self {
        case .media: "photo.on.rectangle"
        case .files: "doc"
        case .links: "link"
        case .music: "music.note"
        case .voice: "waveform"
        }
    }

    var filter: SearchMessagesFilter {
        switch self {
        case .media: .searchMessagesFilterPhotoAndVideo
        case .files: .searchMessagesFilterDocument
        case .links: .searchMessagesFilterUrl
        case .music: .searchMessagesFilterAudio
        case .voice: .searchMessagesFilterVoiceAndVideoNote
        }
    }
}

// MARK: - TelegramSharedMediaPage

struct TelegramSharedMediaPage: Equatable {
    var messages = [Message]()
    var nextFromMessageId: Int64 = 0
    var totalCount = -1
    var hasLoaded = false
    var isLoading = false
    var error: String?

    var hasMore: Bool { hasLoaded && nextFromMessageId != 0 }
}

// MARK: - TelegramSharedMediaStore

@MainActor @Observable final class TelegramSharedMediaStore {
    // MARK: Lifecycle

    init(chatId: Int64, service: any TelegramService) {
        self.chatId = chatId
        self.service = service
        self.pages = Dictionary(uniqueKeysWithValues: TelegramSharedMediaCategory.allCases.map {
            ($0, TelegramSharedMediaPage())
        })
    }

    // MARK: Internal

    let chatId: Int64

    private(set) var pages: [TelegramSharedMediaCategory: TelegramSharedMediaPage]

    func page(for category: TelegramSharedMediaCategory) -> TelegramSharedMediaPage {
        pages[category] ?? TelegramSharedMediaPage()
    }

    func load(_ category: TelegramSharedMediaCategory, reset: Bool = false) async {
        var page = reset ? TelegramSharedMediaPage() : page(for: category)
        guard !page.isLoading, reset || !page.hasLoaded || page.hasMore else { return }

        page.isLoading = true
        page.error = nil
        pages[category] = page

        do {
            let result = try await service.searchChatMessages(
                chatId: chatId,
                filter: category.filter,
                fromMessageId: reset ? 0 : page.nextFromMessageId,
                limit: 50,
                offset: 0,
                query: "",
                senderId: nil,
                topicId: nil,
            )
            var knownIds = Set(page.messages.map(\.id))
            page.messages.append(contentsOf: result.messages.filter { knownIds.insert($0.id).inserted })
            page.nextFromMessageId = result.nextFromMessageId
            page.totalCount = result.totalCount
            page.hasLoaded = true
            page.isLoading = false
            pages[category] = page
        } catch is CancellationError {
            page.isLoading = false
            pages[category] = page
        } catch {
            page.isLoading = false
            page.hasLoaded = true
            page.error = error.localizedDescription
            pages[category] = page
        }
    }

    // MARK: Private

    @ObservationIgnored private let service: any TelegramService
}

func telegramSharedMediaThumbnailFileId(_ message: Message) -> Int? {
    switch message.content {
    case .messagePhoto(let content):
        content.photo
            .sizes
            .min { lhs, rhs in
                abs(lhs.width - 320) < abs(rhs.width - 320)
            }?.photo
            .id
    case .messageVideo(let content):
        content.video.thumbnail?.file.id ?? content.cover?.sizes.first?.photo.id
    default:
        nil
    }
}

func telegramSharedMediaTitle(_ message: Message) -> String {
    switch message.content {
    case .messageDocument(let content):
        content.document.fileName.isEmpty ? String(localized: .sharedMediaFileFallback) : content.document.fileName
    case .messageAudio(let content):
        telegramAudioTitle(content.audio)
    case .messageVoiceNote(let content):
        String(localized: .sharedMediaVoiceMessage(telegramClockDuration(content.voiceNote.duration)))
    case .messageVideoNote(let content):
        String(localized: .sharedMediaVideoMessage(telegramClockDuration(content.videoNote.duration)))
    case .messagePhoto:
        String(localized: .sharedMediaPhoto)
    case .messageVideo(let content):
        String(localized: .sharedMediaVideo(telegramClockDuration(content.video.duration)))
    default:
        telegramMessageContentDescription(message)
    }
}

func telegramSharedMediaSubtitle(_ message: Message) -> String {
    var parts = [String]()
    switch message.content {
    case .messageDocument(let content):
        let size = max(content.document.document.size, content.document.document.expectedSize)
        if size > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        if !content.caption.text.isEmpty {
            parts.append(content.caption.text)
        }
    case .messageAudio(let content):
        if !content.audio.performer.isEmpty {
            parts.append(content.audio.performer)
        }
        parts.append(telegramClockDuration(content.audio.duration))
    case .messageVoiceNote(let content):
        if !content.caption.text.isEmpty {
            parts.append(content.caption.text)
        }
    case .messagePhoto(let content):
        if !content.caption.text.isEmpty {
            parts.append(content.caption.text)
        }
    case .messageVideo(let content):
        if !content.caption.text.isEmpty {
            parts.append(content.caption.text)
        }
    default:
        break
    }
    parts.append(telegramMessageDateDescription(message.date))
    return parts.joined(separator: ", ")
}
