// TelegramAudioPlayer.swift

@preconcurrency import AVFoundation
import Combine
import MediaPlayer
import Observation
import SwiftUI
@preconcurrency import TDLibKit

// MARK: - TelegramAudioPlaylistItem

/// One audio message in the player's queue - the message id lets the queue grow past what the
/// chat has loaded (`searchChatMessages`) and tell apart two messages sharing one file.
struct TelegramAudioPlaylistItem: Equatable {
    let chatId: Int64
    let messageId: Int64
    let audio: Audio

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.chatId == rhs.chatId && lhs.messageId == rhs.messageId && lhs.audio.audio.id == rhs.audio.audio.id
    }
}

// MARK: - TelegramAudioRepeatMode

enum TelegramAudioRepeatMode: String, CaseIterable {
    case off
    case playlist
    case track

    var title: String {
        switch self {
        case .off: String(localized: .audioPlayerRepeatOff)
        case .playlist: String(localized: .audioPlayerRepeatPlaylist)
        case .track: String(localized: .audioPlayerRepeatTrack)
        }
    }

    var next: Self {
        switch self {
        case .off: .playlist
        case .playlist: .track
        case .track: .off
        }
    }
}

// MARK: - TelegramAudioPlaybackOrder

/// `normal` is Telegram's: Next goes to the older message. `reversed` goes to the newer one.
enum TelegramAudioPlaybackOrder: String, CaseIterable {
    case normal
    case reversed
    case shuffle

    var title: String {
        switch self {
        case .normal: String(localized: .audioPlayerOrderNormal)
        case .reversed: String(localized: .audioPlayerOrderReversed)
        case .shuffle: String(localized: .audioPlayerOrderShuffle)
        }
    }

    var next: Self {
        switch self {
        case .normal: .reversed
        case .reversed: .shuffle
        case .shuffle: .normal
        }
    }
}

// MARK: - TelegramAudioPlayer

@MainActor @Observable final class TelegramAudioPlayer {
    // MARK: Lifecycle

    private init() {}

    deinit {
        MainActor.assumeIsolated {
            timeControlObservation?.invalidate()
            if let timeObserver {
                player?.removeTimeObserver(timeObserver)
            }
            if let playbackFinishedObserver {
                NotificationCenter.default.removeObserver(playbackFinishedObserver)
            }
            resourceLoader?.cancel()
            fallbackTask?.cancel()
        }
    }

    // MARK: Internal

    static let shared = TelegramAudioPlayer()

    var currentFileId: Int?
    var currentTime = 0
    var downloadedBytes: Int64 = 0
    var totalBytes: Int64 = 0
    var isBuffering = false
    /// The whole file is downloading before playback (FLAC, or after streaming failed), as
    /// opposed to buffering while streaming.
    var isDownloadingFile = false
    var isDownloaded = false
    var isPlaying = false
    var playbackError: String?
    private(set) var currentMessageId: Int64?
    /// In play order (see `order`).
    private(set) var playlist = [TelegramAudioPlaylistItem]()

    var playbackRate: Float = TelegramAudioPlayer.storedRate {
        didSet { UserDefaults.standard.set(playbackRate, forKey: Self.rateDefaultsKey) }
    }

    var repeatMode = TelegramAudioRepeatMode(
        rawValue: UserDefaults.standard.string(forKey: TelegramAudioPlayer.repeatDefaultsKey) ?? "",
    ) ?? .off {
        didSet {
            UserDefaults.standard.set(repeatMode.rawValue, forKey: Self.repeatDefaultsKey)
            updateNowPlaying()
        }
    }

    var order = TelegramAudioPlaybackOrder(
        rawValue: UserDefaults.standard.string(forKey: TelegramAudioPlayer.orderDefaultsKey) ?? "",
    ) ?? .normal {
        didSet {
            UserDefaults.standard.set(order.rawValue, forKey: Self.orderDefaultsKey)
            rebuildPlayOrder()
            updateNowPlaying()
        }
    }

    var canPlayNext: Bool {
        guard let currentPlaylistIndex else { return false }
        return playlist.indices.contains(currentPlaylistIndex + 1) || canLoadMore
            || (repeatMode == .playlist && playlist.count > 1)
    }

