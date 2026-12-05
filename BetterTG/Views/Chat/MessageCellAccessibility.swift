// MessageCellAccessibility.swift

import SwiftUI
import TDLibKit
import UIKit

// MARK: - MessageAccessibilityAction

/// One VoiceOver custom action. Lists of these are kept in spoken order.
struct MessageAccessibilityAction: Identifiable {
    let name: String
    let handler: @MainActor () -> Void

    var id: String { name }
}

// MARK: - MessageAccessibilityModel

/// Everything VoiceOver reads and does for one message, built by `MessageView` and applied by
/// `ChatHistoryTableCell` to its own native elements - so re-rendering the hosted SwiftUI content
/// never replaces the element under the VoiceOver cursor.
struct MessageAccessibilityModel {
    struct Reactions {
        let label: String
        let activate: @MainActor () -> Void
    }

    /// Where the controls SwiftUI still renders itself (voice-note Speed and Seek, poll and
    /// checklist options, live-location Stop Sharing) sit in the message's reading order.
    enum HostedControls: Equatable {
        case none
        /// Poll and checklist options, live-location controls: read before the reactions.
        case beforeReactions
        /// Voice-note Playback Speed and Seek: read after the reactions, as before.
        case afterReactions
    }

    /// Decides what the closures can't: whether anything VoiceOver exposes has changed.
    struct Signature: Equatable {
        let identifier: String
        let label: String
        let value: String
        let traits: UInt64
        let hasActivation: Bool
        let actionNames: [String]
        let reactionsLabel: String?
        let hostedControls: HostedControls
    }

    let identifier: String
    let label: String
    let value: String
    let traits: UIAccessibilityTraits
    /// `nil` lets VoiceOver's synthesized tap reach the SwiftUI content underneath.
    let activate: (@MainActor () -> Void)?
    let actions: [MessageAccessibilityAction]
    let reactions: Reactions?
    var hostedControls: HostedControls = .none
    /// Told when VoiceOver focus enters or leaves the message element (voice notes freeze their
    /// elapsed time while it's being read).
    var onFocusChange: (@MainActor (Bool) -> Void)?

    var signature: Signature {
        Signature(
            identifier: identifier,
            label: label,
            value: value,
            traits: traits.rawValue,
            hasActivation: activate != nil,
            actionNames: actions.map(\.name),
            reactionsLabel: reactions?.label,
            hostedControls: hostedControls,
        )
    }
}

// MARK: - MessageAccessibilitySink

/// Handed to a cell-managed `MessageView` through the environment; forwards what it publishes
/// to the cell that owns the elements.
@MainActor final class MessageAccessibilitySink {
    static let coordinateSpace = "chatHistoryCell"

    var onModel: ((MessageAccessibilityModel) -> Void)?
    var onMessageFrame: ((CGRect) -> Void)?
    var onReactionsFrame: ((CGRect) -> Void)?
}

extension EnvironmentValues {
    @Entry var messageAccessibilitySink: MessageAccessibilitySink?
}

// MARK: - MessageAccessibilityElementView

/// A native, non-interactive view standing over a piece of the hosted SwiftUI content. Touches
/// pass through to SwiftUI; only VoiceOver sees it.
@MainActor final class MessageAccessibilityElementView: UIView {
    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        backgroundColor = .clear
    }

    @available(*, unavailable) required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Internal

    var activate: (@MainActor () -> Void)?
    var onFocusChange: (@MainActor (Bool) -> Void)?
    var onLayout: ((UIView) -> Void)?

    override func accessibilityElementDidBecomeFocused() {
        super.accessibilityElementDidBecomeFocused()
        onFocusChange?(true)
    }

    override func accessibilityElementDidLoseFocus() {
        super.accessibilityElementDidLoseFocus()
        onFocusChange?(false)
    }

    override func accessibilityActivate() -> Bool {
        guard let activate else { return false }
        activate()
        return true
    }

    /// UIKit gives views inside a table cell the cell's row position, and VoiceOver reads it
    /// ("35 of 47") whenever focus enters a row from an element without one, such as a day
    /// header. The SwiftUI elements these views replace never carried it.
    @objc func accessibilityRowRange() -> NSRange {
        NSRange(location: NSNotFound, length: 0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?(self)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onLayout?(self)
    }

    func reset() {
        accessibilityLabel = nil
        accessibilityValue = nil
        accessibilityIdentifier = nil
        accessibilityTraits = []
        accessibilityCustomActions = nil
        activate = nil
        onFocusChange = nil
    }
}
