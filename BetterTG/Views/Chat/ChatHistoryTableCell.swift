// ChatHistoryTableCell.swift

import SwiftUI
import UIKit

// MARK: - ChatHistoryTableCell

@MainActor final class ChatHistoryTableCell: UITableViewCell {
    // MARK: Lifecycle

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none
        addSubview(messageElementView)
        addSubview(reactionsElementView)
        sink.onModel = { [weak self] in self?.apply($0) }
        sink.onMessageFrame = { [weak self] in
            self?.messageFrame = $0
            self?.setNeedsLayout()
        }
        sink.onReactionsFrame = { [weak self] in
            self?.reactionsFrame = $0
            self?.setNeedsLayout()
        }
    }

    @available(*, unavailable) required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Internal

    static let reuseIdentifier = "ChatHistoryTableCell"

    /// The element VoiceOver focus requests target while this cell owns the message's elements.
    let messageElementView = MessageAccessibilityElementView()
    private(set) var managedMessageId: Int64?

    func configure(rootView: some View, unreadCount: Int? = nil, managedMessageId: Int64? = nil) {
        if self.managedMessageId != managedMessageId {
            resetMessageAccessibility()
        }
        self.managedMessageId = managedMessageId
        isUnreadHeader = unreadCount != nil
        // The table cell owns the header and message elements. Rebuilding SwiftUI's hosted visual
        // content must not replace the element under the VoiceOver cursor.
        isAccessibilityElement = unreadCount != nil
        accessibilityLabel = unreadCount.map { String(localized: .chatUnreadMessages(String($0), messages: $0)) }
        accessibilityTraits = unreadCount == nil ? [] : .header
        updateAccessibilityElements()
        let sink = managedMessageId == nil ? nil : sink
        contentConfiguration = UIHostingConfiguration {
            rootView
                .environment(\.messageAccessibilitySink, sink)
                .coordinateSpace(.named(MessageAccessibilitySink.coordinateSpace))
        }
        .margins(.all, 0)
        .minSize(height: 1)
        .background(Color.clear)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let origin = contentView.frame.origin
        messageElementView.frame = (messageFrame ?? contentView.bounds).offsetBy(dx: origin.x, dy: origin.y)
        reactionsElementView.frame = (reactionsFrame ?? .zero).offsetBy(dx: origin.x, dy: origin.y)
    }

    // MARK: Private

    private let sink = MessageAccessibilitySink()
    private let reactionsElementView = MessageAccessibilityElementView()
    private var messageFrame: CGRect?
    private var reactionsFrame: CGRect?
    private var hasReactions = false
    private var hostedControls = MessageAccessibilityModel.HostedControls.none
    private var isUnreadHeader = false

    private func apply(_ model: MessageAccessibilityModel) {
        guard managedMessageId != nil else { return }
        messageElementView.accessibilityIdentifier = model.identifier
        messageElementView.accessibilityLabel = model.label
        messageElementView.accessibilityValue = model.value.isEmpty ? nil : model.value
        messageElementView.accessibilityTraits = model.traits
        messageElementView.activate = model.activate
        messageElementView.onFocusChange = model.onFocusChange
        messageElementView.accessibilityCustomActions = model.actions.map { action in
            UIAccessibilityCustomAction(name: action.name) { _ in
                action.handler()
                return true
            }
        }
        if let reactions = model.reactions {
            reactionsElementView.accessibilityLabel = reactions.label
            reactionsElementView.accessibilityTraits = .button
            reactionsElementView.activate = reactions.activate
        } else {
            reactionsElementView.reset()
        }
        if hasReactions != (model.reactions != nil) || hostedControls != model.hostedControls {
            hasReactions = model.reactions != nil
            hostedControls = model.hostedControls
            updateAccessibilityElements()
        }
    }

    private func updateAccessibilityElements() {
        // Cells VoiceOver reads through their SwiftUI content (day headers) would otherwise expose
        // these unlabelled views as an empty stop.
        messageElementView.isHidden = managedMessageId == nil
        reactionsElementView.isHidden = managedMessageId == nil || !hasReactions
        // A message's own SwiftUI content stays hidden unless it renders controls VoiceOver still
        // reaches there (Speed and Seek, poll options...); its message and reactions elements are
        // hidden on the SwiftUI side whenever the cell owns them.
        contentView.accessibilityElementsHidden = isUnreadHeader || (managedMessageId != nil && hostedControls == .none)
        guard managedMessageId != nil else {
            accessibilityElements = nil
            return
        }
        // Reactions are read after the message even when drawn on its left (outgoing), as before.
        var elements: [Any] = [messageElementView]
        if hostedControls == .beforeReactions {
            elements.append(contentView)
        }
        if hasReactions {
            elements.append(reactionsElementView)
        }
        if hostedControls == .afterReactions {
            elements.append(contentView)
        }
        accessibilityElements = elements
    }

    private func resetMessageAccessibility() {
        messageElementView.reset()
        reactionsElementView.reset()
        messageFrame = nil
        reactionsFrame = nil
        hasReactions = false
        hostedControls = .none
    }
}
