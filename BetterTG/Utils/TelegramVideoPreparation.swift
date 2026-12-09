// TelegramVideoPreparation.swift

import AVFoundation
import UIKit

// MARK: - PreparedVideo

struct PreparedVideo {
    let videoURL: URL
    let thumbnailURL: URL?
    let thumbnailSize: CGSize
    let duration: Int
    let width: Int
    let height: Int
}

// MARK: - TelegramVideoPreparation

/// Gets a video ready to send as a video, like Telegram-iOS's share extension
/// (`ShareItems.swift`): re-encoded to H.264 MPEG-4 - TDLib expects that - at about Telegram's
/// "compressed medium" size (848pt long side), laid out for streaming, with a JPEG thumbnail of
/// the first frame no larger than the 320px TDLib accepts.
enum TelegramVideoPreparation {
    @concurrent static func prepare(_ sourceURL: URL, into directory: URL) async -> PreparedVideo? {
        let asset = AVURLAsset(url: sourceURL)
        let name = sourceURL.deletingPathExtension().lastPathComponent
        let videoURL = directory.appending(path: "\(name)-\(UUID().uuidString).mp4")

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset960x540) else {
            return nil
        }
        session.shouldOptimizeForNetworkUse = true
        do {
            try await session.export(to: videoURL, as: .mp4)
        } catch {
            return nil
        }

        let exported = AVURLAsset(url: videoURL)
        guard let track = try? await exported.loadTracks(withMediaType: .video).first,
              let (naturalSize, transform) = try? await track.load(.naturalSize, .preferredTransform),
              let duration = try? await exported.load(.duration)
        else { return nil }
        let size = naturalSize.applying(transform)

        let thumbnail = await thumbnail(of: exported, into: directory, name: name)
        return PreparedVideo(
            videoURL: videoURL,
            thumbnailURL: thumbnail?.url,
            thumbnailSize: thumbnail?.size ?? .zero,
            duration: Int(CMTimeGetSeconds(duration).rounded()),
            width: Int(abs(size.width)),
            height: Int(abs(size.height)),
        )
    }

    // MARK: Private

    private static func thumbnail(of asset: AVAsset, into directory: URL, name: String) async -> (url: URL, size: CGSize)? {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 320)
        guard let (cgImage, _) = try? await generator.image(at: .zero),
              let data = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.6)
        else { return nil }
        let url = directory.appending(path: "\(name)-\(UUID().uuidString)-thumb.jpg")
        guard (try? data.write(to: url)) != nil else { return nil }
        return (url, CGSize(width: cgImage.width, height: cgImage.height))
    }
}