    var canPlayPrevious: Bool {
        guard let currentPlaylistIndex else { return false }
        return currentPlaylistIndex > 0 || currentTime > 3 || (repeatMode == .playlist && playlist.count > 1)
    }

    var currentAudio: Audio? {
        guard let currentMessageId else { return nil }
        return playlist.first { $0.messageId == currentMessageId }?.audio
    }

    func toggle(
        audio: Audio,
        messageId: Int64,
        chatId: Int64,
        service: any TelegramService,
        playlist: [TelegramAudioPlaylistItem] = [],
    ) {
        let item = TelegramAudioPlaylistItem(chatId: chatId, messageId: messageId, audio: audio)
        self.service = service
        if currentMessageId != messageId {
            configurePlaylist(playlist, current: item)
            start(item)
        } else if isPlaying {
            pause()
        } else {
            play()
        }
    }

    /// "Downloading 40%" / "Buffering 40%" while the current track waits for data, else nil.
    var loadingStatus: String? {
        guard isBuffering else { return nil }
        let percent = Int(Double(downloadedBytes) / Double(max(1, totalBytes)) * 100)
        let clamped = min(100, max(0, percent))
        return isDownloadingFile
            ? String(localized: .audioPlayerStatusDownloading(clamped))
            : String(localized: .audioPlayerStatusBuffering(clamped))
    }

    func cyclePlaybackRate() {
        playbackRate = TelegramVoicePlaybackRateSettings.next(after: playbackRate)
        player?.defaultRate = playbackRate
        if isPlaying {
            player?.rate = playbackRate
        }
        updateNowPlaying()
    }

    func togglePlayback() {
        if isPlaying {
            pause()
        } else {
            if duration > 0, currentTime >= duration {
                seek(to: 0)
            }
            play()
        }
    }

    func playNext() {
        Task { await advance(automatically: false) }
    }

    func playPrevious() {
        if currentSeconds > 3 {
            seek(to: 0)
            return
        }
        guard let currentPlaylistIndex else {
            seek(to: 0)
            return
        }
        if currentPlaylistIndex > 0 {
            start(playlist[currentPlaylistIndex - 1])
        } else if repeatMode == .playlist, let last = playlist.last, playlist.count > 1 {
            start(last)
        } else {
            seek(to: 0)
        }
    }

    func seekBackward() {
        seek(to: max(0, currentSeconds - 5))
    }

    func seekForward() {
        seek(to: min(Double(duration), currentSeconds + 5))
    }

    func seek(toSeconds seconds: Double) {
        seek(to: seconds)
    }

    func stop() {
        resetPlayback()
        playlist.removeAll()
        chronological.removeAll()
        currentMessageId = nil
        service = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        #endif
    }

    // MARK: Private

    @ObservationIgnored private var duration = 0
    @ObservationIgnored private var fallbackTask: Task<Void, Never>?
    @ObservationIgnored private var playbackFinishedObserver: NSObjectProtocol?
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var resourceLoader: TDLibAudioResourceLoader?
    @ObservationIgnored private var service: (any TelegramService)?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var timeControlObservation: NSKeyValueObservation?
    @ObservationIgnored private var registeredRemoteCommands = false
    @ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
    @ObservationIgnored private var fallbackProgress: AnyCancellable?
    /// Every known audio message of the chat, oldest first; `playlist` is this in play order.
    @ObservationIgnored private var chronological = [TelegramAudioPlaylistItem]()
    @ObservationIgnored private var isLoadingMore = false
    @ObservationIgnored private var reachedOldest = false
    @ObservationIgnored private var reachedNewest = false

    private static let rateDefaultsKey = "BetterTG.audioPlayback.rate"
    private static let repeatDefaultsKey = "BetterTG.audioPlayback.repeat"
    private static let orderDefaultsKey = "BetterTG.audioPlayback.order"

    private static var storedRate: Float {
        let stored = UserDefaults.standard.float(forKey: rateDefaultsKey)
        return TelegramVoicePlaybackRateSettings.presets.contains(stored) ? stored : 1
    }

    /// More of the chat's audio can still be fetched in the direction Next goes.
    private var canLoadMore: Bool {
        guard service != nil, !chronological.isEmpty else { return false }
        switch order {
        case .normal: return !reachedOldest
        case .reversed: return !reachedNewest
        case .shuffle: return false
        }
    }

