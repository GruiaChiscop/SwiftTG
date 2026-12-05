// TelegramTypedContent.swift

import Foundation

// MARK: - TelegramContentOwner

/// Whose typed content a description is for: "Your photo: …", "Photo from Ion: …", or just
/// "Photo: …" in a private chat - instead of "Your message: Photo: …" or "Message from Ion:
/// Photo: …".
enum TelegramContentOwner {
    case own
    case sender(String)
    /// Private chats and bots: the message is obviously theirs.
    case none
}

// MARK: - TelegramTypedContent

/// A non-text message described as its type plus optional details, so the type can be read with
/// its owner folded in. Each type and owner combination is its own catalog entry (one sentence per
/// language) instead of English words spliced together, since "Your" + "photo" doesn't translate.
struct TelegramTypedContent: Equatable {
    enum Kind: Equatable {
        case photo
        case video
        case gif
        case file
        case voiceMessage
        case videoMessage
        case audioMessage
        case location
        case liveLocation
        case poll
        case quiz
        case checklist
        case contact
        case sticker
        case album(itemCount: Int)
        case expiredVoiceMessage
        case expiredVideoMessage
    }

    /// How `detail` follows the type: "Photo: caption", "Audio message, Song, …", "Sticker 😀".
    enum DetailStyle: Equatable {
        case colon
        case comma
        case space
    }

    let kind: Kind
    var detail: String?
    var detailStyle: DetailStyle = .colon

    func description(owner: TelegramContentOwner) -> String {
        let type = kind.label(owner: owner)
        guard let detail, !detail.isEmpty else { return type }
        return switch detailStyle {
        case .colon: String(localized: .contentWithDetail(type, detail))
        case .comma: "\(type), \(detail)"
        case .space: "\(type) \(detail)"
        }
    }
}

extension TelegramTypedContent.Kind {
    func label(owner: TelegramContentOwner) -> String {
        switch (self, owner) {
        case (.photo, .none): String(localized: .contentTypePhoto)
        case (.photo, .own): String(localized: .contentTypePhotoOwn)
        case (.photo, .sender(let name)): String(localized: .contentTypePhotoFrom(name))
        case (.video, .none): String(localized: .contentTypeVideo)
        case (.video, .own): String(localized: .contentTypeVideoOwn)
        case (.video, .sender(let name)): String(localized: .contentTypeVideoFrom(name))
        case (.gif, .none): String(localized: .contentTypeGif)
        case (.gif, .own): String(localized: .contentTypeGifOwn)
        case (.gif, .sender(let name)): String(localized: .contentTypeGifFrom(name))
        case (.file, .none): String(localized: .contentTypeFile)
        case (.file, .own): String(localized: .contentTypeFileOwn)
        case (.file, .sender(let name)): String(localized: .contentTypeFileFrom(name))
        case (.voiceMessage, .none): String(localized: .contentTypeVoiceMessage)
        case (.voiceMessage, .own): String(localized: .contentTypeVoiceMessageOwn)
        case (.voiceMessage, .sender(let name)): String(localized: .contentTypeVoiceMessageFrom(name))
        case (.videoMessage, .none): String(localized: .contentTypeVideoMessage)
        case (.videoMessage, .own): String(localized: .contentTypeVideoMessageOwn)
        case (.videoMessage, .sender(let name)): String(localized: .contentTypeVideoMessageFrom(name))
        case (.audioMessage, .none): String(localized: .contentTypeAudioMessage)
        case (.audioMessage, .own): String(localized: .contentTypeAudioMessageOwn)
        case (.audioMessage, .sender(let name)): String(localized: .contentTypeAudioMessageFrom(name))
        case (.location, .none): String(localized: .contentTypeLocation)
        case (.location, .own): String(localized: .contentTypeLocationOwn)
        case (.location, .sender(let name)): String(localized: .contentTypeLocationFrom(name))
        case (.liveLocation, .none): String(localized: .contentTypeLiveLocation)
        case (.liveLocation, .own): String(localized: .contentTypeLiveLocationOwn)
        case (.liveLocation, .sender(let name)): String(localized: .contentTypeLiveLocationFrom(name))
        case (.poll, .none): String(localized: .contentTypePoll)
        case (.poll, .own): String(localized: .contentTypePollOwn)
        case (.poll, .sender(let name)): String(localized: .contentTypePollFrom(name))
        case (.quiz, .none): String(localized: .contentTypeQuiz)
        case (.quiz, .own): String(localized: .contentTypeQuizOwn)
        case (.quiz, .sender(let name)): String(localized: .contentTypeQuizFrom(name))
        case (.checklist, .none): String(localized: .contentTypeChecklist)
        case (.checklist, .own): String(localized: .contentTypeChecklistOwn)
        case (.checklist, .sender(let name)): String(localized: .contentTypeChecklistFrom(name))
        case (.contact, .none): String(localized: .contentTypeContact)
        case (.contact, .own): String(localized: .contentTypeContactOwn)
        case (.contact, .sender(let name)): String(localized: .contentTypeContactFrom(name))
        case (.sticker, .none): String(localized: .contentTypeSticker)
        case (.sticker, .own): String(localized: .contentTypeStickerOwn)
        case (.sticker, .sender(let name)): String(localized: .contentTypeStickerFrom(name))
        case (.album(let count), .none): String(localized: .contentTypeAlbum(count))
        case (.album(let count), .own): String(localized: .contentTypeAlbumOwn(count))
        case (.album(let count), .sender(let name)): String(localized: .contentTypeAlbumFrom(name, items: count))
        case (.expiredVoiceMessage, .none): String(localized: .contentTypeExpiredVoiceMessage)
        case (.expiredVoiceMessage, .own): String(localized: .contentTypeExpiredVoiceMessageOwn)
        case (.expiredVoiceMessage, .sender(let name)): String(localized: .contentTypeExpiredVoiceMessageFrom(name))
        case (.expiredVideoMessage, .none): String(localized: .contentTypeExpiredVideoMessage)
        case (.expiredVideoMessage, .own): String(localized: .contentTypeExpiredVideoMessageOwn)
        case (.expiredVideoMessage, .sender(let name)): String(localized: .contentTypeExpiredVideoMessageFrom(name))
        }
    }
}
