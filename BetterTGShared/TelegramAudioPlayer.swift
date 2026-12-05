// TelegramAudioPlayer.swift

@preconcurrency import AVFoundation
import MediaPlayer
import Observation
import SwiftUI
@preconcurrency import TDLibKit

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
    var isDownloaded = false
    var isPlaying = false
    var playbackError: String?
    private(set) var playlist = [Audio]()

    var canPlayNext: Bool {
        guard let currentPlaylistIndex else { return false }
        return playlist.indices.contains(currentPlaylistIndex + 1)
    }

    var canPlayPrevious: Bool {
        guard let currentPlaylistIndex else { return false }
        return currentPlaylistIndex > 0 || currentTime > 3
    }

    var currentAudio: Audio? {
        guard let currentFileId else { return nil }
        return playlist.first { $0.audio.id == currentFileId }
    }

    func toggle(
        audio: Audio,
        service: any TelegramService,
        playlist: [Audio] = [],
    ) {
        configurePlaylist(playlist, current: audio)
        self.service = service
        if currentFileId != audio.audio.id {
            prepare(audio: audio, service: service)
            play()
        } else if isPlaying {
            pause()
        } else {
            play()
        }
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
        guard let currentPlaylistIndex,
              playlist.indices.contains(currentPlaylistIndex + 1),
              let service
        else { return }
        prepare(audio: playlist[currentPlaylistIndex + 1], service: service)
        play()
    }

    func playPrevious() {
        if currentSeconds > 3 {
            seek(to: 0)
            return
        }
        guard let currentPlaylistIndex,
              currentPlaylistIndex > 0,
              let service
        else {
            seek(to: 0)
            return
        }
        prepare(audio: playlist[currentPlaylistIndex - 1], service: service)
        play()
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

    private var currentPlaylistIndex: Int? {
        guard let currentFileId else { return nil }
        return playlist.firstIndex { $0.audio.id == currentFileId }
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
        audioTrace(
            "prepare fileId=\(audio.audio.id) mime=\(audio.mimeType) duration=\(audio.duration) "
                + "size=\(audio.audio.size) expected=\(audio.audio.expectedSize) "
                + "downloaded=\(audio.audio.local.isDownloadingCompleted) "
                + "active=\(audio.audio.local.isDownloadingActive) prefix=\(audio.audio.local.downloadedPrefixSize)",
        )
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
                audioTrace("streamed item failed, downloading whole file")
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
            let status = player.timeControlStatus.rawValue
            let reason = player.reasonForWaitingToPlay?.rawValue ?? "none"
            let itemStatus = player.currentItem?.status.rawValue ?? -1
            let itemError = player.currentItem?.error.map { "\($0)" } ?? "none"
            Task { @MainActor [weak self] in
                guard let self, currentFileId == fileId else { return }
                audioTrace(
                    "timeControlStatus=\(status) waitingReason=\(reason) itemStatus=\(itemStatus) itemError=\(itemError)",
                )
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
                guard self?.currentFileId == fileId else { return }
                if self?.canPlayNext == true {
                    self?.playNext()
                } else {
                    self?.isPlaying = false
                    self?.isBuffering = false
                    self?.currentTime = self?.duration ?? 0
                    self?.updateNowPlaying()
                }
            }
        }
    }

    private func configurePlaylist(_ proposedPlaylist: [Audio], current audio: Audio) {
        var unique = [Audio]()
        var seenFileIds = Set<Int>()
        for item in proposedPlaylist where seenFileIds.insert(item.audio.id).inserted {
            unique.append(item)
        }
        // Callers pass the chat's audio oldest first; Telegram (iOS and Android) plays the other
        // way round - Next, and auto-advance at the end of a track, go to the older message.
        playlist =
            if unique.contains(where: { $0.audio.id == audio.audio.id }) {
                unique.reversed()
            } else {
                [audio]
            }
    }

    private func play() {
        guard let player else { return }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        #endif
        player.play()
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
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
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
                    updateDownloadState(file)
                    guard file.local.isDownloadingCompleted, !file.local.path.isEmpty else {
                        playbackError = "Audio download failed"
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

/// Audio playback decisions in the Chat Scroll Log (iOS DEBUG only).
@MainActor func audioTrace(_ message: @autoclosure () -> String) {
    #if os(iOS) && DEBUG
    chatScrollTrace("audio: " + message())
    #endif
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
                .accessibilityLabel("Playback progress")
                .accessibilityValue(
                    "\(telegramClockDuration(player.currentTime)) of \(telegramClockDuration(audio.duration))",
                )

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
                    .accessibilityElement(children: .combine)

                    Button("Previous", systemImage: "backward.fill") {
                        player.playPrevious()
                    }
                    .labelStyle(.iconOnly)
                    .disabled(!player.canPlayPrevious)

                    Button("Skip Backward", systemImage: "gobackward.5") {
                        player.seekBackward()
                    }
                    .labelStyle(.iconOnly)

                    Button(
                        player.isPlaying ? "Pause" : "Play",
                        systemImage: player.isPlaying ? "pause.fill" : "play.fill",
                    ) {
                        player.togglePlayback()
                    }
                    .labelStyle(.iconOnly)

                    Button("Skip Forward", systemImage: "goforward.5") {
                        player.seekForward()
                    }
                    .labelStyle(.iconOnly)

                    Button("Next", systemImage: "forward.fill") {
                        player.playNext()
                    }
                    .labelStyle(.iconOnly)
                    .disabled(!player.canPlayNext)

                    Button("Close Player", systemImage: "xmark") {
                        player.stop()
                    }
                    .labelStyle(.iconOnly)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(.bar)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Audio player")
        }
    }

    // MARK: Private

    @State private var player = TelegramAudioPlayer.shared
}
