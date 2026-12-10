// Image.swift

import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Telegram-iOS's photo sizes and quality (`LegacyMediaPickers`, `FetchPhotoLibraryImageResource`):
/// 1280 px on the long side, or 2560 px when HD is on, JPEG 0.6. Keeps every photo well under
/// TDLib's 10 MB / 10000 px photo limits, and drawing it bakes the rotation into the pixels, so the
/// width and height sent to TDLib are the upright ones.
nonisolated enum OutgoingPhotoEncoding {
    /// Photos are staged at the HD size, so the HD switch can still be turned on before sending.
    static let maxPixelSide: CGFloat = 2560
    static let standardPixelSide: CGFloat = 1280
    static let jpegQuality: CGFloat = 0.6
    /// Like Telegram-iOS's `TG_photoHighQuality_v0`: off by default, and the last choice is kept.
    static let highQualityDefaultsKey = "sendPhotosInHighQuality"
}

func writeImage(_ uiImage: UIImage?) -> SelectedImage? {
    guard let uiImage else { return nil }

    guard let data = scaledForSending(uiImage).jpegData(compressionQuality: OutgoingPhotoEncoding.jpegQuality)
    else { return nil }
    return stageEncodedPhoto(data)
}

/// For picked or pasted image files: decodes straight to the sending size, upright, without
/// first decoding the full-resolution image.
func writeImage(data: Data) -> SelectedImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let encoded = encodedJPEG(from: source, maxPixelSide: OutgoingPhotoEncoding.maxPixelSide)
    else { return nil }
    return stageEncodedPhoto(encoded)
}

/// The file to send for a staged photo. With HD off, a photo larger than the standard size is
/// re-encoded at that size into a new staged file; otherwise the staged file itself is sent.
func photoFileForSending(at url: URL, highQuality: Bool) -> URL {
    guard !highQuality,
          let size = imagePixelSize(at: url),
          max(size.width, size.height) > OutgoingPhotoEncoding.standardPixelSide,
          let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let encoded = encodedJPEG(from: source, maxPixelSide: OutgoingPhotoEncoding.standardPixelSide)
    else { return url }
    let standardURL = TelegramOutgoingFileStaging.shared.imageFileURL()
    do {
        try encoded.write(to: standardURL, options: .atomic)
        return standardURL
    } catch {
        log("Error writing a standard-quality photo: \(error)")
        TelegramOutgoingFileStaging.shared.discard(fileURL: standardURL)
        return url
    }
}

private func encodedJPEG(from source: CGImageSource, maxPixelSide: CGFloat) -> Data? {
    guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSide,
        kCGImageSourceShouldCacheImmediately: true,
    ] as CFDictionary)
    else { return nil }

    let encoded = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(encoded, UTType.jpeg.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(destination, cgImage, [
        kCGImageDestinationLossyCompressionQuality: OutgoingPhotoEncoding.jpegQuality,
    ] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return encoded as Data
}

func downsampledImage(at url: URL, maxPixelSize: Int) -> UIImage? {
    guard maxPixelSize > 0,
          FileManager.default.fileExists(atPath: url.path),
          let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
              kCGImageSourceShouldCache: false,
              kCGImageSourceShouldCacheImmediately: true,
          ] as CFDictionary)
    else { return nil }

    return UIImage(cgImage: cgImage)
}

private func scaledForSending(_ image: UIImage) -> UIImage {
    let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    let longSide = max(pixelSize.width, pixelSize.height)
    guard longSide > 0 else { return image }
    let factor = min(1, OutgoingPhotoEncoding.maxPixelSide / longSide)
    let targetSize = CGSize(
        width: max(1, (pixelSize.width * factor).rounded(.down)),
        height: max(1, (pixelSize.height * factor).rounded(.down)),
    )
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
        image.draw(in: CGRect(origin: .zero, size: targetSize))
    }
}

private func stageEncodedPhoto(_ data: Data) -> SelectedImage? {
    let imageUrl = TelegramOutgoingFileStaging.shared.imageFileURL()
    do {
        try data.write(to: imageUrl, options: .atomic)
        // Keep only a small preview in the observable composer state. The file at `imageUrl` is
        // what TDLib uploads.
        guard let preview = downsampledImage(at: imageUrl, maxPixelSize: 320) else {
            TelegramOutgoingFileStaging.shared.discard(fileURL: imageUrl)
            return nil
        }
        return SelectedImage(image: Image(uiImage: preview), url: imageUrl)
    } catch {
        log("Error getting data for an image: \(error)")
        return nil
    }
}
