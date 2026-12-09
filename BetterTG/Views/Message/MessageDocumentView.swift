// MessageDocumentView.swift

import QuickLook
import SwiftUI
import TDLibKit

struct MessageDocumentView: View {
    // MARK: Internal

    let document: TDLibKit.Document
    let service: any TelegramService
    let previewRequest: Int
    var isOutgoing = false
    var onTransferStatusChange: (MessageDocumentTransferStatus?) -> Void = { _ in }

    var body: some View {
        AsyncTdFile(
            id: document.document.id,
            service: service,
            autoDownloads: autoDownloadsDocument,
            downloadRequest: manualDownloadRequest,
        ) { file in
            Button {
                preparePreview(for: file)
            } label: {
                HStack(spacing: MessageLayoutMetrics.documentIconSpacing) {
                    iconCircle {
                        if isPreparingPreview {
                            ProgressView()
                                .progressViewStyle(.circular)
                        } else {
                            Image(systemName: "doc.fill")
                                .font(.title3)
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(document.fileName)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        if isPreparingPreview {
                            Text(.documentPreparingPreview)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else if let size = documentSizeLabel {
                            Text(size)
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .modifier(DocumentContentPadding())
            }
            .buttonStyle(.plain)
            .disabled(isPreparingPreview)
            .accessibilityLabel(
                documentSizeLabel.map { String(localized: .documentLabelWithSize(document.fileName, $0)) }
                    ?? String(localized: .documentLabel(document.fileName)),
            )
            .accessibilityValue(isPreparingPreview ? Text(.messageStatePreparingPreview) : Text(verbatim: ""))
            .onAppear {
                availableFile = file
                if !isPreparingPreview {
                    onTransferStatusChange(nil)
                }
                if opensWhenDownloadCompletes {
                    opensWhenDownloadCompletes = false
                    preparePreview(for: file)
                }
            }
        } placeholder: { file in
            let status = TelegramFileTransferProgress.downloadStatus(
                fileName: document.fileName,
                file: file,
                fallbackSizeLabel: documentSizeLabel,
            )
            // Bubbled up via `onTransferStatusChange` to become the *enclosing message row's*
            // own `.accessibilityValue` (see `MessageView.documentTransferStatus`) - that row's
            // `.accessibilityLabel` already states the filename via "File: <name>", so repeating
            // it in the value read right after would just be the same name twice.
            let rowTransferStatus = TelegramFileTransferProgress.downloadLabel(file: file)
                .map(MessageDocumentTransferStatus.downloading)
                ?? (TelegramFileTransferProgress.idleSizeLabel(file: file) ?? documentSizeLabel)
                .map(MessageDocumentTransferStatus.idle)
            Button(action: requestPreview) {
                HStack(spacing: MessageLayoutMetrics.documentIconSpacing) {
                    iconCircle {
                        if let progress = TelegramFileTransferProgress.fraction(file) {
                            ProgressView(value: progress)
                                .progressViewStyle(.circular)
                        } else {
                            ProgressView()
                                .progressViewStyle(.circular)
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(document.fileName)
                            .font(.callout)
                            .lineLimit(2)
                        if let label = TelegramFileTransferProgress.downloadLabel(file: file)
                            ?? TelegramFileTransferProgress.idleSizeLabel(file: file)
                            ?? documentSizeLabel
                        {
                            Text(label)
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .modifier(DocumentContentPadding())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(status)
            .accessibilityAddTraits(.updatesFrequently)
            .onAppear {
                availableFile = nil
                onTransferStatusChange(rowTransferStatus)
            }
            .onChange(of: rowTransferStatus) { _, newStatus in
                onTransferStatusChange(newStatus)
            }
        }
        .onChange(of: previewRequest) { _, _ in
            requestPreview()
        }
        .quickLookPreview($previewURL)
        .alert(Text(.documentPreviewFailed), isPresented: previewErrorIsPresented) {
            Button(.commonOK) {}
        } message: {
            Text(previewError ?? "")
        }
    }

    /// Telegram's 44pt file circle: accent on incoming bubbles, white on outgoing ones.
    private func iconCircle(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .foregroundStyle(isOutgoing ? Color.accentColor : .white)
            .tint(isOutgoing ? Color.accentColor : .white)
            .frame(width: MessageLayoutMetrics.documentIconSize, height: MessageLayoutMetrics.documentIconSize)
            .background(isOutgoing ? Color.white : Color.accentColor, in: .circle)
    }

    // MARK: Private

    @State private var previewURL: URL?
    @State private var isPreparingPreview = false
    @State private var previewError: String?
    @State private var availableFile: File?
    @State private var opensWhenDownloadCompletes = false
    @State private var manualDownloadRequest = 0

    /// `document.document` is the `File` embedded directly in the message content, populated with
    /// the message itself - unlike the live `File?` `AsyncTdFile` passes to its closures, which
    /// stays `nil`/sizeless until a real transfer actually starts. Use this wherever a size needs
    /// to show up for a file nobody has downloaded or tapped yet, e.g. just scrolling past it.
    private var documentSizeLabel: String? {
        TelegramFileTransferProgress.totalSizeLabel(bytes: max(document.document.size, document.document.expectedSize))
    }

    /// Mirrors Telegram-iOS's "file" auto-download category. Tapping the placeholder below always
    /// starts a real download regardless (see `requestPreview`), matching an explicit request.
    private var autoDownloadsDocument: Bool {
        let settings = TelegramAutoDownloadStore.effectiveSettings(for: TelegramNetworkTypeMonitor.shared.current)
        let fileSize = max(document.document.size, document.document.expectedSize)
        let decision = TelegramAutoDownloadPolicy.shouldAutoDownload(
            kind: .document,
            fileSize: fileSize,
            settings: settings,
        )
        chatScrollTrace(
            "autoDownloadsDocument \(document.fileName): fileSize=\(fileSize) "
                + "isAutoDownloadEnabled=\(settings.isAutoDownloadEnabled) "
                + "maxOtherFileSize=\(settings.maxOtherFileSize) -> \(decision)",
        )
        return decision
    }

    private var previewErrorIsPresented: Binding<Bool> {
        Binding(
            get: { previewError != nil },
            set: { isPresented in
                if !isPresented {
                    previewError = nil
                }
            },
        )
    }

    private func requestPreview() {
        if let availableFile {
            preparePreview(for: availableFile)
        } else {
            opensWhenDownloadCompletes = true
            manualDownloadRequest += 1
        }
    }

    private func preparePreview(for file: File) {
        guard !isPreparingPreview else { return }
        isPreparingPreview = true
        previewError = nil
        // Same reasoning as `rowTransferStatus` above: this becomes the row's accessibility
        // value, and the row's own label already names the file.
        onTransferStatusChange(.preparingPreview)
        Task { @MainActor in
            defer {
                isPreparingPreview = false
                onTransferStatusChange(nil)
            }
            do {
                previewURL = try await TelegramDocumentExport.previewURL(
                    sourceURL: URL(filePath: file.local.path),
                    suggestedFileName: document.fileName,
                    mimeType: document.mimeType,
                    identifier: String(file.id),
                )
            } catch {
                guard !Task.isCancelled else { return }
                previewError = telegramErrorDescription(error)
            }
        }
    }
}

// MARK: - DocumentContentPadding

/// Telegram's file insets: 9pt top and leading, 12pt trailing; the time row sits right below.
private struct DocumentContentPadding: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.top, MessageLayoutMetrics.documentTopPadding)
            .padding(.leading, MessageLayoutMetrics.documentTopPadding)
            .padding(.trailing, 12)
    }
}
