// ChatInfoBoostLevelsView.swift

import SwiftUI

/// Telegram's boost levels screen, shown as a sheet: progress to the next level, what the next
/// levels unlock, and the Boost button. Admins also get the boost link.
struct ChatInfoBoostLevelsView: View {
    // MARK: Lifecycle

    /// `onToast` shows a note on the screen underneath, since copying the link closes this one.
    init(store: TelegramBoostLevels, onToast: @escaping (String) -> Void) {
        _store = State(initialValue: store)
        self.onToast = onToast
    }

    // MARK: Internal

    var body: some View {
        NavigationStack {
            Form {
                if store.isLoaded {
                    content
                } else if loadFailed {
                    ContentUnavailableView(
                        String(localized: .chatInfoUnavailableTitle),
                        systemImage: "exclamationmark.triangle",
                        description: Text(.chatInfoUnavailableMessage),
                    )
                } else {
                    ProgressView(.chatInfoLoading)
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.boostLevelsClose) { dismiss() }
                }
            }
        }
        .overlay {
            if showsConfetti {
                ConfettiView { showsConfetti = false }
                    .id(successCount)
                    .ignoresSafeArea()
            }
        }
        // Like Telegram, a boost that went through gets a tap and confetti.
        .sensoryFeedback(.impact, trigger: successCount)
        .task { await load() }
        .toast($toast)
        .sheet(isPresented: $showsReassign) {
            ChatInfoReassignBoostsView(store: store) { note in
                toast = note
                celebrate()
            }
        }
        .alert(Text(.boostPremiumNeededTitle), isPresented: $showsPremiumNeeded) {
            Button(.commonOK, role: .cancel) {}
        } message: {
            Text(store.isChannel ? .boostPremiumNeededChannel : .boostPremiumNeededGroup)
        }
        .alert(Text(.boostMoreNeededTitle), isPresented: $showsMoreNeeded) {
            Button(.boostMoreNeededClose, role: .cancel) {}
        } message: {
            Text(.boostMoreNeededText(store.chatTitle, store.boostsPerGift))
        }
        .alert(Text(.boostLevelsErrorTitle), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var store: TelegramBoostLevels
    @State private var loadFailed = false
    @State private var isBoosting = false
    @State private var toast: String?
    @State private var showsReassign = false
    @State private var successCount = 0
    @State private var showsConfetti = false
    @State private var showsPremiumNeeded = false
    @State private var showsMoreNeeded = false
    @State private var errorMessage: String?
    @State private var showsError = false

    private let onToast: (String) -> Void

    /// Telegram's title: the subject that needs the level, Boost Channel or Group, or the maximum.
    private var title: String {
        guard store.isLoaded, store.nextLevelBoosts != nil else {
            return store.isLoaded ? String(localized: .boostLevelsMaxLevelTitle) : ""
        }
        if store.isOwner, let reason = store.reason {
            return reason.subject.title
        }
        return String(localized: store.isChannel ? .boostLevelsTitleChannel : .boostLevelsTitleGroup)
    }

    /// Telegram's text under the progress bar.
    private var text: String {
        guard let remaining = store.remaining else {
            return String(localized: .boostLevelsMaxLevelText(store.chatTitle, store.level))
        }
        let linkInfo = String(localized: store.isChannel ? .boostLevelsChannelLinkInfo : .boostLevelsGroupLinkInfo)
        if store.isOwner, let reason = store.reason {
            return "\(reason.subject.text(level: reason.level, isChannel: store.isChannel)) \(linkInfo)"
        }
        let more = String(localized: .boostLevelsMoreBoosts(remaining))
        let text =
            if store.myBoostCount > 0 {
                remaining == 0
                    ? String(localized: store.isChannel
                        ? .boostLevelsChannelReachedLevel(store.level + 1)
                        : .boostLevelsGroupReachedLevel(store.level + 1))
                    : String(localized: .boostLevelsBoostedNeedsMore(more))
            } else {
                String(localized: .boostLevelsNeedsMore(store.chatTitle, more))
            }
        return store.isOwner ? "\(text) \(linkInfo)" : text
    }

    private var boostButtonTitle: String {
        if store.boostedHere > 0 {
            return String(localized: .boostLevelsBoostAgain)
        }
        return String(localized: store.isChannel ? .boostLevelsTitleChannel : .boostLevelsTitleGroup)
    }

    @ViewBuilder private var content: some View {
        Section {
            if store.nextLevelBoosts != nil {
                HStack {
                    Text(.boostLevelsLevel(store.level))
                    Spacer()
                    Text(.boostLevelsLevel(store.level + 1))
                }
                ProgressView(value: store.progress) {
                    Text(.boostsBoostCount(store.boosts))
                }
            }
            if store.myBoostCount > 0 {
                HStack {
                    Text(store.isOwner
                        ? String(localized: .boostLevelsYouBoostedThis)
                        : String(localized: .boostLevelsYouBoosted(store.chatTitle)))
                    if store.myBoostCount > 1 {
                        Text(.boostLevelsMyBoostCount(store.myBoostCount))
                    }
                }
                .font(.headline)
            }
            Text(text)
        }
        if store.isOwner {
            if let url = store.boostUrl {
                Section {
                    Button(url.replacing("https://", with: "")) { copy(url) }
                    Button(.boostLevelsBoost, action: boost)
                        .disabled(isBoosting)
                    Button(.boostLevelsCopy) { copy(url) }
                }
            }
        } else if store.nextLevelBoosts != nil {
            Section {
                Button(boostButtonTitle, action: boost)
                    .disabled(isBoosting)
            }
        }
        ForEach(store.levelFeatures.enumerated(), id: \.element.level) { index, features in
            Section {
                ForEach(telegramBoostPerks(features, isChannel: store.isChannel), id: \.self) { perk in
                    Text(perk)
                }
            } header: {
                Text(index == 0 ? .boostLevelsLevelUnlocks(features.level) : .boostLevelsLevel(features.level))
            }
        }
    }

    private func load() async {
        do {
            try await store.load()
        } catch {
            loadFailed = true
        }
    }

    /// Like Telegram, copying the link closes the screen.
    private func copy(_ url: String) {
        UIPasteboard.general.string = url
        onToast(String(localized: .toastBoostLinkCopied))
        dismiss()
    }

    private func celebrate() {
        successCount += 1
        showsConfetti = !reduceMotion
    }

    private func boost() {
        isBoosting = true
        Task {
            defer { isBoosting = false }
            do {
                switch try await store.boost() {
                case .none:
                    dismiss()
                case .boosted:
                    celebrate()
                case .reassign:
                    showsReassign = true
                case .premiumNeeded:
                    showsPremiumNeeded = true
                case .moreBoostsNeeded:
                    showsMoreNeeded = true
                }
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
