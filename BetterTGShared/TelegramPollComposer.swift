// TelegramPollComposer.swift

import Foundation
import SwiftUI
import TDLibKit

// MARK: - TelegramPollComposerKind

enum TelegramPollComposerKind: String, CaseIterable, Identifiable, Sendable {
    case poll
    case quiz

    // MARK: Internal

    var id: Self { self }

    var title: String {
        switch self {
        case .poll: String(localized: .pollComposerTypePoll)
        case .quiz: String(localized: .pollComposerTypeQuiz)
        }
    }
}

// MARK: - TelegramPollDraftOption

struct TelegramPollDraftOption: Equatable, Identifiable, Sendable {
    // MARK: Lifecycle

    init(id: UUID = UUID(), text: String = "") {
        self.id = id
        self.text = text
    }

    // MARK: Internal

    let id: UUID
    var text: String
}

// MARK: - TelegramPollDraft

struct TelegramPollDraft: Equatable, Sendable {
    // MARK: Internal

    static let maximumOptionCount = 10
    static let maximumQuestionLength = 255
    static let maximumDescriptionLength = 255
    static let maximumOptionLength = 100
    static let maximumExplanationLength = 200

    var kind = TelegramPollComposerKind.poll
    var question = ""
    var description = ""
    var options = [TelegramPollDraftOption(), TelegramPollDraftOption()]
    var correctOptionId: UUID?
    var explanation = ""
    var isAnonymous = true
    var allowsMultipleAnswers = false
    var allowsRevoting = false
    var shuffleOptions = false

    var isValid: Bool {
        (try? inputMessageContent()) != nil
    }

    func inputMessageContent() throws -> InputMessageContent {
        let trimmedQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuestion.isEmpty else {
            throw TelegramPollDraftValidationError.questionRequired
        }
        guard trimmedQuestion.count <= Self.maximumQuestionLength else {
            throw TelegramPollDraftValidationError.questionTooLong
        }

        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedDescription.count <= Self.maximumDescriptionLength else {
            throw TelegramPollDraftValidationError.descriptionTooLong
        }

        let nonemptyOptions = try options.enumerated().compactMap { index, option -> (UUID, String)? in
            let text = option.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count <= Self.maximumOptionLength else {
                throw TelegramPollDraftValidationError.optionTooLong(index: index + 1)
            }
            return text.isEmpty ? nil : (option.id, text)
        }
        guard nonemptyOptions.count >= 2 else {
            throw TelegramPollDraftValidationError.twoOptionsRequired
        }
        guard nonemptyOptions.count <= Self.maximumOptionCount else {
            throw TelegramPollDraftValidationError.tooManyOptions
        }

        let inputType: InputPollType
        switch kind {
        case .poll:
            inputType = .inputPollTypeRegular(.init(allowAddingOptions: false))
        case .quiz:
            guard let correctOptionId,
                  let correctOptionIndex = nonemptyOptions.firstIndex(where: { $0.0 == correctOptionId })
            else {
                throw TelegramPollDraftValidationError.correctAnswerRequired
            }
            let trimmedExplanation = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmedExplanation.count <= Self.maximumExplanationLength else {
                throw TelegramPollDraftValidationError.explanationTooLong
            }
            guard trimmedExplanation.count(where: { $0 == "\n" }) <= 2 else {
                throw TelegramPollDraftValidationError.explanationHasTooManyLines
            }
            inputType = .inputPollTypeQuiz(.init(
                correctOptionIds: [correctOptionIndex],
                explanation: plainText(trimmedExplanation),
                explanationMedia: nil,
            ))
        }

        return .inputMessagePoll(.init(
            allowsMultipleAnswers: kind == .poll && allowsMultipleAnswers,
            allowsRevoting: kind == .poll && allowsRevoting,
            closeDate: 0,
            countryCodes: [],
            description: plainText(trimmedDescription),
            hideResultsUntilCloses: false,
            isAnonymous: isAnonymous,
            isClosed: false,
            media: nil,
            membersOnly: false,
            openPeriod: 0,
            options: nonemptyOptions.map { option in
                InputPollOption(media: nil, text: plainText(option.1))
            },
            question: plainText(trimmedQuestion),
            shuffleOptions: shuffleOptions,
            type: inputType,
        ))
    }

    mutating func addOption() {
        guard options.count < Self.maximumOptionCount else { return }
        options.append(TelegramPollDraftOption())
    }

    mutating func removeOption(id: UUID) {
        guard options.count > 2 else { return }
        options.removeAll { $0.id == id }
        if correctOptionId == id {
            correctOptionId = nil
        }
    }

    // MARK: Private

    private func plainText(_ text: String) -> FormattedText {
        FormattedText(
            entities: [],
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
        )
    }
}

// MARK: - TelegramPollDraftValidationError

