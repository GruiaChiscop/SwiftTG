// MessageLayoutStore.swift

import CoreGraphics

// MARK: - MessageLayoutStore

/// Pure cache behind the precomputed-height pipeline, sibling to `MessageRenderStore` and
/// deliberately mirroring its invalidation shape: a cached measurement is valid only for the
/// exact `(ObjectIdentifier, EnvironmentSignature)` pair it was computed for, so a message that
/// gets a *new* `CustomMessage` instance (an edit, a reaction change, a resolved link preview -
/// anything that goes through `ChatVM.renderMessage` as a non-provisional replacement) naturally
/// misses the cache and remeasures, while a provisional row finished in place via
/// `CustomMessage.apply(resolvedFieldsFrom:)` keeps the same identity and so keeps its cached
/// measurement unless the environment itself changed.
///
/// Holds no UIKit/SwiftUI dependency - it is driven by whatever owns real geometry (in Phase B,
/// `ChatHistoryCollectionViewController`), not computed from inside this type.
struct MessageLayoutStore {
    // MARK: Internal

    struct EnvironmentSignature: Equatable {
        let contentWidth: CGFloat
        let viewportHeight: CGFloat
        let dynamicTypeSize: Int
        let bubbleCornerRadius: CGFloat
    }

    /// Returns the cached measurement for `id` if it's still valid for `identity`/`environment`,
    /// otherwise computes it via `measure`, caches it, and returns it.
    mutating func measurement(
        for id: ChatHistoryItem.ID,
        identity: ObjectIdentifier,
        environment: EnvironmentSignature,
        measure: () -> MessageLayoutMeasurement,
    ) -> MessageLayoutMeasurement {
        if let cached = entries[id], cached.identity == identity, cached.environment == environment {
            return cached.measurement
        }
        let measurement = measure()
        entries[id] = Entry(identity: identity, environment: environment, measurement: measurement)
        return measurement
    }

    /// Drops cache entries for ids no longer present, mirroring `MessageRenderStore.reconcile`'s
    /// own pruning so this cache doesn't grow unbounded across a long scroll session.
    mutating func reconcile(currentIds: Set<ChatHistoryItem.ID>) {
        entries = entries.filter { currentIds.contains($0.key) }
    }

    /// Height lookup for every currently-cached id, for the collection view layout to consult.
    /// Returns `nil` for an id with no cached entry yet (the layout should treat that as "not
    /// measured", never as zero).
    func height(for id: ChatHistoryItem.ID) -> CGFloat? {
        entries[id]?.measurement.height
    }

    // MARK: Private

    private struct Entry {
        let identity: ObjectIdentifier
        let environment: EnvironmentSignature
        let measurement: MessageLayoutMeasurement
    }

    private var entries = [ChatHistoryItem.ID: Entry]()
}
