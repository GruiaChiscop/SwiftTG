// MessageTextPreviewLayoutTests.swift

@testable import BetterTG
import SwiftUI
import TDLibKit
import Testing
import UIKit

@MainActor struct MessageTextPreviewLayoutTests {
    // MARK: Internal

    @Test func `short message shows its full text`() {
        #expect(lineLimit("Hello", width: 264, viewportHeight: 700) == nil)
        let size = render("Hello", lineLimit: nil, width: 280)
        #expect(size.height > 0)
        #expect(size.height < 80)
    }

    @Test func `text taller than the budget falls back to a ladder rung`() {
        let text = String(repeating: "Wide words wrap. ", count: 25)
        #expect(text.count < 500)
        let limit = lineLimit(text, width: 164, viewportHeight: 200)
        #expect(limit.map(MessageLayoutMetrics.textPreviewLineCountLadder.contains) == true)
    }

    @Test func `shortened text never shows its full text`() {
        let text = String(repeating: "Long message ", count: 60)
        #expect(lineLimit(text, width: 264, viewportHeight: 2000) != nil)
    }

    @Test func `the same input always gets the same decision`() {
        let text = String(repeating: "Wide words wrap. ", count: 25)
        let first = lineLimit(text, width: 214, viewportHeight: 500)
        for _ in 0..<5 {
            #expect(lineLimit(text, width: 214, viewportHeight: 500) == first)
        }
    }

    @Test func `pinned banner uses content height instead of available height`() {
        let banner = StablePinnedMessageBanner(summary: "A pinned message", openMessage: {}, showAllMessages: {})
        let host = UIHostingController(rootView: banner)
        let size = host.sizeThatFits(in: CGSize(width: 390, height: 800))
        #expect(size.height >= 44)
        #expect(size.height < 120)
    }

    // MARK: Private

    private func lineLimit(_ text: String, width: CGFloat, viewportHeight: CGFloat) -> Int? {
        MessageLayoutMeasurer.textPreviewLineLimit(
            FormattedText(entities: [], text: text),
            trailingText: NSAttributedString(string: " 23:35", attributes: [.font: UIFont.systemFont(ofSize: 12)]),
            width: width,
            viewportHeight: viewportHeight,
        )
    }

    private func render(_ text: String, lineLimit: Int?, width: CGFloat) -> CGSize {
        let preview = MessageTextPreview(
            text: AttributedString(text),
            lineLimit: lineLimit,
            trailingText: AttributedString(" 23:35"),
            showFullText: {},
        )
        .fixedSize(horizontal: false, vertical: true)
        let host = UIHostingController(rootView: preview)
        return host.sizeThatFits(in: CGSize(width: width, height: 10000))
    }
}
