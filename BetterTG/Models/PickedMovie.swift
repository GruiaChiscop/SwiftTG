// PickedMovie.swift

import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// A video picked from the library, copied to a temporary file the caller removes.
struct PickedMovie: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let url = FileManager.default
                .temporaryDirectory
                .appending(path: "\(UUID().uuidString).\(received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: url)
            return PickedMovie(url: url)
        }
    }

    let url: URL
}
