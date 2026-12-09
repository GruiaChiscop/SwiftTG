// ShareAttachmentThumbnail.swift

import AVFoundation
import ImageIO
import SwiftUI

// MARK: - ShareAttachmentThumbnail

/// The picture of a shared photo or video, fitted to the row. Loaded off the main thread from a
/// downsized thumbnail, since a Share Extension runs under a tight memory budget (~120MB).
struct ShareAttachmentThumbnail: View {
    // MARK: Internal

    let attachment: ShareAttachmentPreview

    var body: some View {
        Group {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay {
                        if attachment.kind == .video {
                            Image(systemName: "play.circle.fill")
                                .font(.largeTitle)
                                .foregroundStyle(.white)
                                .shadow(radius: 4)
                        }
                    }
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: Self.maxHeight)
        .frame(minHeight: 60)
        .task(id: attachment.id) {
            thumbnail = await Self.loadThumbnail(url: attachment.url, kind: attachment.kind)
        }
    }

    // MARK: Private

    private static let maxHeight: CGFloat = 220
    /// Pixels: enough for `maxHeight` at 3x.
    private nonisolated static let maxPixelSize = 660

    @State private var thumbnail: UIImage?

    @concurrent private static func loadThumbnail(url: URL, kind: ShareAttachmentPreview.Kind) async -> UIImage? {
        switch kind {
        case .photo:
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return UIImage(cgImage: cgImage)
        case .video:
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
            guard let (cgImage, _) = try? await generator.image(at: .zero) else { return nil }
            return UIImage(cgImage: cgImage)
        case .document:
            return nil
        }
    }
}