    private var currentPlaylistIndex: Int? {
        guard let currentMessageId else { return nil }
        return playlist.firstIndex { $0.messageId == currentMessageId }
    }

    private func start(_ item: TelegramAudioPlaylistItem) {
        guard let service else { return }
        currentMessageId = item.messageId
        prepare(audio: item.audio, service: service)
        play()
    }

    /// Next, or the end of a track: the next item in play order, fetching more of the chat's
    /// audio first when the known list runs out, then wrapping round for Repeat Playlist.
    private func advance(automatically: Bool) async {
        if automatically, repeatMode == .track {
            seek(to: 0)
            play()
            return
        }
        guard let index = currentPlaylistIndex else { return }
        if !playlist.indices.contains(index + 1), canLoadMore {
            await loadMore()
        }
        guard let index = currentPlaylistIndex else { return }
        if playlist.indices.contains(index + 1) {
            start(playlist[index + 1])
        } else if repeatMode == .playlist, let first = playlist.first, playlist.count > 1 || automatically {
            start(first)
        } else if automatically {
            isPlaying = false
            isBuffering = false
            currentTime = duration
            updateNowPlaying()
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let service, let oldest = chronological.first, let newest = chronological.last
        else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let older = order == .normal
        let result = try? await service.searchChatMessages(
            chatId: oldest.chatId,
            filter: .searchMessagesFilterAudio,
            fromMessageId: older ? oldest.messageId : newest.messageId,
            limit: older ? 20 : 21,
            offset: older ? 0 : -20,
            query: "",
            senderId: nil,
            topicId: nil,
        )
        let known = Set(chronological.map(\.messageId))
        let found = (result?.messages ?? []).compactMap { message -> TelegramAudioPlaylistItem? in
            guard case .messageAudio(let content) = message.content, !known.contains(message.id) else { return nil }
            return TelegramAudioPlaylistItem(chatId: message.chatId, messageId: message.id, audio: content.audio)
        }
        let added = found.filter { older ? $0.messageId < oldest.messageId : $0.messageId > newest.messageId }
        guard !added.isEmpty else {
            if older { reachedOldest = true } else { reachedNewest = true }
            return
        }
        chronological = (chronological + added).sorted { $0.messageId < $1.messageId }
        rebuildPlayOrder()
    }

    private func rebuildPlayOrder() {
        switch order {
        case .normal:
            playlist = chronological.reversed()
        case .reversed:
            playlist = chronological
        case .shuffle:
            let current = chronological.filter { $0.messageId == currentMessageId }
            playlist = current + chronological.filter { $0.messageId != currentMessageId }.shuffled()
        }
    }

    private var currentSeconds: Double {
        guard let seconds = player?.currentTime().seconds, seconds.isFinite else { return Double(currentTime) }
        return seconds
    }

    private func resetPlayback() {
        player?.pause()
        removePlaybackObservers()
        resourceLoader?.cancel()
        resourceLoader = nil
        fallbackTask?.cancel()
        fallbackTask = nil
        fallbackProgress = nil
        isDownloadingFile = false
        player = nil
        currentFileId = nil
        currentTime = 0
        downloadedBytes = 0
        totalBytes = 0
        isBuffering = false
        isDownloaded = false
        isPlaying = false
        playbackError = nil
        duration = 0
    }

    private func prepare(audio: Audio, service: any TelegramService) {
        resetPlayback()
        currentFileId = audio.audio.id
        duration = audio.duration
        updateDownloadState(audio.audio)

        if audio.audio.local.isDownloadingCompleted, !audio.audio.local.path.isEmpty {
            configurePlayer(
                item: AVPlayerItem(url: URL(filePath: audio.audio.local.path)),
                fileId: audio.audio.id,
            )
            return
        }

        // AVFoundation plays FLAC from a local file but rejected it through the streaming
        // resource loader ("This media format is not supported", after ~25s stuck buffering).
        guard max(audio.audio.size, audio.audio.expectedSize) > 0, !audio.mimeType.lowercased().contains("flac")
        else {
            downloadAndPrepareFallback(audio: audio, service: service, autoplay: true)
            return
        }

        let loader = TDLibAudioResourceLoader(
            file: audio.audio,
            mimeType: audio.mimeType,
            duration: audio.duration,
            service: service,
            onFileUpdate: { [weak self] file in
                Task { @MainActor [weak self] in
                    guard let self, currentFileId == file.id else { return }
                    updateDownloadState(file)
                }
            },
            onFailure: { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, currentFileId == audio.audio.id else { return }
                    downloadAndPrepareFallback(audio: audio, service: service, autoplay: isPlaying)
                }
            },
        )
        resourceLoader = loader
        let asset = AVURLAsset(url: loader.assetURL)
        asset.resourceLoader.setDelegate(loader, queue: loader.queue)
        configurePlayer(item: AVPlayerItem(asset: asset), fileId: audio.audio.id)
        // Any other format the streamed item can't open falls back to a full download instead of
        // leaving the player waiting forever.
        let streamedAudio = audio
        itemStatusObservation = player?.currentItem?.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor [weak self] in
                guard let self, currentFileId == streamedAudio.audio.id else { return }
                // Always resume: the failed item also reports `.paused`, which already cleared
                // `isPlaying` by now.
                downloadAndPrepareFallback(audio: streamedAudio, service: service, autoplay: true)
            }
        }
    }

    private func configurePlayer(item: AVPlayerItem, fileId: Int) {
        let player = AVPlayer(playerItem: item)
        self.player = player
        timeControlObservation = player.observe(\.timeControlStatus, options: [
            .initial,
            .new,
        ]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self, currentFileId == fileId else { return }
                isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                // Something else paused the player (the system, another app's audio session):
                // show it as paused instead of a Pause button over silence.
                if player.timeControlStatus == .paused, isPlaying, fallbackTask == nil {
                    isPlaying = false
                    updateNowPlaying()
                }
            }
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main,
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, currentFileId == fileId, time.seconds.isFinite else { return }
                currentTime = max(0, Int(time.seconds))
            }
        }
        playbackFinishedObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: item,
            queue: .main,
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, currentFileId == fileId else { return }
                await advance(automatically: true)
            }
        }
    }

    private func configurePlaylist(_ proposedPlaylist: [TelegramAudioPlaylistItem], current: TelegramAudioPlaylistItem) {
        var unique = [TelegramAudioPlaylistItem]()
        var seen = Set<Int64>()
        for item in proposedPlaylist + [current] where item.chatId == current.chatId
            && seen.insert(item.messageId).inserted
        {
            unique.append(item)
        }
        chronological = unique.sorted { $0.messageId < $1.messageId }
        reachedOldest = false
        reachedNewest = false
        currentMessageId = current.messageId
        rebuildPlayOrder()
    }

    private func play() {
        guard let player else { return }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        #endif
        player.defaultRate = playbackRate
        player.play()
        player.rate = playbackRate
        isPlaying = true
        updateNowPlaying()
    }

    private func pause() {
        player?.pause()
        isPlaying = false
        updateNowPlaying()
    }

    private func seek(to seconds: Double) {
        guard let player else { return }
        let target = max(0, min(seconds, Double(duration)))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        currentTime = Int(target)
        updateNowPlaying()
    }

    // MARK: Now Playing

    /// Music shows on the lock screen and in Control Center, and headphone/AirPods controls drive
    /// it - like Telegram-iOS, which does this for music files but never for voice messages (see
    /// `Media`). Elapsed time and rate let the system advance the clock itself between updates.
    private func updateNowPlaying() {
        guard let audio = currentAudio else { return }
        registerRemoteCommandsIfNeeded()
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: telegramAudioTitle(audio),
            MPMediaItemPropertyPlaybackDuration: Double(audio.duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentSeconds,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackRate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(playbackRate),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if !audio.performer.isEmpty {
            info[MPMediaItemPropertyArtist] = audio.performer
        }
        if let artwork = nowPlayingArtwork(for: audio) {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        #endif
        let commands = MPRemoteCommandCenter.shared()
        commands.nextTrackCommand.isEnabled = canPlayNext
        commands.previousTrackCommand.isEnabled = canPlayPrevious || currentPlaylistIndex != nil
    }

    private func nowPlayingArtwork(for audio: Audio) -> MPMediaItemArtwork? {
        guard let path = audio.albumCoverThumbnail?.file.local.path, !path.isEmpty,
              audio.albumCoverThumbnail?.file.local.isDownloadingCompleted == true
        else { return nil }
        return telegramNowPlayingArtwork(contentsOfFile: path)
    }

    private func registerRemoteCommandsIfNeeded() {
        guard !registeredRemoteCommands else { return }
        registeredRemoteCommands = true
        telegramRegisterAudioRemoteCommands(for: self)
    }

    private func downloadAndPrepareFallback(
        audio: Audio,
        service: any TelegramService,
        autoplay: Bool,
    ) {
        guard fallbackTask == nil else { return }
        let fileId = audio.audio.id
        let shouldPlay = autoplay
        player?.pause()
        removePlaybackObservers()
        resourceLoader?.cancel(download: false)
        resourceLoader = nil
        player = nil
        isBuffering = true
        isDownloadingFile = true
        // Keeps the buffering percentage moving while the whole file downloads.
        fallbackProgress = service.filePublisher(fileId: fileId)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] file in
                Task { @MainActor [weak self] in
                    guard let self, currentFileId == fileId else { return }
                    updateDownloadState(file)
                }
            }
        fallbackTask = Task { [weak self] in
            do {
                let file = try await service.downloadFile(
                    fileId: fileId,
                    limit: 0,
                    offset: 0,
                    priority: 32,
                    synchronous: true,
                )
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self, currentFileId == fileId else { return }
                    fallbackTask = nil
                    fallbackProgress = nil
                    isDownloadingFile = false
                    updateDownloadState(file)
                    guard file.local.isDownloadingCompleted, !file.local.path.isEmpty else {
                        playbackError = String(localized: .audioPlayerErrorDownloadFailed)
                        isBuffering = false
                        isPlaying = false
                        return
                    }
                    configurePlayer(
                        item: AVPlayerItem(url: URL(filePath: file.local.path)),
                        fileId: fileId,
                    )
                    if shouldPlay {
                        play()
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self, currentFileId == fileId else { return }
                    fallbackTask = nil
                    fallbackProgress = nil
                    isDownloadingFile = false
                    playbackError = error.localizedDescription
                    isBuffering = false
                    isPlaying = false
                }
            }
        }
    }

    private func updateDownloadState(_ file: File) {
        downloadedBytes = file.local.downloadedSize
        totalBytes = max(file.size, file.expectedSize)
        isDownloaded = file.local.isDownloadingCompleted
    }

    private func removePlaybackObservers() {
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let timeObserver {
            player?.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        if let playbackFinishedObserver {
            NotificationCenter.default.removeObserver(playbackFinishedObserver)
            self.playbackFinishedObserver = nil
        }
    }
}