enum TelegramPollDraftValidationError: Swift.Error, Equatable, LocalizedError {
    case questionRequired
    case questionTooLong
    case descriptionTooLong
    case twoOptionsRequired
    case tooManyOptions
    case optionTooLong(index: Int)
    case correctAnswerRequired
    case explanationTooLong
    case explanationHasTooManyLines

    // MARK: Internal

    var errorDescription: String? {
        switch self {
        case .questionRequired:
            String(localized: .pollComposerQuestionRequired)
        case .questionTooLong:
            String(localized: .pollComposerQuestionTooLong(TelegramPollDraft.maximumQuestionLength))
        case .descriptionTooLong:
            String(localized: .pollComposerDescriptionTooLong(TelegramPollDraft.maximumDescriptionLength))
        case .twoOptionsRequired:
            String(localized: .pollComposerTwoOptionsRequired)
        case .tooManyOptions:
            String(localized: .pollComposerTooManyOptions(TelegramPollDraft.maximumOptionCount))
        case .optionTooLong(let index):
            String(localized: .pollComposerOptionTooLong(index, TelegramPollDraft.maximumOptionLength))
        case .correctAnswerRequired:
            String(localized: .pollComposerCorrectAnswerRequired)
        case .explanationTooLong:
            String(localized: .pollComposerExplanationTooLong(TelegramPollDraft.maximumExplanationLength))
        case .explanationHasTooManyLines:
            String(localized: .pollComposerExplanationTooManyLines)
        }
    }
}

// MARK: - TelegramPollSending

enum TelegramPollSending {
    // MARK: Internal

    static func isAvailable(service: any TelegramService, chatId: Int64) async -> Bool {
        do {
            try await validateDestination(service: service, chatId: chatId)
            return true
        } catch {
            return false
        }
    }

    @discardableResult static func send(
        draft: TelegramPollDraft,
        service: any TelegramService,
        chatId: Int64,
        replyToMessageId: Int64?,
        topicId: MessageTopic? = nil,
    ) async throws -> Message {
        let content = try draft.inputMessageContent()
        try await validateDestination(service: service, chatId: chatId)
        let messages = try await TelegramMessageSending.send(
            service: service,
            chatId: chatId,
            contents: [content],
            replyTo: TelegramMessageSending.replyTo(messageId: replyToMessageId),
            topicId: topicId,
            onAccepted: { messages in
                service.mergeMessages(chatId: chatId, messages: messages)
            },
        )
        guard let message = messages.first else {
            throw TelegramPollSendingError.noMessageReturned
        }
        return message
    }

    // MARK: Private

    private static func validateDestination(service: any TelegramService, chatId: Int64) async throws {
        let chat = try await service.getChat(chatId: chatId)
        switch chat.type {
        case .chatTypeBasicGroup(let type):
            let group = try await service.getBasicGroup(basicGroupId: type.basicGroupId)
            guard canSendPolls(
                defaultPermissions: chat.permissions,
                status: group.status,
                isChannel: false,
            ) else {
                throw TelegramPollSendingError.notAllowed
            }
        case .chatTypeSupergroup(let type):
            let supergroup = try await service.getSupergroup(supergroupId: type.supergroupId)
            if supergroup.isDirectMessagesGroup {
                throw TelegramPollSendingError.unsupportedChat
            }
            guard canSendPolls(
                defaultPermissions: chat.permissions,
                status: supergroup.status,
                isChannel: supergroup.isChannel,
            ) else {
                throw TelegramPollSendingError.notAllowed
            }
        case .chatTypePrivate(let type):
            let currentUser = try await service.getMe()
            guard type.userId != currentUser.id else { return }
            let user = try await service.getUser(userId: type.userId)
            guard case .userTypeBot = user.type else {
                throw TelegramPollSendingError.unsupportedChat
            }
        case .chatTypeSecret:
            throw TelegramPollSendingError.unsupportedChat
        }
    }

    private static func canSendPolls(
        defaultPermissions: ChatPermissions,
        status: ChatMemberStatus,
        isChannel: Bool,
    ) -> Bool {
        switch status {
        case .chatMemberStatusCreator:
            true
        case .chatMemberStatusAdministrator(let administrator):
            isChannel ? administrator.rights.canPostMessages : true
        case .chatMemberStatusMember:
            defaultPermissions.canSendPolls
        case .chatMemberStatusRestricted(let restricted):
            restricted.isMember && restricted.permissions.canSendPolls
        case .chatMemberStatusBanned, .chatMemberStatusLeft:
            false
        }
    }
}

// MARK: - TelegramPollSendingError

private enum TelegramPollSendingError: Swift.Error, LocalizedError {
    case noMessageReturned
    case notAllowed
    case unsupportedChat

    // MARK: Internal

    var errorDescription: String? {
        switch self {
        case .noMessageReturned:
            String(localized: .pollComposerNoMessageReturned)
        case .notAllowed:
            String(localized: .pollComposerNotAllowed)
        case .unsupportedChat:
            String(localized: .pollComposerUnsupportedChat)
        }
    }
}

