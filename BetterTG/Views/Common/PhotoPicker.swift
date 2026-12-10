// PhotoPicker.swift

import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Called once, on the main actor, with every picked photo in the order the user chose them.
typealias PhotoPickerOnSelection = @MainActor (_ images: [SelectedImage]) -> Void

// MARK: - PhotoPicker

struct PhotoPicker: UIViewControllerRepresentable {
    @MainActor final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        // MARK: Lifecycle

        init(onStart: @escaping @MainActor () -> Void, onSelection: @escaping PhotoPickerOnSelection) {
            self.onStart = onStart
            self.onSelection = onSelection
        }

        // MARK: Internal

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard !results.isEmpty else { return }
            let providers = results.map(\.itemProvider)
                .filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
            onStart()
            Task {
                // One at a time and in selection order, so the result keeps the user's order and
                // only one photo is decoded at once.
                var images = [SelectedImage]()
                for provider in providers {
                    guard let data = await Self.loadImageData(from: provider),
                          let image = await Self.stage(data)
                    else { continue }
                    images.append(image)
                }
                onSelection(images)
            }
        }

        // MARK: Private

        private let onStart: @MainActor () -> Void
        private let onSelection: PhotoPickerOnSelection

        /// Scaling and encoding a full-resolution photo is too slow for the main thread.
        @concurrent private static func stage(_ data: Data) async -> SelectedImage? {
            writeImage(data: data)
        }

        private static func loadImageData(from provider: NSItemProvider) async -> Data? {
            await withCheckedContinuation { continuation in
                _ = provider.loadDataRepresentation(for: .image) { data, error in
                    if let error {
                        log("Error picking image: \(error)")
                    }
                    continuation.resume(returning: data)
                }
            }
        }
    }

    var onStart: @MainActor () -> Void = {}
    let onSelection: PhotoPickerOnSelection

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        // Like Telegram-iOS's media picker (`MediaPickerScreen`): up to 100, sent in albums of 10.
        config.selectionLimit = 100
        config.selection = .ordered
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_: PHPickerViewController, context _: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onStart: onStart, onSelection: onSelection)
    }
}
