// ChatInfoAffiliateProgramsView.swift

import SwiftUI
import UIKit

/// Telegram's Affiliate Programs screen for a channel: what programs are, the ones it joined, and
/// the ones it can join, sorted by profitability, revenue or date.
struct ChatInfoAffiliateProgramsView: View {
    // MARK: Lifecycle

    init(store: TelegramAffiliatePrograms, chatTitle: String) {
        _store = State(initialValue: store)
        self.chatTitle = chatTitle
    }

    // MARK: Internal

    let chatTitle: String

    var body: some View {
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
        .navigationTitle(Text(.affiliateProgramsTitle))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .task(id: sortOrder) { await sort() }
        .toast($toast)
        .sheet(item: $openProgram) { program in
            ChatInfoAffiliateProgramView(
                program: program,
                chatTitle: chatTitle,
                onJoin: { join(program) },
                onCopy: { copy(program) },
                onOpenBot: { openBot(program) },
            )
        }
        .alert(Text(.boostLevelsErrorTitle), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var store: TelegramAffiliatePrograms
    @State private var loadFailed = false
    @State private var openProgram: TelegramAffiliatePrograms.Program?
    @State private var toast: String?
    @State private var errorMessage: String?
    @State private var showsError = false
    @State private var sortOrder = TelegramAffiliatePrograms.SortOrder.profitability

    @ViewBuilder private var content: some View {
        Section {
            Text(AttributedString(localized: .affiliateProgramsText))
            introRow(.affiliateIntroReliableTitle, .affiliateIntroReliableText)
            introRow(.affiliateIntroTransparentTitle, .affiliateIntroTransparentText)
            introRow(.affiliateIntroSimpleTitle, .affiliateIntroSimpleText)
        }

        if !store.connected.isEmpty {
            Section {
                ForEach(store.connected) { program in
                    programRow(program)
                        .contextMenu {
                            Button(.affiliateOpenBot, systemImage: "arrow.up.forward") { openBot(program) }
                            Button(.affiliateCopyLink, systemImage: "doc.on.doc") { copy(program) }
                            Button(
                                .affiliateLeave,
                                systemImage: "rectangle.portrait.and.arrow.right",
                                role: .destructive,
                            ) {
                                leave(program)
                            }
                        }
                }
            } header: {
                Text(.affiliateMyPrograms)
            }
        }

        Section {
            if store.available.isEmpty {
                Text(.affiliateProgramsEmpty)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            } else {
                // Like Telegram, sorting shows once there's more than one program.
                if store.available.count > 1 {
                    Picker(.affiliateSortBy, selection: $sortOrder) {
                        Text(.affiliateSortProfitability).tag(TelegramAffiliatePrograms.SortOrder.profitability)
                        Text(.affiliateSortRevenue).tag(TelegramAffiliatePrograms.SortOrder.revenue)
                        Text(.affiliateSortDate).tag(TelegramAffiliatePrograms.SortOrder.date)
                    }
                }
                ForEach(store.available) { program in
                    programRow(program)
                        .task {
                            if program.id == store.available.last?.id {
                                await store.loadMoreSuggested()
                            }
                        }
                }
            }
        } header: {
            Text(.affiliatePrograms)
        }
    }

    private func introRow(_ title: LocalizedStringResource, _ text: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.headline)
            Text(text)
                .foregroundStyle(.secondary)
        }
    }

    private func programRow(_ program: TelegramAffiliatePrograms.Program) -> some View {
        Button {
            openProgram = program
        } label: {
            VStack(alignment: .leading) {
                Text(program.botName)
                    .foregroundStyle(.primary)
                Text(.affiliateProgramDetail(program.commissionText, program.durationText))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func sort() async {
        do {
            try await store.sort(by: sortOrder)
        } catch {
            show(error)
        }
    }

    private func load() async {
        do {
            try await store.load()
        } catch {
            loadFailed = true
        }
    }

    /// Joins, then shows the referral link, like Telegram.
    private func join(_ program: TelegramAffiliatePrograms.Program) {
        Task {
            do {
                openProgram = try await store.join(program)
            } catch {
                show(error)
            }
        }
    }

    private func copy(_ program: TelegramAffiliatePrograms.Program) {
        guard let url = program.url else { return }
        UIPasteboard.general.string = url
        toast = String(localized: .affiliateLinkCopiedToast(program.commissionText, program.botName))
    }

    private func leave(_ program: TelegramAffiliatePrograms.Program) {
        Task {
            do {
                try await store.leave(program)
            } catch {
                show(error)
            }
        }
    }

    private func openBot(_ program: TelegramAffiliatePrograms.Program) {
        ChatInfoNavigation.open(member: .messageSenderUser(.init(userId: program.botUserId)), dismiss: dismiss)
    }

    private func show(_ error: any Error) {
        errorMessage = telegramErrorDescription(error)
        showsError = true
    }
}
