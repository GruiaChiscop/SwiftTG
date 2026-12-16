// TelegramMemberPermissions.swift

@preconcurrency import TDLibKit

/// What regular members of a group may do, as a mutable copy of TDLib's `ChatPermissions` for the
/// Permissions screen. `sendsMedia` is Telegram's "Send Media" switch over all the media kinds.
struct TelegramMemberPermissions: Equatable {
    // MARK: Lifecycle

    init() {}

    init(_ permissions: ChatPermissions) {
        self.sendsMessages = permissions.canSendBasicMessages
        self.sendsPhotos = permissions.canSendPhotos
        self.sendsVideos = permissions.canSendVideos
        self.sendsStickersAndGIFs = permissions.canSendOtherMessages
        self.sendsMusic = permissions.canSendAudios
        self.sendsFiles = permissions.canSendDocuments
        self.sendsVoiceNotes = permissions.canSendVoiceNotes
        self.sendsVideoNotes = permissions.canSendVideoNotes
        self.embedsLinks = permissions.canAddLinkPreviews
        self.sendsPolls = permissions.canSendPolls
        self.reacts = permissions.canReactToMessages
        self.addsMembers = permissions.canInviteUsers
        self.pinsMessages = permissions.canPinMessages
        self.editsOwnTag = permissions.canEditTag
        self.createsTopics = permissions.canCreateTopics
        self.changesInfo = permissions.canChangeInfo
    }

    // MARK: Internal

    static var mediaPermissions: [WritableKeyPath<Self, Bool>] {
        [
            \.sendsPhotos, \.sendsVideos, \.sendsStickersAndGIFs, \.sendsMusic, \.sendsFiles,
            \.sendsVoiceNotes, \.sendsVideoNotes, \.embedsLinks, \.sendsPolls, \.reacts,
        ]
    }

    var sendsPhotos = false
    var sendsVideos = false
    var sendsStickersAndGIFs = false
    var sendsMusic = false
    var sendsFiles = false
    var sendsVoiceNotes = false
    var sendsVideoNotes = false
    var sendsPolls = false
    var reacts = false
    var addsMembers = false
    var pinsMessages = false
    var editsOwnTag = false
    var createsTopics = false
    var changesInfo = false

    /// Like Telegram, links need messages: forbidding messages forbids links too.
    var sendsMessages = false {
        didSet {
            if !sendsMessages {
                embedsLinks = false
            }
        }
    }

    /// Like Telegram, allowing links allows messages too.
    var embedsLinks = false {
        didSet {
            if embedsLinks {
                sendsMessages = true
            }
        }
    }

    /// On when every media kind is allowed; switching it sets them all, like Telegram.
    var sendsMedia: Bool {
        get { Self.mediaPermissions.allSatisfy { self[keyPath: $0] } }
        set {
            for keyPath in Self.mediaPermissions {
                self[keyPath: keyPath] = newValue
            }
        }
    }

    var chatPermissions: ChatPermissions {
        ChatPermissions(
            canAddLinkPreviews: embedsLinks,
            canChangeInfo: changesInfo,
            canCreateTopics: createsTopics,
            canEditTag: editsOwnTag,
            canInviteUsers: addsMembers,
            canPinMessages: pinsMessages,
            canReactToMessages: reacts,
            canSendAudios: sendsMusic,
            canSendBasicMessages: sendsMessages,
            canSendDocuments: sendsFiles,
            canSendOtherMessages: sendsStickersAndGIFs,
            canSendPhotos: sendsPhotos,
            canSendPolls: sendsPolls,
            canSendVideoNotes: sendsVideoNotes,
            canSendVideos: sendsVideos,
            canSendVoiceNotes: sendsVoiceNotes,
        )
    }

    /// How many media kinds are allowed and how many there are, for Send Media's "8/10".
    var mediaCount: (enabled: Int, total: Int) {
        let values = Self.mediaPermissions.map { self[keyPath: $0] }
        return (values.count(where: \.self), values.count)
    }

    var allowsEverything: Bool { Self.allKeyPaths.allSatisfy { self[keyPath: $0] } }

    /// How many permissions are on and how many there are, counting each media kind on its own,
    /// for Telegram's "13/15" Permissions label. Topics only count in a forum.
    func enabledCount(isForum: Bool) -> (enabled: Int, total: Int) {
        var values = Self.mediaPermissions.map { self[keyPath: $0] }
        values += [sendsMessages, addsMembers, pinsMessages, editsOwnTag, changesInfo]
        if isForum {
            values.append(createsTopics)
        }
        return (values.count(where: \.self), values.count)
    }

    /// These permissions with everything `limit` doesn't allow turned off.
    func limited(to limit: Self) -> Self {
        var result = self
        for keyPath in Self.allKeyPaths where !limit[keyPath: keyPath] {
            result[keyPath: keyPath] = false
        }
        return result
    }

    // MARK: Private

    private static var allKeyPaths: [WritableKeyPath<Self, Bool>] {
        mediaPermissions + [
            \.sendsMessages,
            \.addsMembers,
            \.pinsMessages,
            \.editsOwnTag,
            \.createsTopics,
            \.changesInfo,
        ]
    }
}
