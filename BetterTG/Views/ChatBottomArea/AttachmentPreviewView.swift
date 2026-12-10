// AttachmentPreviewView.swift

import SwiftUI
import UniformTypeIdentifiers

// MARK: - PresentedAttachmentError

private struct PresentedAttachmentError: Identifiable {
    let id = UUID()
    let message: String
}

// MARK: - AttachmentPreviewView

/// Full-screen review step shown after picking photos or files, matching Telegram/Unigram's own
/// "send media" screen: a paged preview of what's about to be sent, with one shared caption field
/// and a way to drop individual items before confirming - rather than sending straight from the
/// picker with the caption typed into the regular chat compose field.
struct AttachmentPreviewView: View {
    // MARK: Internal

    @Environment(ChatVM.self) var chatVM

    var body: some View {
        @Bindable var chatVM = chatVM
        NavigationStack {
            Group {
                if !chatVM.displayedImages.isEmpty {
                    TabView(selection: $selectedIndex) {
                        ForEach(Array(chatVM.displayedImages.enumerated()), id: \.element.id) { index, selected in
                            selected.image
                                .resizable()
                                .scaledToFit()
                                .tag(index)
                                .accessibilityLabel(Text(.attachmentPreviewPhotoPosition(index + 1, chatVM.displayedImages.count)))
                        }
                    }
                } else {
                    TabView(selection: $selectedIndex) {
                        ForEach(Array(chatVM.displayedDocuments.enumerated()), id: \.offset) { index, url in
                            documentPreview(for: url)
                                .tag(index)
                        }
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: itemCount > 1 ? .always : .never))
            .background(.black)
            .safeAreaInset(edge: .bottom) {
                captionBar
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel, action: cancel)
                }
                ToolbarItem(placement: .primaryAction) {
                    addMenu
                }
                if itemCount > 1 {
                    ToolbarItem(placement: .primaryAction) {
                        Button(.attachmentPreviewRemove, systemImage: "trash", role: .destructive, action: removeSelectedItem)
                    }
                }
            }
            .navigationTitle(Text(itemCount > 1
                ? .attachmentPreviewItemCount(itemCount)
                : (chatVM.displayedImages.isEmpty ? .attachmentPreviewDocument : .attachmentPreviewPhoto)))
                .navigationBarTitleDisplayMode(.inline)
        }
        .onChange(of: chatVM.messageActionError) { _, message in
            guard let message else { return }
            presentedError = PresentedAttachmentError(message: message)
        }
        .alert(item: $presentedError) { error in
            Alert(
                title: Text(.attachmentPreviewSendFailed),
                message: Text(error.message),
                dismissButton: .default(Text(.commonOK)) {
                    chatVM.messageActionError = nil
                },
            )
        }
        .sheet(isPresented: $showsPhotoPicker) {
            PhotoPicker(onStart: { chatVM.isPreparingPhotos = true }) { images in
                chatVM.isPreparingPhotos = false
                withAnimation { chatVM.displayedImages.append(contentsOf: images) }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showsCamera) {
            NavigationStack {
                CameraView { selectedImage in
                    withAnimation { chatVM.displayedImages.append(selectedImage) }
                }
                .navigationTitle(Text(.attachmentPreviewCameraTitle))
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .fileImporter(
            isPresented: $showsDocumentPicker,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true,
        ) { result in
            guard case .success(let urls) = result else { return }
            Task { @MainActor in await chatVM.appendStagedDocuments(urls) }
        }
    }

    // MARK: Private

    @State private var selectedIndex = 0
    @State private var presentedError: PresentedAttachmentError?
    @State private var showsPhotoPicker = false
    @State private var showsCamera = false
    @State private var showsDocumentPicker = false
    @State private var showsScheduleSendPicker = false
    @AppStorage(OutgoingPhotoEncoding.highQualityDefaultsKey) private var sendsPhotosInHighQuality = false

    private var itemCount: Int {
        chatVM.displayedImages.count + chatVM.displayedDocuments.count
    }

    @ViewBuilder private var addMenu: some View {
        if chatVM.displayedImages.isEmpty {
            Button(.attachmentPreviewAddFiles, systemImage: "plus") {
                showsDocumentPicker = true
            }
        } else {
            Menu(.attachmentPreviewAdd, systemImage: "plus") {
                Button(.attachmentPreviewAddPhotos, systemImage: "photo") {
                    showsPhotoPicker = true
                }
                Button(.attachmentPreviewTakePhoto, systemImage: "camera.fill") {
                    showsCamera = true
                }
            }
        }
    }

    private var captionBar: some View {
        @Bindable var chatVM = chatVM
        return HStack(alignment: .bottom, spacing: 10) {
            // Telegram-iOS's HD switch: off sends photos at 1280 px, on at 2560 px.
            if !chatVM.displayedImages.isEmpty {
                Toggle(isOn: $sendsPhotosInHighQuality) {
                    Text(.attachmentPreviewHighQuality)
                }
                .toggleStyle(.switch)
                .fixedSize()
                .frame(minHeight: 32)
            }

            // Pasting a photo while files are staged would replace them, so it's only offered
            // for photos.
            MessageTextEditor(
                String(localized: .attachmentPreviewCaptionPlaceholder),
                text: $chatVM.text,
                onSubmit: send,
                onPasteImages: chatVM.displayedDocuments.isEmpty
                    ? { images in withAnimation { chatVM.displayedImages.append(contentsOf: images) } }
                    : nil,
            )
            .lineLimit(6)
            .padding(.horizontal, 5)
            .background(Color.gray6)
            .clipShape(.rect(cornerRadius: 15))

            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill")
                    .resizable()
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 32, height: 32)
            }
            .contextMenu {
                Button(.chatComposerSendLaterMenu, systemImage: "clock") { showsScheduleSendPicker = true }
            }
            .accessibilityAction(named: Text(.chatComposerSendLater)) { showsScheduleSendPicker = true }
        }
        .padding(10)
        .background(.bar)
        .disabled(chatVM.isSubmittingMessage || chatVM.isPreparingPhotos)
        .sheet(isPresented: $showsScheduleSendPicker) {
            ScheduleSendView(allowsSendWhenOnline: chatVM.customChat.user != nil) { schedulingState in
                chatVM.sendMessageTask?.cancel()
                chatVM.sendMessageTask = Task.main { await chatVM.sendMessage(schedulingState: schedulingState) }
            }
        }
    }

    private func documentPreview(for url: URL) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.fill")
                .font(.system(size: 72))
                .foregroundStyle(.secondary)
            Text(url.lastPathComponent)
                .font(.headline)
                .lineLimit(3)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
    }

    private func send() {
        chatVM.sendMessageTask?.cancel()
        chatVM.sendMessageTask = Task.main { await chatVM.sendMessage() }
    }

    private func cancel() {
        withAnimation {
            chatVM.displayedImages.removeAll()
            chatVM.displayedDocuments.removeAll()
        }
    }

    private func removeSelectedItem() {
        withAnimation {
            if !chatVM.displayedImages.isEmpty {
                guard chatVM.displayedImages.indices.contains(selectedIndex) else { return }
                chatVM.displayedImages.remove(at: selectedIndex)
            } else {
                guard chatVM.displayedDocuments.indices.contains(selectedIndex) else { return }
                chatVM.displayedDocuments.remove(at: selectedIndex)
            }
            selectedIndex = max(0, selectedIndex - 1)
        }
    }
}