/// Built outside the main actor on purpose: MediaPlayer calls the artwork's image handler on its
/// own background queue, and a closure formed in `TelegramAudioPlayer` would be main-actor
/// isolated - Swift 6's runtime check crashed the app there.
nonisolated func telegramNowPlayingArtwork(contentsOfFile path: String) -> MPMediaItemArtwork? {
    #if os(iOS)
    guard let image = UIImage(contentsOfFile: path) else { return nil }
    return MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    #else
    guard let image = NSImage(contentsOfFile: path) else { return nil }
    nonisolated(unsafe) let artworkImage = image
    return MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in artworkImage }
    #endif
}

/// Same reason as `telegramNowPlayingArtwork`: MediaPlayer decides which queue runs these
/// handlers, so they're formed outside the main actor and only hop to it.
nonisolated func telegramRegisterAudioRemoteCommands(for player: TelegramAudioPlayer) {
    let commands = MPRemoteCommandCenter.shared()
    commands.playCommand.addTarget { [weak player] _ in
        Task { @MainActor in
            guard let player, !player.isPlaying else { return }
            player.togglePlayback()
        }
        return .success
    }
    commands.pauseCommand.addTarget { [weak player] _ in
        Task { @MainActor in
            guard let player, player.isPlaying else { return }
            player.togglePlayback()
        }
        return .success
    }
    commands.togglePlayPauseCommand.addTarget { [weak player] _ in
        Task { @MainActor in player?.togglePlayback() }
        return .success
    }
    commands.nextTrackCommand.addTarget { [weak player] _ in
        Task { @MainActor in player?.playNext() }
        return .success
    }
    commands.previousTrackCommand.addTarget { [weak player] _ in
        Task { @MainActor in player?.playPrevious() }
        return .success
    }
    commands.changePlaybackPositionCommand.addTarget { [weak player] event in
        guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
        let position = event.positionTime
        Task { @MainActor in player?.seek(toSeconds: position) }
        return .success
    }
}