func telegramErrorDescription(_ error: Swift.Error) -> String {
    guard let error = error as? TDLibKit.Error else {
        return error.localizedDescription
    }
    guard error.code != 406 else {
        return String(localized: .telegramErrorGeneric)
    }
    let message = error.message.trimmingCharacters(in: .whitespacesAndNewlines)
    return message.isEmpty ? String(localized: .telegramErrorCode(error.code)) : message
}

// MARK: - TelegramPollComposerView

struct TelegramPollComposerView: View {
    // MARK: Lifecycle

    init(onSend: @escaping (TelegramPollDraft) async throws -> Void) {
        self.onSend = onSend
    }

    // MARK: Internal

    let onSend: (TelegramPollDraft) async throws -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section(.pollComposerQuestionSection) {
                    TextField(String(localized: .pollComposerQuestionField), text: $draft.question, axis: .vertical)
                }

                Section(.pollComposerOptionsSection) {
                    ForEach(Array(draft.options.enumerated()), id: \.element.id) { index, option in
                        VStack(alignment: .leading, spacing: 8) {
                            TextField(String(localized: .pollComposerOptionField(index + 1)), text: optionTextBinding(id: option.id), axis: .vertical)

                            HStack {
                                if draft.kind == .quiz {
                                    Button(
                                        draft.correctOptionId == option.id
                                            ? String(localized: .pollComposerOptionIsCorrect(index + 1))
                                            : String(localized: .pollComposerMarkOptionCorrect(index + 1)),
                                        systemImage: draft.correctOptionId == option.id
                                            ? "checkmark.circle.fill"
                                            : "circle",
                                    ) {
                                        draft.correctOptionId = option.id
                                    }
                                    .accessibilityValue(
                                        draft.correctOptionId == option.id ? Text(.commonChecked) : Text(.commonNotChecked),
                                    )
                                }

                                Spacer()

                                if draft.options.count > 2 {
                                    Button(
                                        String(localized: .pollComposerRemoveOption(index + 1)),
                                        systemImage: "minus.circle",
                                        role: .destructive,
                                    ) {
                                        draft.removeOption(id: option.id)
                                    }
                                }
                            }
                        }
                    }

                    if draft.options.count < TelegramPollDraft.maximumOptionCount {
                        Button(.pollComposerAddOption, systemImage: "plus") {
                            draft.addOption()
                        }
                    }
                }

                Section(.pollComposerSettingsSection) {
                    Picker(String(localized: .pollComposerType), selection: $draft.kind) {
                        ForEach(TelegramPollComposerKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }

                    Toggle(.pollComposerAnonymous, isOn: $draft.isAnonymous)

                    if draft.kind == .poll {
                        Toggle(.pollComposerMultipleAnswers, isOn: $draft.allowsMultipleAnswers)
                        Toggle(.pollComposerRevoting, isOn: $draft.allowsRevoting)
                    }

                    Toggle(.pollComposerShuffle, isOn: $draft.shuffleOptions)
                }

                Section(.pollComposerDescriptionSection) {
                    TextField(String(localized: .pollComposerDescriptionField), text: $draft.description, axis: .vertical)
                }

                if draft.kind == .quiz {
                    Section(.pollComposerExplanationSection) {
                        TextField(String(localized: .pollComposerExplanationField), text: $draft.explanation, axis: .vertical)
                    }
                }

                if isSending {
                    ProgressView(.pollComposerSending)
                }

                if let feedbackMessage {
                    Section {
                        Text(feedbackMessage)
                            .foregroundStyle(.red)
                            .accessibilityFocused($feedbackIsFocused)
                    }
                }
            }
            .navigationTitle(draft.kind == .poll ? Text(.pollComposerTitlePoll) : Text(.pollComposerTitleQuiz))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.commonCancel, role: .cancel) { dismiss() }
                            .disabled(isSending)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(.commonSend) { send() }
                            .disabled(isSending || !draft.isValid)
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }

    // MARK: Private

    @AccessibilityFocusState private var feedbackIsFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var draft = TelegramPollDraft()
    @State private var isSending = false
    @State private var feedbackMessage: String?

    private func optionTextBinding(id: UUID) -> Binding<String> {
        Binding(
            get: { draft.options.first(where: { $0.id == id })?.text ?? "" },
            set: { text in
                guard let index = draft.options.firstIndex(where: { $0.id == id }) else { return }
                draft.options[index].text = text
            },
        )
    }

    private func send() {
        feedbackMessage = nil
        feedbackIsFocused = false
        do {
            _ = try draft.inputMessageContent()
        } catch {
            feedbackMessage = telegramErrorDescription(error)
            feedbackIsFocused = true
            return
        }

        isSending = true
        Task {
            do {
                try await onSend(draft)
                dismiss()
            } catch {
                isSending = false
                feedbackMessage = telegramErrorDescription(error)
                feedbackIsFocused = true
            }
        }
    }
}
