// ChatHistoryTableViewController.swift

import SwiftUI
import UIKit

// MARK: - ChatHistoryTableViewController

@MainActor final class ChatHistoryTableViewController: UIViewController, ChatHistoryNavigating {
    // MARK: Lifecycle

    init(navigator: ChatHistoryNavigator, focusController: VoiceOverFocusController = VoiceOverFocusController()) {
        self.navigator = navigator
        self.unreadFocusController = focusController
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Internal

    struct Configuration {
        let chatVM: ChatVM
        let messages: [CustomMessage]
        let unreadMessageId: Int64?
        let unreadCount: Int
        let currentUnreadCount: Int
        let unreadHeaderVoiceOverFocusRequest: Int
        let shouldShowProfileImage: Bool
        let isPreview: Bool
        let canLoadOlderMessages: Bool
        /// The loaded window stops short of the chat's newest message.
        let hasNewerMessages: Bool
        let canMarkMessagesRead: Bool
        let messageAccessibilityFocused: AccessibilityFocusState<Int64?>.Binding
        let dynamicTypeSize: DynamicTypeSize
        let bubbleCornerRadius: CGFloat
        let colorScheme: ColorScheme
        let layoutDirection: LayoutDirection
        let reduceMotion: Bool
        let onBackgroundTap: () -> Void
        let onScrollButtonFocused: () -> Void
    }

    // Not `private`: exposed at internal (module) visibility so `@testable import` tests can read
    // the real scroll geometry (`tableView.contentOffset`, `dataSource.indexPath(for:)`) instead of
    // inferring it indirectly. No behavior change - still invisible outside this module.
    var tableView: ChatHistoryUITableView!
    var dataSource: UITableViewDiffableDataSource<Int, ChatHistoryItem.ID>!

    override func loadView() {
        let containerView = UIView()
        containerView.backgroundColor = .clear

        tableView = ChatHistoryUITableView(frame: .zero, style: .plain)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 100
        tableView.alwaysBounceVertical = true
        tableView.showsVerticalScrollIndicator = false
        tableView.keyboardDismissMode = .interactive
        tableView.contentInsetAdjustmentBehavior = .never
        tableView.allowsSelection = false
        tableView.delegate = self
        tableView.onContentSizeChange = { [weak self] in
            self?.contentSizeDidChange()
        }
        tableView.register(ChatHistoryTableCell.self, forCellReuseIdentifier: ChatHistoryTableCell.reuseIdentifier)

        let backgroundTap = UITapGestureRecognizer(target: self, action: #selector(didTapTableView))
        backgroundTap.cancelsTouchesInView = false
        backgroundTap.require(toFail: tableView.panGestureRecognizer)
        tableView.addGestureRecognizer(backgroundTap)

        dataSource = UITableViewDiffableDataSource<Int, ChatHistoryItem.ID>(tableView: tableView) {
            [weak self] tableView, indexPath, id in
            guard let self,
                  let configuration,
                  let item = itemsById[id],
                  let cell = tableView.dequeueReusableCell(
                      withIdentifier: ChatHistoryTableCell.reuseIdentifier,
                      for: indexPath,
                  ) as? ChatHistoryTableCell
            else { return UITableViewCell() }
            let unreadCount: Int? =
                if case .unread(let count, _) = item.kind {
                    count
                } else {
                    nil
                }
            let managedMessageId: Int64? =
                if case .message(let message, _, _) = item.kind, MessageAccessibilityModel.isCellManaged(message) {
                    message.id
                } else {
                    nil
                }
            cell.configure(
                rootView: rootView(for: item, configuration: configuration),
                unreadCount: unreadCount,
                managedMessageId: managedMessageId,
            )
            return cell
        }

        scrollToBottomButton.translatesAutoresizingMaskIntoConstraints = false
        scrollToBottomButton.addTarget(self, action: #selector(didTapScrollToBottom), for: .touchUpInside)
        scrollToBottomButton.onAccessibilityFocus = { [weak self] in
            self?.configuration?.onScrollButtonFocused()
        }

        containerView.addSubview(tableView)
        containerView.addSubview(scrollToBottomButton)
        NSLayoutConstraint.activate([
            tableView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            tableView.topAnchor.constraint(equalTo: containerView.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            scrollToBottomButton.widthAnchor.constraint(equalToConstant: 48),
            scrollToBottomButton.heightAnchor.constraint(equalToConstant: 48),
            scrollToBottomButton.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -8),
            scrollToBottomButton.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -8),
        ])

        view = containerView
        navigator.attach(self)

        #if DEBUG
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(debugLogVisibleRowHeights(_:)),
            name: UIAccessibility.elementFocusedNotification,
            object: nil,
        )
        #endif
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
        navigator.flushPendingRequest()
        focusInitialUnreadHeaderIfNeeded()
        focusPendingMessageIfNeeded()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        hasAppeared = false
        navigator.cancelInitialPositioning()
        unreadFocusController.cancel()
        pendingUnreadFocusView = nil
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        defer {
            navigator.flushPendingRequest()
            focusInitialUnreadHeaderIfNeeded()
            focusPendingMessageIfNeeded()
        }
        let newSize = tableView.bounds.size
        guard newSize != lastBoundsSize else { return }
        let visibleAnchor = captureVisibleAnchor()
        let shouldKeepBottom = lastBoundsSize != .zero && lastIsAtBottom && allowsAutomaticBottomScroll
        let widthChanged = lastBoundsSize != .zero && abs(newSize.width - lastBoundsSize.width) > 0.5
        chatScrollTrace(
            "viewDidLayoutSubviews \(lastBoundsSize) -> \(newSize) " +
                "shouldKeepBottom=\(shouldKeepBottom) widthChanged=\(widthChanged)",
        )
        lastBoundsSize = newSize
        viewport.height = newSize.height
        measureItems()
        tableView.layoutIfNeeded()
        updateTopContentInset()
        tableView.layoutIfNeeded()
        if shouldKeepBottom {
            _ = scrollToBottom(animated: false)
        } else if widthChanged {
            restoreVisibleAnchor(visibleAnchor)
        }
        navigator.flushPendingRequest()
        updateScrollState()
        reportVisibleMessages()
    }

    func update(_ configuration: Configuration) {
        loadViewIfNeeded()
        let oldConfiguration = self.configuration
        let oldItems = items
        let oldItemsById = itemsById
        let canLoadOlderMessagesBecameEnabled = oldConfiguration?.canLoadOlderMessages != true
            && configuration.canLoadOlderMessages
        let wasAtBottom = !items.isEmpty && lastIsAtBottom
        let visibleAnchor = captureVisibleAnchor()
        let newItems = ChatHistoryItem.makeItems(
            messages: configuration.messages,
            unreadMessageId: configuration.unreadMessageId,
            unreadCount: configuration.unreadCount,
            unreadHeaderVoiceOverFocusRequest: configuration.unreadHeaderVoiceOverFocusRequest,
        )
        let environmentChanged = oldConfiguration.map(environmentSignature) != environmentSignature(configuration)
        let contentChanged = oldItemsById.count != newItems.count
            || zip(oldItems, newItems).contains { oldItem, newItem in
                oldItem.id != newItem.id || oldItem.contentSignature != newItem.contentSignature
            }

        self.configuration = configuration
        if oldConfiguration?.chatVM !== configuration.chatVM {
            reportedMessageIds.removeAll()
        }
        if configuration.unreadHeaderVoiceOverFocusRequest == 0 {
            unreadFocusController.cancel()
            pendingUnreadFocusView = nil
        }
        scrollToBottomButton.update(unreadCount: configuration.currentUnreadCount)
        scrollToBottomButton.setVisible(
            configuration.chatVM.showScrollToBottomButton,
            animated: oldConfiguration != nil && !configuration.reduceMotion,
        )
        items = newItems
        itemsById = Dictionary(uniqueKeysWithValues: newItems.map { ($0.id, $0) })
        measureItems()

        guard contentChanged || environmentChanged else {
            navigator.flushPendingRequest()
            if canLoadOlderMessagesBecameEnabled {
                lastIsNearTop = false
                lastIsNearBottom = false
                updateScrollState()
            }
            reportVisibleMessages()
            focusInitialUnreadHeaderIfNeeded()
            focusPendingMessageIfNeeded()
            return
        }

        // A configuration-only update must not invalidate an outstanding snapshot completion.
        updateGeneration += 1
        let generation = updateGeneration
        isApplyingSnapshot = true

        var snapshot = NSDiffableDataSourceSnapshot<Int, ChatHistoryItem.ID>()
        snapshot.appendSections([0])
        snapshot.appendItems(newItems.map(\.id))

        let existingIds = Set(dataSource.snapshot().itemIdentifiers)
        let newIds = Set(newItems.map(\.id))
        var changedIds = Set(newIds.intersection(existingIds).filter { id in
            oldItemsById[id]?.contentSignature != itemsById[id]?.contentSignature
        })
        if environmentChanged {
            changedIds = newIds.intersection(existingIds)
        }
        let validChangedIds = Array(changedIds.filter { existingIds.contains($0) && newIds.contains($0) })
        if !validChangedIds.isEmpty {
            snapshot.reconfigureItems(validChangedIds)
        }

        chatScrollTrace(
            "update: \(oldItems.count) -> \(newItems.count) items, wasAtBottom=\(wasAtBottom) " +
                "environmentChanged=\(environmentChanged)",
        )
        dataSource.apply(snapshot, animatingDifferences: false) { [weak self] in
            guard let self, generation == updateGeneration else { return }
            isApplyingSnapshot = false
            tableView.layoutIfNeeded()
            updateTopContentInset()
            tableView.layoutIfNeeded()
            if wasAtBottom && allowsAutomaticBottomScroll {
                chatScrollTrace("update completion: scrollToBottom (wasAtBottom)")
                _ = scrollToBottom(animated: false)
            } else if environmentChanged
                || itemsBeforeAnchorChanged(visibleAnchor, oldItems: oldItems, newItems: newItems)
            {
                chatScrollTrace("update completion: restoreVisibleAnchor")
                restoreVisibleAnchor(visibleAnchor)
            }
            navigator.flushPendingRequest()
            if canLoadOlderMessagesBecameEnabled {
                lastIsNearTop = false
                lastIsNearBottom = false
            }
            // A newer page appended below may still leave the reader near the bottom.
            if oldItems.last?.id != newItems.last?.id {
                lastIsNearBottom = false
            }
            updateScrollState()
            reportVisibleMessages()
            focusInitialUnreadHeaderIfNeeded()
            focusPendingMessageIfNeeded()
        }
    }

    func perform(_ request: ChatHistoryNavigator.Request) -> Bool {
        loadViewIfNeeded()
        guard !isApplyingSnapshot, !tableView.bounds.isEmpty else { return false }
        tableView.layoutIfNeeded()
        switch request {
        case .bottom(let animated):
            return scrollToBottom(animated: animated && configuration?.reduceMotion != true)
        case .message(let messageId, let anchor, let animated):
            return scroll(
                to: .message(messageId),
                anchor: anchor,
                animated: animated && configuration?.reduceMotion != true,
            )
        case .unread(let messageId):
            guard scroll(to: .unread(messageId), anchor: .top, animated: false) else { return false }
            // UITableView first scrolls against estimated heights; layout materializes the row.
            tableView.layoutIfNeeded()
            return scroll(to: .unread(messageId), anchor: .top, animated: false)
        }
    }

    /// Initial presentation has a stricter completion contract than ordinary scroll commands:
    /// the screen has appeared, the snapshot is applied, and the target row is actually visible.
    func performInitial(_ request: ChatHistoryNavigator.Request) -> Bool {
        loadViewIfNeeded()
        guard hasAppeared, view.window != nil, !isApplyingSnapshot, !tableView.bounds.isEmpty else { return false }
        if case .bottom = request, items.isEmpty {
            return configuration != nil
        }
        guard perform(request) else { return false }
        tableView.layoutIfNeeded()
        // Resolve estimated heights before acknowledging the destination.
        guard perform(request) else { return false }
        tableView.layoutIfNeeded()
        let targetID: ChatHistoryItem.ID? =
            switch request {
            case .bottom: items.last?.id
            case .message(let id, _, _): .message(id)
            case .unread(let id): .unread(id)
            }
        guard let targetID, let indexPath = dataSource.indexPath(for: targetID),
              let cell = tableView.cellForRow(at: indexPath)
        else { return false }
        return VoiceOverFocusController.isVisible(cell)
    }

    func focusMessageForAccessibility(_ messageId: Int64) {
        messageFocusController.cancel()
        pendingMessageFocusView = nil
        pendingMessageFocusId = messageId
        focusPendingMessageIfNeeded()
    }

    func navigatorDidDismantle() {
        unreadFocusController.cancel()
        messageFocusController.cancel()
        pendingMessageFocusId = nil
        navigator.detach(self)
        // Drop the strong ChatVM/message references immediately rather than waiting on however
        // long UIKit takes to actually deallocate this controller after SwiftUI dismantles it -
        // configuration's chatVM keeps live Combine subscriptions (message updates, presence,
        // etc.) that would otherwise keep doing real work for a chat no longer on screen.
        configuration = nil
        items = []
        itemsById = [:]
        layoutStore = MessageLayoutStore()
        measurementGeneration += 1
        fallbackEstimatedHeight = nil
    }

    // MARK: Private

    private struct EnvironmentSignature: Equatable {
        let dynamicTypeSize: DynamicTypeSize
        let bubbleCornerRadius: CGFloat
        let colorScheme: ColorScheme
        let layoutDirection: LayoutDirection
        let shouldShowProfileImage: Bool
        let isPreview: Bool
    }

    private struct VisibleAnchor {
        let id: ChatHistoryItem.ID
        let offsetFromViewportTop: CGFloat
    }

    /// ~40ms of link-preview rows on device; enough to cover a few screens around the anchor.
    private static let immediateMeasurementCount = 60
    private static let measurementChunkSize = 20

    private let unreadFocusController: VoiceOverFocusController
    private let messageFocusController = VoiceOverFocusController()
    private var pendingMessageFocusId: Int64?
    private weak var pendingMessageFocusView: UIView?
    private var hasAppeared = false
    private var deliveredUnreadFocusRequest = 0
    private var pendingUnreadFocusRequest = 0
    private weak var pendingUnreadFocusView: UIView?
    private let navigator: ChatHistoryNavigator
    private let viewport = ChatHistoryViewport()
    private let scrollToBottomButton = ChatScrollToBottomButton(type: .custom)
    private var configuration: Configuration?
    private var items = [ChatHistoryItem]()
    private var itemsById = [ChatHistoryItem.ID: ChatHistoryItem]()
    private var lastBoundsSize = CGSize.zero
    private var lastIsAtBottom = true
    private var lastIsNearTop = false
    private var lastIsNearBottom = false
    private var updateGeneration = 0
    private var isApplyingSnapshot = false
    private var reportedMessageIds = Set<Int64>()
    private var programmaticScrollInProgress = false
    private var layoutStore = MessageLayoutStore()
    private var measurementGeneration = 0
    private var fallbackEstimatedHeight: CGFloat?

    private var minimumContentOffsetY: CGFloat {
        -tableView.adjustedContentInset.top
    }

    private var maximumContentOffsetY: CGFloat {
        max(
            minimumContentOffsetY,
            tableView.contentSize.height - tableView.bounds.height + tableView.adjustedContentInset.bottom,
        )
    }

    /// VoiceOver navigation need not set the scroll view's dragging/decelerating flags. Let it
    /// own scrolling during reading; explicit initial positioning and navigation still work.
    private var allowsAutomaticBottomScroll: Bool {
        !UIAccessibility.isVoiceOverRunning && !navigator.hasPendingInitialPosition
            && configuration?.hasNewerMessages != true
    }

    private func rootView(for item: ChatHistoryItem, configuration: Configuration) -> some View {
        ChatHistoryRowView(
            item: item,
            shouldShowProfileImage: configuration.shouldShowProfileImage,
            messageAccessibilityFocused: configuration.messageAccessibilityFocused,
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 2.5)
        .environment(configuration.chatVM)
        .environment(viewport)
        .environment(\.isPreview, configuration.isPreview)
        .environment(\.telegramBubbleCornerRadius, configuration.bubbleCornerRadius)
        .environment(\.colorScheme, configuration.colorScheme)
        .environment(\.layoutDirection, configuration.layoutDirection)
        .dynamicTypeSize(configuration.dynamicTypeSize)
        .tint(Color(uiColor: tableView.tintColor))
    }

    #if DEBUG
    /// Companion to `ChatScrollDiagnostics`'s own focus-notification listener: logs the real,
    /// measured height of every currently-visible row alongside each VoiceOver focus change.
    @objc private func debugLogVisibleRowHeights(_: Notification) {
        guard let indexPaths = tableView.indexPathsForVisibleRows, !indexPaths.isEmpty else { return }
        let heights = indexPaths.compactMap { indexPath -> String? in
            guard let id = dataSource.itemIdentifier(for: indexPath) else { return nil }
            let height = tableView.rectForRow(at: indexPath).height
            return "\(id): \(Int(height))pt"
        }
        chatScrollTrace(
            "viewport=\(Int(tableView.bounds.height))pt offset=\(Int(tableView.contentOffset.y)) " +
                "visible row heights: \(heights.joined(separator: ", "))",
        )
        debugLogMessageLayoutMeasurerDeltas(indexPaths)
    }

    /// Only logged for a row the measurer misses by 8pt or more: the facts about its content that
    /// the breakdown alone can't show - which content case it is, which text entities it uses
    /// (quotes, code blocks and custom emoji all render differently from plain body text), and
    /// the text's size - so the cause of a mismatch can be found from the log alone.
    private func debugMessageLayoutDetails(_ message: CustomMessage) -> String {
        let content = Mirror(reflecting: message.message.content).children.first?.label
            ?? String(describing: message.message.content)
        let text = message.formattedText?.text ?? ""
        let entityTypes = Set((message.formattedText?.entities ?? []).map { entity in
            Mirror(reflecting: entity.type).children.first?.label ?? String(describing: entity.type)
        }).sorted()
        let reactionCount = message.message.interactionInfo?.reactions?.reactions.count ?? 0
        return "{content=\(content) chars=\(text.count) newlines=\(text.filter(\.isNewline).count) " +
            "entities=\(entityTypes.joined(separator: "|")) translated=\(message.showsTranslation) " +
            "reactions=\(reactionCount) outgoing=\(message.message.isOutgoing)}"
    }

    /// Phase A verification hook for the precomputed-height rewrite (see
    /// `stateful-floating-scroll.md`): for every currently-visible message row, computes what
    /// `MessageLayoutMeasurer` would predict and logs its delta against the real, self-sized
    /// height this (still self-sizing) table actually produced. A consistently small delta here
    /// is the evidence the measurer is ready to drive real layout in Phase B - this hook does not
    /// change any rendering, it only observes.
    private func debugLogMessageLayoutMeasurerDeltas(_ indexPaths: [IndexPath]) {
        let contentWidth = Utils.maxMessageContentWidth
        let viewportHeight = tableView.bounds.height
        guard let configuration else { return }
        let context = layoutContext(configuration)
        let deltas = indexPaths.compactMap { indexPath -> String? in
            guard let id = dataSource.itemIdentifier(for: indexPath),
                  case .message(let message, let previous, let next) = itemsById[id]?.kind
            else { return nil }
            let actualHeight = tableView.rectForRow(at: indexPath).height
            let measured = MessageLayoutMeasurer.measure(
                message,
                previous: previous,
                next: next,
                contentWidth: contentWidth,
                viewportHeight: viewportHeight,
                context: context,
            )
            let delta = measured.height - actualHeight
            let breakdown = measured.components.map { "\($0.name)=\(Int($0.height.rounded()))" }.joined(separator: " ")
            let details = abs(delta) >= 8 ? " " + debugMessageLayoutDetails(message) : ""
            return "\(id): measured=\(Int(measured.height))pt actual=\(Int(actualHeight))pt " +
                "delta=\(Int(delta))pt [\(breakdown)]\(details)"
        }
        guard !deltas.isEmpty else { return }
        chatScrollTrace("MessageLayoutMeasurer deltas: \(deltas.joined(separator: ", "))")
    }
    #endif

    private func layoutContext(_ configuration: Configuration) -> MessageLayoutContext {
        let chatVM = configuration.chatVM
        return MessageLayoutContext(
            showsMessageSender: chatVM.customChat.showsMessageSender,
            isChannel: chatVM.customChat.kind == .channel,
            lastReadOutboxMessageId: chatVM.customChat.lastReadOutboxMessageId,
            dateFormatter: chatVM.dateFormatter,
        )
    }

    /// Fills `layoutStore` so `estimatedHeightForRowAt` is a lookup. Self-sizing still decides
    /// the final height; this only replaces the flat 100pt guess that made the content size grow
    /// by hundreds of points on every newly displayed row, and let an in-place reconfigure shift
    /// the offset when rows above fell back to that guess. The store keeps a measurement until
    /// the message instance or the environment changes, so only new or changed rows are measured.
    ///
    /// Measuring a whole history up front blocked chat opening for ~0.7s (500 link-preview rows,
    /// measured twice as the viewport settled), so only the rows around the reading position are
    /// measured now; the rest follow in small chunks on later run loop turns, nearest first, and
    /// estimate from the chat's average measured height until then.
    private func measureItems() {
        layoutStore.reconcile(currentIds: Set(itemsById.keys))
        let anchorIndex = measurementAnchorIndex()
        let order = items.indices.sorted { abs($0 - anchorIndex) < abs($1 - anchorIndex) }
        let immediateCount = min(order.count, Self.immediateMeasurementCount)
        #if DEBUG
        let start = ContinuousClock.now
        let measuredCount = measure(order[..<immediateCount])
        if measuredCount > 0 {
            chatScrollTrace("measureItems: measured \(measuredCount) rows in \(ContinuousClock.now - start)")
        }
        #else
        _ = measure(order[..<immediateCount])
        #endif
        updateFallbackEstimatedHeight()
        measurementGeneration += 1
        scheduleMeasurement(Array(order[immediateCount...]), generation: measurementGeneration)
    }

    /// The first visible row, else the unread header the chat opens at, else the bottom.
    private func measurementAnchorIndex() -> Int {
        if let indexPath = tableView.indexPathsForVisibleRows?.min(),
           let id = dataSource.itemIdentifier(for: indexPath),
           let index = items.firstIndex(where: { $0.id == id })
        {
            return index
        }
        if let unreadMessageId = configuration?.unreadMessageId,
           let index = items.firstIndex(where: { $0.id == .unread(unreadMessageId) })
        {
            return index
        }
        return max(0, items.count - 1)
    }

    /// Default run loop mode only, so chunks pause while a finger is dragging the list.
    private func scheduleMeasurement(_ remaining: [Int], generation: Int) {
        guard !remaining.isEmpty else { return }
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, generation == self.measurementGeneration else { return }
                let chunk = remaining.prefix(Self.measurementChunkSize)
                _ = self.measure(chunk)
                let rest = Array(remaining.dropFirst(chunk.count))
                if rest.isEmpty {
                    self.updateFallbackEstimatedHeight()
                } else {
                    self.scheduleMeasurement(rest, generation: generation)
                }
            }
        }
    }

    /// Returns how many rows actually needed measuring (the rest were already cached).
    private func measure(_ indices: some Collection<Int>) -> Int {
        guard let configuration else { return 0 }
        let environment = MessageLayoutStore.EnvironmentSignature(
            contentWidth: Utils.maxMessageContentWidth,
            viewportHeight: tableView.bounds.height,
            dynamicTypeSize: DynamicTypeSize.allCases.firstIndex(of: configuration.dynamicTypeSize) ?? 0,
            bubbleCornerRadius: configuration.bubbleCornerRadius,
        )
        let context = layoutContext(configuration)
        var measuredCount = 0
        for index in indices where items.indices.contains(index) {
            let item = items[index]
            guard case .message(let message, let previous, let next) = item.kind else { continue }
            _ = layoutStore.measurement(for: item.id, identity: ObjectIdentifier(message), environment: environment) {
                measuredCount += 1
                return MessageLayoutMeasurer.measure(
                    message,
                    previous: previous,
                    next: next,
                    contentWidth: environment.contentWidth,
                    viewportHeight: environment.viewportHeight,
                    context: context,
                )
            }
        }
        return measuredCount
    }

    private func updateFallbackEstimatedHeight() {
        let heights = items.compactMap { $0.messageId == nil ? nil : layoutStore.height(for: $0.id) }
        fallbackEstimatedHeight = heights.isEmpty ? nil : heights.reduce(0, +) / CGFloat(heights.count)
    }

    private func environmentSignature(_ configuration: Configuration) -> EnvironmentSignature {
        EnvironmentSignature(
            dynamicTypeSize: configuration.dynamicTypeSize,
            bubbleCornerRadius: configuration.bubbleCornerRadius,
            colorScheme: configuration.colorScheme,
            layoutDirection: configuration.layoutDirection,
            shouldShowProfileImage: configuration.shouldShowProfileImage,
            isPreview: configuration.isPreview,
        )
    }

    /// Prefers the first visible *message*: a day header's id comes from its day's first loaded
    /// message, so loading older messages of that same day renames it, and an anchor on it was
    /// lost - leaving the table at the very top of the new page, where paging never re-triggered.
    private func captureVisibleAnchor() -> VisibleAnchor? {
        guard let visible = tableView.indexPathsForVisibleRows?.sorted(), !visible.isEmpty else { return nil }
        let messagePath = visible.first { indexPath in
            if case .message = dataSource.itemIdentifier(for: indexPath) { true } else { false }
        }
        guard let indexPath = messagePath ?? visible.first,
              let id = dataSource.itemIdentifier(for: indexPath)
        else { return nil }
        let rowFrame = tableView.rectForRow(at: indexPath)
        return VisibleAnchor(id: id, offsetFromViewportTop: rowFrame.minY - tableView.contentOffset.y)
    }

    private func restoreVisibleAnchor(_ anchor: VisibleAnchor?) {
        guard let anchor,
              let indexPath = dataSource.indexPath(for: anchor.id)
        else { return }
        tableView.layoutIfNeeded()
        let targetY = tableView.rectForRow(at: indexPath).minY - anchor.offsetFromViewportTop
        let clampedY = min(maximumContentOffsetY, max(minimumContentOffsetY, targetY))
        chatScrollTrace("restoreVisibleAnchor \(anchor.id) offset \(tableView.contentOffset.y) -> \(clampedY)")
        tableView.setContentOffset(CGPoint(x: tableView.contentOffset.x, y: clampedY), animated: false)
    }

    private func itemsBeforeAnchorChanged(
        _ anchor: VisibleAnchor?,
        oldItems: [ChatHistoryItem],
        newItems: [ChatHistoryItem],
    ) -> Bool {
        guard let anchor else { return false }
        if ChatHistoryTableMetrics.itemsBeforeAnchorChanged(
            anchor.id,
            oldIDs: oldItems.map(\.id),
            newIDs: newItems.map(\.id),
        ) {
            return true
        }
        guard let oldIndex = oldItems.firstIndex(where: { $0.id == anchor.id }),
              let newIndex = newItems.firstIndex(where: { $0.id == anchor.id })
        else { return false }

        return zip(oldItems[..<oldIndex], newItems[..<newIndex]).contains { oldItem, newItem in
            oldItem.contentSignature != newItem.contentSignature
        }
    }

    private func updateTopContentInset() {
        let desiredTopInset = ChatHistoryTableMetrics.topContentInset(
            contentHeight: tableView.contentSize.height,
            viewportHeight: tableView.bounds.height,
        )
        guard abs(tableView.contentInset.top - desiredTopInset) > 0.5 else { return }
        tableView.contentInset.top = desiredTopInset
    }

    private func contentSizeDidChange() {
        defer {
            navigator.flushPendingRequest()
            focusInitialUnreadHeaderIfNeeded()
            focusPendingMessageIfNeeded()
        }
        let shouldKeepBottom = lastIsAtBottom && allowsAutomaticBottomScroll
            && !tableView.isDragging && !tableView.isDecelerating
        chatScrollTrace("contentSizeDidChange -> \(tableView.contentSize) shouldKeepBottom=\(shouldKeepBottom)")
        updateTopContentInset()
        tableView.layoutIfNeeded()
        if shouldKeepBottom {
            _ = scrollToBottom(animated: false)
        } else {
            updateScrollState()
        }
        reportVisibleMessages()
    }

    private func scrollToBottom(animated: Bool) -> Bool {
        guard let id = items.last?.id,
              let indexPath = dataSource.indexPath(for: id)
        else { return false }
        guard abs(maximumContentOffsetY - tableView.contentOffset.y) > 0.5 else {
            programmaticScrollInProgress = false
            updateScrollState()
            return true
        }
        chatScrollTrace(
            "scrollToBottom(animated: \(animated)) offset \(tableView.contentOffset.y) -> \(maximumContentOffsetY)",
        )
        programmaticScrollInProgress = true
        tableView.scrollToRow(at: indexPath, at: .bottom, animated: animated)
        if !animated {
            programmaticScrollInProgress = false
            updateScrollState()
        }
        return true
    }

    private func scroll(to id: ChatHistoryItem.ID, anchor: ChatHistoryNavigator.Anchor, animated: Bool) -> Bool {
        guard let indexPath = dataSource.indexPath(for: id) else { return false }
        let position: UITableView.ScrollPosition =
            switch anchor {
            case .top: .top
            case .center: .middle
            case .bottom: .bottom
            }
        programmaticScrollInProgress = true
        tableView.scrollToRow(at: indexPath, at: position, animated: animated)
        if !animated {
            programmaticScrollInProgress = false
            updateScrollState()
        }
        return true
    }

    /// Delivers a pending message focus request once its row exists. A row that isn't
    /// cell-managed drops the request: SwiftUI's focus binding handles that message.
    private func focusPendingMessageIfNeeded() {
        guard let messageId = pendingMessageFocusId,
              let indexPath = dataSource.indexPath(for: .message(messageId)),
              let cell = tableView.cellForRow(at: indexPath) as? ChatHistoryTableCell
        else { return }
        guard cell.managedMessageId == messageId else {
            pendingMessageFocusId = nil
            return
        }
        let element = cell.messageElementView
        guard pendingMessageFocusView !== element else {
            messageFocusController.viewDidLayout(element)
            return
        }
        pendingMessageFocusView = element
        messageFocusController.requestFocus(on: element, canDeliver: { [weak cell] in
            cell?.managedMessageId == messageId
        }, onDelivery: { [weak self] in
            self?.pendingMessageFocusId = nil
            self?.pendingMessageFocusView = nil
        })
    }

    private func focusInitialUnreadHeaderIfNeeded() {
        guard hasAppeared, !isApplyingSnapshot, !navigator.hasPendingRequest,
              let configuration, !configuration.isPreview,
              configuration.unreadHeaderVoiceOverFocusRequest != 0,
              configuration.unreadHeaderVoiceOverFocusRequest != deliveredUnreadFocusRequest,
              let messageId = configuration.unreadMessageId,
              let indexPath = dataSource.indexPath(for: .unread(messageId)),
              let cell = tableView.cellForRow(at: indexPath),
              VoiceOverFocusController.isVisible(cell)
        else { return }
        let request = configuration.unreadHeaderVoiceOverFocusRequest
        if pendingUnreadFocusView !== cell || pendingUnreadFocusRequest != request {
            pendingUnreadFocusView = cell
            pendingUnreadFocusRequest = request
            unreadFocusController.requestFocus(on: cell, canDeliver: { [weak self, weak cell] in
                guard let self, let cell, hasAppeared, !isApplyingSnapshot,
                      !navigator.hasPendingRequest,
                      self.configuration?.unreadHeaderVoiceOverFocusRequest == request,
                      let path = dataSource.indexPath(for: .unread(messageId))
                else { return false }
                return tableView.cellForRow(at: path) === cell
            }, onDelivery: { [weak self] in
                self?.deliveredUnreadFocusRequest = request
                self?.pendingUnreadFocusView = nil
            })
        } else {
            unreadFocusController.viewDidLayout(cell)
        }
    }

    private func reportVisibleMessages() {
        guard !isApplyingSnapshot, !navigator.hasPendingRequest, !tableView.bounds.isEmpty else { return }
        if configuration?.isPreview == false, configuration?.canMarkMessagesRead == true {
            configuration?.chatVM.markInitialMessagesRead()
        }
        tableView.indexPathsForVisibleRows?.forEach(reportMessage(at:))
    }

    private func reportMessage(at indexPath: IndexPath) {
        guard configuration?.isPreview == false,
              configuration?.canMarkMessagesRead == true,
              !isApplyingSnapshot,
              !navigator.hasPendingRequest,
              let id = dataSource.itemIdentifier(for: indexPath),
              let messageId = itemsById[id]?.messageId,
              tableView.rectForRow(at: indexPath).intersects(tableView.bounds),
              reportedMessageIds.insert(messageId).inserted
        else { return }
        chatScrollTrace("mark visible message read: \(messageId)")
        configuration?.chatVM.viewMessage(id: messageId)
    }

    @objc private func didTapTableView() {
        configuration?.onBackgroundTap()
    }

    @objc private func didTapScrollToBottom() {
        if let configuration, configuration.hasNewerMessages {
            configuration.chatVM.jumpToLatestMessages()
        } else {
            let voiceOver = UIAccessibility.isVoiceOverRunning
            // Under VoiceOver the row must exist right away for the focus request below.
            navigator.scrollToBottom(animated: !voiceOver)
            // The button hides once the table is at the bottom; without an explicit target
            // VoiceOver fell back to the table's first row and scrolled to the top. One request,
            // no retry: if it doesn't land, it doesn't.
            if voiceOver, let messageId = items.last(where: { $0.messageId != nil })?.messageId {
                focusMessageForAccessibility(messageId)
            }
        }
    }

    private func updateScrollState() {
        let state = ChatHistoryTableMetrics.scrollState(
            contentHeight: tableView.contentSize.height,
            viewportHeight: tableView.bounds.height,
            topInset: tableView.adjustedContentInset.top,
            bottomInset: tableView.adjustedContentInset.bottom,
            contentOffsetY: tableView.contentOffset.y,
        )
        // The table's last row isn't the chat's last message while newer history is unloaded.
        let hasNewerMessages = configuration?.hasNewerMessages == true
        let isAtBottom = state.isAtBottom && !hasNewerMessages
        let shouldShowBottomButton = state.shouldShowBottomButton || (hasNewerMessages && !items.isEmpty)
        scrollToBottomButton.setVisible(
            shouldShowBottomButton,
            animated: configuration?.reduceMotion != true,
        )
        if isAtBottom != lastIsAtBottom
            || shouldShowBottomButton != configuration?.chatVM.showScrollToBottomButton
        {
            chatScrollTrace(
                "updateScrollState: isAtBottom \(lastIsAtBottom) -> \(isAtBottom), " +
                    "showButton -> \(shouldShowBottomButton), offset=\(tableView.contentOffset.y) " +
                    "programmaticScroll=\(programmaticScrollInProgress)",
            )
            lastIsAtBottom = isAtBottom
            configuration?.chatVM.updateBottomVisibility(
                isLastMessageVisible: isAtBottom,
                shouldShowButton: shouldShowBottomButton,
            )
        }

        let isNearBottom = tableView.contentOffset.y >= maximumContentOffsetY - 250
        if !lastIsNearBottom,
           isNearBottom,
           hasNewerMessages,
           !programmaticScrollInProgress,
           configuration?.canLoadOlderMessages == true,
           configuration?.isPreview == false
        {
            chatScrollTrace("updateScrollState: triggering loadNewerMessages (isNearBottom)")
            configuration?.chatVM.loadNewerMessages()
        }
        lastIsNearBottom = isNearBottom

        let isNearTop = tableView.contentSize.height > tableView.bounds.height
            && tableView.contentOffset.y <= minimumContentOffsetY + 250
        if !lastIsNearTop,
           isNearTop,
           !programmaticScrollInProgress,
           configuration?.canLoadOlderMessages == true,
           configuration?.isPreview == false
        {
            chatScrollTrace("updateScrollState: triggering loadMessages (isNearTop)")
            configuration?.chatVM.loadMessages()
        }
        lastIsNearTop = isNearTop
    }
}

// MARK: UITableViewDelegate

extension ChatHistoryTableViewController: UITableViewDelegate {
    func scrollViewWillBeginDragging(_: UIScrollView) {
        programmaticScrollInProgress = false
    }

    func scrollViewDidScroll(_: UIScrollView) {
        updateScrollState()
        reportVisibleMessages()
    }

    func scrollViewDidEndScrollingAnimation(_: UIScrollView) {
        programmaticScrollInProgress = false
        updateScrollState()
        reportVisibleMessages()
    }

    func scrollViewDidEndDecelerating(_: UIScrollView) {
        updateScrollState()
        reportVisibleMessages()
    }

    func tableView(_: UITableView, willDisplay _: UITableViewCell, forRowAt indexPath: IndexPath) {
        reportMessage(at: indexPath)
    }

    func tableView(_: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        guard let id = dataSource.itemIdentifier(for: indexPath) else { return tableView.estimatedRowHeight }
        switch id {
        case .message:
            return layoutStore.height(for: id) ?? fallbackEstimatedHeight ?? tableView.estimatedRowHeight
        // Headers: their real heights at the default text size, from device logs.
        case .day:
            return 35
        case .unread:
            return 31
        }
    }
}