// MARK: - TelegramAudioPlayerBar

struct TelegramAudioPlayerBar: View {
    // MARK: Internal

    var body: some View {
        if let audio = player.currentAudio {
            VStack(spacing: 0) {
                ProgressView(
                    value: Double(player.currentTime),
                    total: Double(max(1, audio.duration)),
                )
                .accessibilityLabel(Text(.audioPlayerProgress))
                .accessibilityValue(progressValue(for: audio))

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(telegramAudioTitle(audio))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if !audio.performer.isEmpty {
                            Text(audio.performer)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // One element, so VoiceOver doesn't read the vertically-centred Previous
                    // button between the title and the artist lines.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        audio.performer.isEmpty
                            ? telegramAudioTitle(audio)
                            : String(localized: .audioPlayerTitleAndPerformer(telegramAudioTitle(audio), audio.performer)),
                    )

                    Button(.audioPlayerPrevious, systemImage: "backward.fill") {
                        player.playPrevious()
                    }
                    .labelStyle(.iconOnly)
                    .disabled(!player.canPlayPrevious)

                    Button(.audioPlayerSkipBackward, systemImage: "gobackward.5") {
                        player.seekBackward()
                    }
                    .labelStyle(.iconOnly)

                    Button(
                        player.isPlaying ? .audioPlayerPause : .audioPlayerPlay,
                        systemImage: player.isPlaying ? "pause.fill" : "play.fill",
                    ) {
                        player.togglePlayback()
                    }
                    .labelStyle(.iconOnly)

                    Button(.audioPlayerSkipForward, systemImage: "goforward.5") {
                        player.seekForward()
                    }
                    .labelStyle(.iconOnly)

                    Button(.audioPlayerNext, systemImage: "forward.fill") {
                        player.playNext()
                    }
                    .labelStyle(.iconOnly)
                    .disabled(!player.canPlayNext)

                    Button(.audioPlayerClose, systemImage: "xmark") {
                        player.stop()
                    }
                    .labelStyle(.iconOnly)
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)

                HStack(spacing: 16) {
                    Button(TelegramVoicePlaybackRateSettings.title(for: player.playbackRate)) {
                        player.cyclePlaybackRate()
                    }
                    .accessibilityLabel(Text(.audioPlayerPlaybackSpeed))
                    .accessibilityValue(TelegramVoicePlaybackRateSettings.title(for: player.playbackRate))

                    Button(.audioPlayerOrder, systemImage: orderSymbol) {
                        player.order = player.order.next
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityValue(player.order.title)

                    Button(.audioPlayerRepeat, systemImage: repeatSymbol) {
                        player.repeatMode = player.repeatMode.next
                    }
                    .labelStyle(.iconOnly)
                    // Off and Playlist share the symbol; Off is dimmed, as in Telegram.
                    .foregroundStyle(player.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                    .accessibilityValue(player.repeatMode.title)

                    Spacer()
                }
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            .background(.bar)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(.audioPlayerLabel))
        }
    }

    // MARK: Private

    @State private var player = TelegramAudioPlayer.shared

    private func progressValue(for audio: Audio) -> String {
        let elapsed = telegramClockDuration(player.currentTime)
        let total = telegramClockDuration(audio.duration)
        if let status = player.playbackError ?? player.loadingStatus {
            return String(localized: .audioPlayerProgressValueWithStatus(status, elapsed, total))
        }
        return String(localized: .audioPlayerProgressValue(elapsed, total))
    }

    private var orderSymbol: String {
        switch player.order {
        case .normal: "arrow.down"
        case .reversed: "arrow.up"
        case .shuffle: "shuffle"
        }
    }

    private var repeatSymbol: String {
        switch player.repeatMode {
        case .off, .playlist: "repeat"
        case .track: "repeat.1"
        }
    }
}
