// MessageView+ContextMenu.swift

import SwiftUI
import TDLibKit

extension MessageView {
    var reactionPicker: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(reactionChoices, id: \.self) { reaction in
                        let isSelected = messageReactions.contains {
                            $0.type == reaction && $0.isChosen
                        }
                        Button {
                            toggleReaction(reaction)
                            showReactionOptions = false
                        } label: {
                            Text(telegramReactionSymbol(reaction))
                                .font(.title2)
                                .frame(width: 44, height: 44)
                                .background(isSelected ? Color.accentColor.opacity(0.2) : Color.clear)
                                .clipShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(8)
            }
            .scrollIndicators(.hidden)
            .frame(height: 60)

            Divider()

            Button(.commonDismiss, role: .cancel) {
                showReactionOptions = false
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .frame(width: max(140, min(CGFloat(reactionChoices.count) * 48 + 16, 320)))
    }

    /// The generic message actions, in the order VoiceOver announces them.
    var messageAccessibilityActionItems: [MessageAccessibilityAction] {
        var items = [MessageAccessibilityAction]()
        if customMessage.properties.canBeReplied {
            items.append(.init(name: String(localized: .messageActionReply), handler: reply))
        }
        if customMessage.properties.canBeForwarded {
            items.append(.init(name: String(localized: .messageActionForward), handler: forward))
        }
        if !reactionChoices.isEmpty {
            items.append(.init(name: String(localized: .messageActionReact)) { showReactionOptions = true })
        }
        if editableSticker != nil {
            items.append(.init(name: String(localized: .messageActionEditSticker), handler: openStickerEditor))
        }
        if let favoriteStickerAction, !isMutatingStickerFavorite {
            items.append(.init(name: favoriteStickerAction.title, handler: toggleStickerFavorite))
        }
        if stickerPackReference != nil {
            items.append(.init(name: String(localized: .messageActionViewStickerPack), handler: openStickerPack))
        }
        if savableGifFileID != nil, !isSavingGif {
            items.append(.init(name: String(localized: .messageActionSaveToGifs), handler: saveGif))
        }
        if savableFile != nil {
            items.append(.init(name: String(localized: .messageActionSaveToFiles), handler: saveDocument))
        }
        if canTranslate {
            items.append(.init(
                name: String(localized: customMessage.showsTranslation ? .messageActionShowOriginal : .messageActionTranslate),
                handler: toggleTranslation,
            ))
        }
        if customMessage.properties.canBeCopied,
           telegramMessageFormattedText(customMessage.message) != nil
        {
            items.append(.init(name: String(localized: .messageActionCopy), handler: copyMessageText))
        }
        if customMessage.properties.canBeEdited {
            items.append(.init(name: String(localized: .messageActionEdit), handler: edit))
        }
        if customMessage.properties.canBePinned {
            items.append(.init(name: String(localized: customMessage.message.isPinned ? .messageActionUnpin : .messageActionPin), handler: togglePinnedMessage))
        }
        if !customMessage.message.isOutgoing {
            items.append(.init(name: String(localized: .messageActionReport), handler: beginReportMessage))
        }
        if customMessage.properties.canBeDeletedOnlyForSelf
            || customMessage.properties.canBeDeletedForAllUsers
        {
            items.append(.init(name: String(localized: .messageActionDelete)) { showDeleteOptions = true })
        }
        if chatVM.customChat.kind == .channel, let replyInfo = customMessage.message.interactionInfo?.replyInfo {
            items.append(.init(name: String(localized: replyInfo.replyCount > 0 ? .messageActionViewComments : .messageActionAddComment), handler: openComments))
        }
        return items
    }

    /// SwiftUI announces actions in reverse declaration order, so declare them from last to first.
    @ViewBuilder var messageAccessibilityActions: some View {
        ForEach(messageAccessibilityActionItems.reversed()) { item in
            Button(item.name, action: item.handler)
        }
    }

    @ViewBuilder var messageContextMenu: some View {
        if chatVM.customChat.kind == .channel, let replyInfo = customMessage.message.interactionInfo?.replyInfo {
            Button {
                openComments()
            } label: {
                Label(replyInfo.replyCount > 0 ? .messageActionViewComments : .messageActionAddComment, systemImage: "bubble.left")
            }
        }
        if customMessage.properties.canBeReplied {
            Button(action: reply) {
                Label(.messageActionReply, systemImage: "arrowshape.turn.up.left")
            }
        }
        if customMessage.properties.canBeForwarded {
            Button(action: forward) {
                Label(.messageActionForward, systemImage: "arrowshape.turn.up.right")
            }
        }
        if !reactionChoices.isEmpty {
            Menu {
                ForEach(reactionChoices, id: \.self) { reaction in
                    Button {
                        toggleReaction(reaction)
                    } label: {
                        Label(
                            telegramReactionActionTitle(reaction, existing: messageReactions),
                            systemImage: "face.smiling",
                        )
                    }
                }
            } label: {
                Label(.messageActionReact, systemImage: "face.smiling")
            }
        }
        if stickerPackReference != nil {
            Button(action: openStickerPack) {
                Label(.messageActionViewStickerPack, systemImage: "square.stack.3d.up")
            }
        }
        if let favoriteStickerAction {
            Button(action: toggleStickerFavorite) {
                Label(favoriteStickerAction.title, systemImage: favoriteStickerAction.systemImage)
            }
            .disabled(isMutatingStickerFavorite)
        }
        if editableSticker != nil {
            Button(action: openStickerEditor) {
                Label(.messageActionEditSticker, systemImage: "pencil.and.outline")
            }
        }
        if customMessage.properties.canBeCopied,
           telegramMessageFormattedText(customMessage.message) != nil
        {
            Button(action: copyMessageText) {
                Label(.messageActionCopy, systemImage: "rectangle.portrait.on.rectangle.portrait")
            }
        }
        if canTranslate {
            Button(action: toggleTranslation) {
                Label(
                    customMessage.showsTranslation ? .messageActionShowOriginal : .messageActionTranslate,
                    systemImage: "character.bubble",
                )
            }
            .disabled(customMessage.isTranslating)
        }
        if savableFile != nil {
            Button(action: saveDocument) {
                Label(.messageActionSaveToFiles, systemImage: "folder")
            }
            .disabled(isSavingDocument)
        }
        if savableGifFileID != nil {
            Button(action: saveGif) {
                Label(.messageActionSaveToGifs, systemImage: "photo.on.rectangle.angled")
            }
            .disabled(isSavingGif)
        }
        if customMessage.messageContact != nil {
            Button(action: activateContact) {
                Label(contactActionTitle, systemImage: contactActionSystemImage)
            }
            .disabled(isAddingContact)
        }
        if customMessage.properties.canBeEdited {
            Button(action: edit) {
                Label(.messageActionEdit, systemImage: "square.and.pencil")
            }
        }
        if customMessage.properties.canBePinned {
            Button(action: togglePinnedMessage) {
                Label(
                    customMessage.message.isPinned ? .messageActionUnpin : .messageActionPin,
                    systemImage: customMessage.message.isPinned ? "pin.slash" : "pin",
                )
            }
        }
        if !customMessage.message.isOutgoing {
            Button(role: .destructive) {
                beginReportMessage()
            } label: {
                Label(.messageActionReport, systemImage: "flag")
            }
        }
        if customMessage.properties.canBeDeletedOnlyForSelf
            || customMessage.properties.canBeDeletedForAllUsers
        {
            Divider()
            Button(role: .destructive) {
                showDeleteOptions = true
            } label: {
                Label(.messageActionDelete, systemImage: "trash")
            }
        }
    }

    func beginReportMessage() {
        reportRequest = TelegramReportRequest(
            chatId: customMessage.message.chatId,
            messageIds: [customMessage.id],
            title: String(localized: .messageReportTitle),
        )
    }

    var messageReactions: [MessageReaction] {
        customMessage.message.interactionInfo?.reactions?.reactions ?? []
    }

    /// TDLib's own gate on `getMessageAddedReactions` - channels routinely keep reactions
    /// anonymous, and calling that method anyway just returns an error instead of a reactor
    /// list. Checking this first avoids ever making the doomed call.
    var canGetAddedReactions: Bool {
        customMessage.message.interactionInfo?.reactions?.canGetAddedReactions ?? false
    }

    var reactionChoices: [ReactionType] {
        telegramReactionChoices(existing: messageReactions, available: customMessage.availableReactions)
    }

    var canTranslate: Bool {
        customMessage.canBeTranslated
    }

    var stickerPackReference: TelegramStickerPackReference? {
        guard let messageSticker = customMessage.messageSticker else { return nil }
        return TelegramStickerPackReference(messageSticker: messageSticker)
    }

    var editableSticker: Sticker? {
        guard let sticker = customMessage.messageSticker?.sticker,
              TelegramStickerPresentation(sticker).isEditable
        else { return nil }
        return sticker
    }

    var favoriteStickerAction: TelegramStickerFavoriteAction? {
        guard let sticker = customMessage.messageSticker?.sticker else { return nil }
        return chatVM.favoriteStickers.action(for: sticker)
    }

    var isMutatingStickerFavorite: Bool {
        guard let fileId = customMessage.messageSticker?.sticker.sticker.id else { return false }
        return chatVM.favoriteStickers.mutatingFileIds.contains(fileId)
    }

    var savableGifFileID: Int? {
        TelegramMessageGifSaving.fileID(from: customMessage.message)
    }

    var contactActionTitle: String {
        guard let messageContact = customMessage.messageContact else { return "" }
        return TelegramContactPresentation(messageContact).hasTelegramAccount
            ? String(localized: .contactActionMessage)
            : String(localized: .contactActionAddToContacts)
    }

    var contactActionSystemImage: String {
        guard let messageContact = customMessage.messageContact else { return "" }
        return TelegramContactPresentation(messageContact).hasTelegramAccount
            ? "message"
            : "person.crop.circle.badge.plus"
    }

    func openStickerPack() {
        selectedStickerPack = stickerPackReference
    }

    func openStickerEditor() {
        stickerToEdit = editableSticker
    }

    func toggleStickerFavorite() {
        guard let sticker = customMessage.messageSticker?.sticker,
              favoriteStickerAction != nil
        else { return }
        chatVM.messageActionError = nil
        Task { @MainActor in
            do {
                try await chatVM.favoriteStickers.toggle(sticker)
            } catch is CancellationError {
                return
            } catch {
                chatVM.messageActionError = String(localized: .gifFavouritesFailed(telegramErrorDescription(error)))
            }
        }
    }

    func saveGif() {
        guard let fileID = savableGifFileID, !isSavingGif else { return }
        isSavingGif = true
        chatVM.messageActionError = nil
        Task { @MainActor in
            defer { isSavingGif = false }
            do {
                try await TelegramMessageGifSaving.save(fileID: fileID, service: chatVM.service)
            } catch is CancellationError {
                return
            } catch {
                chatVM.messageActionError = String(localized: .gifSaveFailed(telegramErrorDescription(error)))
            }
        }
    }

    @MainActor func sendPendingStickerFromPack() async {
        guard let sticker = pendingStickerFromPack else { return }
        defer { pendingStickerFromPack = nil }
        chatVM.messageActionError = nil
        do {
            try await TelegramStickerSending.send(
                sticker,
                service: chatVM.service,
                chatId: customMessage.message.chatId,
                replyToMessageId: nil,
                topicId: chatVM.messageTopic,
            )
        } catch is CancellationError {
            return
        } catch {
            chatVM.messageActionError = String(localized: .stickerSendFailed(telegramErrorDescription(error)))
        }
    }

    func toggleTranslation() {
        chatVM.toggleTranslation(customMessage)
    }

    func toggleReaction(_ reaction: ReactionType) {
        chatVM.toggleReaction(reaction, on: customMessage.message)
    }

    func reply() {
        chatVM.reply(to: customMessage)
    }

    func forward() {
        chatVM.forward(customMessage)
    }

    func edit() {
        chatVM.edit(customMessage)
    }

    func togglePinnedMessage() {
        chatVM.togglePinnedMessage(customMessage.message)
    }

    func copyMessageText() {
        guard let formattedText = telegramMessageFormattedText(customMessage.message) else { return }
        UIPasteboard.setFormattedText(formattedText)
    }

    func activateContact() {
        guard let messageContact = customMessage.messageContact else { return }
        let presentation = TelegramContactPresentation(messageContact)
        if presentation.hasTelegramAccount {
            chatVM.navigateToContact(userId: presentation.userId)
        } else {
            addSharedContact(presentation)
        }
    }

    func activateLocation() {
        guard let presentation = customMessage.locationPresentation else { return }
        let latitude = presentation.location.latitude
        let longitude = presentation.location.longitude
        guard let url = URL(string: "http://maps.apple.com/?ll=\(latitude),\(longitude)") else { return }
        UIApplication.shared.open(url)
    }

    func addSharedContact(_ presentation: TelegramContactPresentation) {
        guard !isAddingContact else { return }
        isAddingContact = true
        chatVM.messageActionError = nil

        Task { @MainActor in
            defer { isAddingContact = false }
            do {
                let imported = ImportedContact(
                    firstName: presentation.firstName,
                    lastName: presentation.lastName,
                    note: nil,
                    phoneNumber: presentation.phoneNumber,
                )
                let result = try await chatVM.service.importContacts(contacts: [imported])
                guard result.userIds.first.map({ $0 != 0 }) == true else {
                    chatVM.messageActionError = String(localized: .contactNoTelegramAccount)
                    return
                }
                UIAccessibility.post(notification: .announcement, argument: String(localized: .contactAdded))
            } catch {
                guard !Task.isCancelled else { return }
                chatVM.messageActionError = String(localized: .contactAddFailed(telegramErrorDescription(error)))
            }
        }
    }

    /// Documents and audio files: what "Save to Files" exports, and under which name.
    var savableFile: (fileId: Int, fileName: String)? {
        if let messageDocument = customMessage.messageDocument {
            return (messageDocument.document.document.id, messageDocument.document.fileName)
        }
        if let audio = customMessage.messageAudio?.audio {
            let fileName = audio.fileName.isEmpty ? telegramAudioTitle(audio) : audio.fileName
            return (audio.audio.id, fileName)
        }
        return nil
    }

    func saveDocument() {
        guard !isSavingDocument, let savableFile else { return }
        isSavingDocument = true
        chatVM.messageActionError = nil

        Task { @MainActor in
            defer { isSavingDocument = false }
            do {
                let file = try await chatVM.service.downloadFile(
                    fileId: savableFile.fileId,
                    limit: 0,
                    offset: 0,
                    priority: 24,
                    synchronous: true,
                )
                guard file.local.isDownloadingCompleted, !file.local.path.isEmpty else {
                    throw TelegramFileTransferError.sourceUnavailable
                }
                let exportURL = try await TelegramDocumentExport.exportURL(
                    sourceURL: URL(filePath: file.local.path),
                    suggestedFileName: savableFile.fileName,
                    identifier: String(customMessage.id),
                )
                showDocumentExporter(exportURL)
            } catch {
                guard !Task.isCancelled else { return }
                chatVM.messageActionError = String(localized: .fileSaveFailed(telegramErrorDescription(error)))
            }
        }
    }

    var commentsErrorIsPresented: Binding<Bool> {
        Binding(
            get: { commentsErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    commentsErrorMessage = nil
                }
            },
        )
    }

    /// Resolves the comment thread's discussion group/`messageThreadId` before presenting
    /// anything - `resolvedComments` only gets set (triggering the sheet) once that's done, so
    /// there's no empty screen that fills in after the fact, matching Telegram-iOS's own
    /// preload-then-navigate flow.
    func openComments() {
        guard !isLoadingComments else { return }
        isLoadingComments = true
        commentsErrorMessage = nil

        Task { @MainActor in
            defer { isLoadingComments = false }
            do {
                let thread = try await chatVM.service.getMessageThread(
                    chatId: customMessage.message.chatId,
                    messageId: customMessage.id,
                )
                guard let discussionChat = await RootVM.shared.getCustomChat(from: thread.chatId) else {
                    commentsErrorMessage = String(localized: .messageCommentsLoadFailed)
                    return
                }
                resolvedComments = TelegramResolvedCommentsThread(
                    discussionChat: discussionChat,
                    messageThreadId: thread.messageThreadId,
                    channelTitle: chatVM.customChat.displayTitle,
                    replyCount: customMessage.message.interactionInfo?.replyInfo?.replyCount ?? 0,
                )
            } catch {
                guard !Task.isCancelled else { return }
                commentsErrorMessage = telegramErrorDescription(error)
            }
        }
    }
}
