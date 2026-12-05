// LocalizedTextSplit.swift

import Foundation

/// A localised format with one `%@` placeholder, split into the text before and after it - for
/// rows that style the placeholder differently from the surrounding sentence (a draft or caption).
/// Format with `LocalizedTextSplit.marker` as the placeholder's value, then render
/// `before`, the styled content, and `after`.
struct LocalizedTextSplit {
    // MARK: Lifecycle

    init(_ formatted: String) {
        let parts = formatted.components(separatedBy: Self.marker)
        before = parts.first ?? ""
        after = parts.count > 1 ? parts[1...].joined() : ""
    }

    // MARK: Internal

    /// Passed as the placeholder's value; never shown.
    static let marker = "\u{E000}"

    let before: String
    let after: String
}
