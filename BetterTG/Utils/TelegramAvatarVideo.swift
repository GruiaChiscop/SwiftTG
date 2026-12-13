// TelegramAvatarVideo.swift

import AVFoundation

// MARK: - TelegramAvatarVideo

/// Gets a video ready to be a group or channel photo, like Telegram's media editor does for
/// avatars: the centre square at 800×800, the first 10 seconds, no sound, H.264 at Telegram's
/// avatar bitrates.
enum TelegramAvatarVideo {
    // MARK: Internal

    enum Failure: Swift.Error {
        case unreadable
        case exportFailed
    }

    /// Returns the new video's temporary file, which the caller removes.
    @concurrent static func prepare(_ sourceURL: URL) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw Failure.unreadable
        }
        let (naturalSize, transform, frameRate) = try await track.load(
            .naturalSize,
            .preferredTransform,
            .nominalFrameRate,
        )
        let assetDuration = try await asset.load(.duration)
        let duration = min(CMTimeGetSeconds(assetDuration), maxDuration)
        let timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 600))

        // Turn the video upright, then scale and centre its square in the 800×800 frame.
        let upright = CGRect(origin: .zero, size: naturalSize).applying(transform)
        let side = min(abs(upright.width), abs(upright.height))
        let scale = size / side
        let crop = transform
            .concatenating(CGAffineTransform(translationX: -upright.minX, y: -upright.minY))
            .concatenating(CGAffineTransform(
                translationX: -(abs(upright.width) - side) / 2,
                y: -(abs(upright.height) - side) / 2,
            ))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
        var layer = AVVideoCompositionLayerInstruction.Configuration(assetTrack: track)
        layer.setTransform(crop, at: .zero)
        var instruction = AVVideoCompositionInstruction.Configuration()
        instruction.timeRange = timeRange
        instruction.layerInstructions = [AVVideoCompositionLayerInstruction(configuration: layer)]
        var configuration = AVVideoComposition.Configuration()
        configuration.renderSize = CGSize(width: size, height: size)
        configuration.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(min(frameRate, 60), 1).rounded()))
        configuration.instructions = [AVVideoCompositionInstruction(configuration: instruction)]
        let composition = AVVideoComposition(configuration: configuration)

        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = timeRange
        let output = AVAssetReaderVideoCompositionOutput(
            videoTracks: [track],
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA],
        )
        output.videoComposition = composition
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw Failure.exportFailed }
        reader.add(output)

        let videoURL = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: videoURL, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size),
            AVVideoHeightKey: Int(size),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate(duration: duration) * 1000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ])
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else { throw Failure.exportFailed }
        writer.add(input)
        let provider = reader.outputProvider(for: output)
        let receiver = writer.inputReceiver(for: input)
        do {
            try reader.start()
            try writer.start()
            writer.startSession(atSourceTime: .zero)
            var hasFrames = false
            while let sample = try await provider.next() {
                try Task.checkCancellation()
                try await receiver.append(sample)
                hasFrames = true
            }
            guard hasFrames else { throw Failure.exportFailed }
            receiver.finish()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? Failure.exportFailed }
            return videoURL
        } catch {
            // Nothing is left behind when it fails or is cancelled.
            if reader.status == .reading {
                reader.cancelReading()
            }
            if writer.status == .writing {
                writer.cancelWriting()
            }
            try? FileManager.default.removeItem(at: videoURL)
            throw error
        }
    }

    // MARK: Private

    private static let maxDuration: Double = 10
    private static let size: CGFloat = 800

    /// Telegram's avatar bitrates, in kbit/s: shorter videos get more.
    private static func bitrate(duration: Double) -> Int {
        switch duration {
        case ...2: 2400
        case ...5: 2000
        case ...8: 1500
        default: 1100
        }
    }
}
