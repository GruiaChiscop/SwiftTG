// MessageColumnLayout.swift

import SwiftUI

// MARK: - MessageColumnLayout

/// The bubble's content column: a vertical stack as wide as its widest piece, like
/// `VStack(spacing:)`, except each piece picks its own horizontal edge. A `VStack` applies one
/// alignment to every piece, so the trailing-aligned timestamp forced every narrower piece - the
/// forwarded header, a short caption under media - to the right edge as well; giving those pieces
/// `.frame(maxWidth: .infinity)` instead would widen every short bubble to the full row width.
struct MessageColumnLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        return CGSize(
            width: sizes.map(\.width).max() ?? 0,
            height: sizes.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1)),
        )
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        var y = bounds.minY
        for subview in subviews {
            let childProposal = ProposedViewSize(width: bounds.width, height: nil)
            let size = subview.sizeThatFits(childProposal)
            let x = switch subview[MessageColumnAlignmentKey.self] {
            case .leading: bounds.minX
            case .trailing: bounds.maxX - size.width
            }
            subview.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: childProposal)
            y += size.height + spacing
        }
    }
}

// MARK: - MessageColumnAlignment

enum MessageColumnAlignment {
    case leading
    case trailing
}

// MARK: - MessageColumnAlignmentKey

/// Pieces default to the leading edge, like Telegram; only the standalone timestamp is trailing.
private struct MessageColumnAlignmentKey: LayoutValueKey {
    static let defaultValue = MessageColumnAlignment.leading
}

extension View {
    func messageColumnAlignment(_ alignment: MessageColumnAlignment) -> some View {
        layoutValue(key: MessageColumnAlignmentKey.self, value: alignment)
    }
}
