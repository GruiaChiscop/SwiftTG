// ChatTopBannerView.swift

import SwiftUI

// MARK: - ChatTopBannerView

/// Keeps translation and pinned-message updates local to the top banner.
struct ChatTopBannerView: View {
    // MARK: Internal

    let chatVM: ChatVM
    let onShowAllPinnedMessages: () -> Void
    let onOpenJoinRequests: () -> Void

    /// Pinned-message state is known as soon as the chat opens, while the translation banner only
    /// appears later - once background language detection resolves, seconds after the initial
    /// messages render (see `ChatVM.refreshDetectedChatLanguage`). Rendering the pinned banner
    /// first keeps its on-screen position stable when the translation banner shows up afterward:
    /// it's appended below instead of being inserted above and pushing an already-visible (and
    /// possibly VoiceOver-focused) banner down.
    var body: some View {
        VStack(spacing: 0) {
            if chatVM.currentPinnedMessage != nil {
                pinnedMessageBanner
                Divider()
            }
            if chatVM.joinRequestsBarCount > 0 {
                ChatJoinRequestsBanner(
                    count: chatVM.joinRequestsBarCount,
                    users: chatVM.joinRequestsBarUsers,
                    onOpen: onOpenJoinRequests,
                    onDismiss: chatVM.dismissJoinRequests,
                )
                Divider()
            }
            if chatVM.showsChatTranslationBanner || chatVM.isChatTranslationEnabled {
                translationBanner
                Divider()
            }
        }
        // Without a real accessibility container, SwiftUI flattens these controls into the same
        // hierarchy as the self-sizing message List below. Repeated List relayouts can then evict
        // VoiceOver focus from a stationary banner control and leave it on the system status bar.
        .accessibilityElement(children: .contain)
    }

    // MARK: Private

    private var detectedChatLanguageName: String {
        guard let code = chatVM.detectedChatLanguage else { return "" }
        return Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    private var pinnedMessageSummary: String {
        guard let message = chatVM.currentPinnedMessage else { return "" }
        return telegramQuotedMessageExcerpt(telegramMessageContentDescription(message))
    }

    private var translationBanner: some View {
        HStack(spacing: 8) {
            StableTranslationBannerLabel(text: chatVM.isChatTranslationEnabled
                ? String(localized: .chatTranslatedFrom(detectedChatLanguageName))
                : String(localized: .chatTranslateFrom(detectedChatLanguageName)))
                .frame(maxWidth: .infinity, alignment: .leading)

            if !chatVM.isChatTranslationEnabled {
                StableIconButton(
                    systemImageName: "xmark",
                    accessibilityLabel: String(localized: .commonDismiss),
                    action: { chatVM.dismissChatTranslationSuggestion() },
                )
                .frame(width: 30, height: 30)
            }

            Button(chatVM.isChatTranslationEnabled ? .chatShowOriginal : .chatTranslate) {
                if chatVM.isChatTranslationEnabled {
                    chatVM.disableChatTranslation()
                } else {
                    chatVM.enableChatTranslation()
                }
            }
            .font(chatVM.isChatTranslationEnabled ? .subheadline : .subheadline.weight(.semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var pinnedMessageBanner: some View {
        StablePinnedMessageBanner(
            summary: pinnedMessageSummary,
            openMessage: {
                guard let message = chatVM.currentPinnedMessage else { return }
                chatVM.navigateToMessage(id: message.id)
            },
            showAllMessages: onShowAllPinnedMessages,
        )
        .background(.bar)
    }
}
