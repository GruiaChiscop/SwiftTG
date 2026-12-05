// MessageLayoutMeasurerTests.swift

@testable import BetterTG
@preconcurrency import TDLibKit
import Testing

@MainActor struct MessageLayoutMeasurerTests {
    // MARK: Internal

    @Test func `zero content width yields a zero-height measurement rather than measuring`() {
        let message = customMessage(text: "Hello")

        let measurement = MessageLayoutMeasurer.measure(
            message,
            previous: nil,
            next: nil,
            contentWidth: 0,
            viewportHeight: 700,
            context: .plain,
        )

        #expect(measurement.height == 0)
        #expect(measurement.textPreviewLineLimit == nil)
    }

    @Test func `short text fits unclipped and needs no show-more ladder`() {
        let message = customMessage(text: "Hello")

        let measurement = MessageLayoutMeasurer.measure(
            message,
            previous: nil,
            next: nil,
            contentWidth: 250,
            viewportHeight: 700,
            context: .plain,
        )

        #expect(measurement.height > 0)
        #expect(measurement.textPreviewLineLimit == nil)
        #expect(!measurement.isTextPreviewShortened)
    }

    @Test func `long text picks a ladder rung within the viewport budget`() {
        let longText = Array(repeating: "A long line of message text that wraps. ", count: 40).joined()
        let message = customMessage(text: longText)
        let maximumHeight = MessageLayoutMetrics.textPreviewMaximumHeight(viewportHeight: 700)

        let measurement = MessageLayoutMeasurer.measure(
            message,
            previous: nil,
            next: nil,
            contentWidth: 250,
            viewportHeight: 700,
            context: .plain,
        )

        #expect(measurement.textPreviewLineLimit != nil)
        #expect(measurement.height <= maximumHeight + 1)
    }

    @Test func `photo height is sized from TDLib metadata, not any loaded file`() {
        let message = customMessage(content: .messagePhoto(.init(
            caption: .init(entities: [], text: ""),
            hasSpoiler: false,
            isSecret: false,
            photo: Photo(
                hasStickers: false,
                minithumbnail: nil,
                sizes: [PhotoSize(
                    height: 200,
                    photo: TDLibFixtures.file(id: 1, downloadedSize: 0),
                    progressiveSizes: [],
                    type: "y",
                    width: 400,
                )],
            ),
            showCaptionAboveMedia: false,
            video: nil,
        )))

        let measurement = MessageLayoutMeasurer.measure(
            message,
            previous: nil,
            next: nil,
            contentWidth: 200,
            viewportHeight: 700,
            context: .plain,
        )

        // 400x200 at 2:1 aspect, fit to a 200pt-wide box -> 100pt tall content box, plus the
        // metadata row and content padding placeholders Phase A already accounts for.
        #expect(measurement.height >= 100)
    }

    @Test func `video respects the minimum box height clamp for a near-square aspect ratio`() {
        let message = customMessage(content: .messageVideo(.init(
            alternativeVideos: [],
            caption: .init(entities: [], text: ""),
            cover: nil,
            hasSpoiler: false,
            isSecret: false,
            showCaptionAboveMedia: false,
            startTimestamp: 0,
            storyboards: [],
            video: Video(
                duration: 5,
                fileName: "clip.mp4",
                hasStickers: false,
                height: 100,
                mimeType: "video/mp4",
                minithumbnail: nil,
                supportsStreaming: true,
                thumbnail: nil,
                video: TDLibFixtures.file(id: 1, downloadedSize: 0),
                width: 100,
            ),
        )))

        let measurement = MessageLayoutMeasurer.measure(
            message,
            previous: nil,
            next: nil,
            contentWidth: 220,
            viewportHeight: 700,
            context: .plain,
        )

        #expect(measurement.height >= MessageLayoutMetrics.mediaMinimumBoxSize.height)
    }

    // MARK: Private

    private func customMessage(text: String = "", content: MessageContent? = nil) -> CustomMessage {
        let message = TDLibFixtures.message(id: 1, chatId: 1, date: 100, text: text, content: content)
        return CustomMessage(
            message: message,
            formattedText: content == nil ? .init(entities: [], text: text) : nil,
            properties: .default,
        )
    }
}
