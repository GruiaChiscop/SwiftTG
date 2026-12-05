// ChatScrollDiagnostics.swift

import Foundation

/// Records a chat-history scroll decision to `ChatScrollDiagnostics` (DEBUG builds only, a no-op
/// in Release) - callable unconditionally, same pattern as `voicePlaybackTrace`.
@MainActor func chatScrollTrace(_ message: @autoclosure () -> String) {
    #if DEBUG
    ChatScrollDiagnostics.shared.record(message())
    #endif
}

#if DEBUG
import UIKit

// MARK: - ChatScrollDiagnostics

/// A DEBUG-only, in-memory trace of chat-history scroll decisions and VoiceOver focus moves, so a
/// live "VoiceOver jumps around unpredictably" repro can be turned into an actual timeline instead
/// of another guess. Records nothing in Release builds.
///
/// Reachable in the app as You tab > Developer > Chat Scroll Log, which shows this trace and lets
/// it be copied to send along with a repro.
@MainActor final class ChatScrollDiagnostics {
    // MARK: Lifecycle

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(elementFocused(_:)),
            name: UIAccessibility.elementFocusedNotification,
            object: nil,
        )
    }

    // MARK: Internal

    static let shared = ChatScrollDiagnostics()

    private(set) var entries = [String]()

    /// Set while `ChatScrollLogView` is on screen: without this, reading or copying the log with
    /// VoiceOver generates its own `elementFocusedNotification`s (one per line of logged text),
    /// which both pollutes the trace and - worse - evicts the real repro from the capped buffer
    /// before anyone gets a chance to read it. Chat-scroll decisions still record normally;
    /// only the VoiceOver-focus listener is paused.
    var isObservingFocus = true

    var exportedText: String {
        entries.isEmpty ? "(empty)" : entries.joined(separator: "\n")
    }

    func record(_ message: String) {
        let voiceOver = UIAccessibility.isVoiceOverRunning ? "VO=on" : "VO=off"
        append("\(timestamp()) [\(voiceOver)] \(message)")
    }

    func clear() {
        entries.removeAll()
    }

    // MARK: Private

    /// Large enough to survive navigating several menus to reach the log screen without evicting
    /// the actual repro - this is an in-memory DEBUG-only string array, not a persistence concern.
    private static let maxEntries = 4000

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private func timestamp() -> String {
        Self.formatter.string(from: .now)
    }

    private func append(_ line: String) {
        entries.append(line)
        if entries.count > Self.maxEntries {
            entries.removeFirst(entries.count - Self.maxEntries)
        }
    }

    @objc private func elementFocused(_ notification: Notification) {
        guard isObservingFocus else { return }
        let element = notification.userInfo?[UIAccessibility.focusedElementUserInfoKey]
        guard let label = (element as? NSObject)?.accessibilityLabel else { return }
        // VoiceOver re-posts the same destination after an intermediate nil/transition notification;
        // skip immediate repeats so one real focus move costs one line, not two or three.
        guard label != lastFocusedLabel else { return }
        lastFocusedLabel = label
        let snippet = label.prefix(60)
        record("VoiceOver focused: \"\(snippet)\(label.count > 60 ? "…" : "")\"")
    }

    private var lastFocusedLabel: String?
}
#endif
