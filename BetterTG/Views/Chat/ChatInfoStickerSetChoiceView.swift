// ChatInfoStickerSetChoiceView.swift

import SwiftUI
import TDLibKit

/// Telegram's group sticker set and group emoji pack screen: type a set's link name, or pick one
/// of your own sets. The emoji pack goes back to Appearance as it's picked; the sticker set saves
/// with Done.
struct ChatInfoStickerSetChoiceView: View {
    // MARK: Lifecycle

    init(
        isEmoji: Bool,
        initialId: TdInt64,
        service: any TelegramService,
        onPick: @escaping (TdInt64) -> Void = { _ in },
        onSave: ((TdInt64) async throws -> Void)? = nil,
    ) {
        self.isEmoji = isEmoji
        self.initialId = initialId
        self.service = service
        self.onPick = onPick
        self.onSave = onSave
        _picked = State(initialValue: initialId)
    }

    // MARK: Internal

    var body: some View {
        Form {
            Section {
                HStack(spacing: 0) {
                    Text(verbatim: isEmoji ? "t.me/addemoji/" : "t.me/addstickers/")
                        .foregroundStyle(.secondary)
                    TextField(
                        isEmoji ? .stickerSetChoiceEmojiPlaceholder : .stickerSetChoiceStickerPlaceholder,
                        text: $name,
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                }
                lookupRow
            } footer: {
                Text(isEmoji ? .stickerSetChoiceEmojiInfo : .stickerSetChoiceStickerInfo)
            }
            if let installed, !installed.isEmpty {
                Section {
                    ForEach(installed, id: \.id) { set in
                        ChatInfoChoiceRow(isSelected: set.id.rawValue == picked.rawValue) {
                            pick(set)
                        } content: {
                            LabeledContent(set.title, value: countText(set.size))
                        }
                    }
                } header: {
                    Text(isEmoji ? .stickerSetChoiceYourEmoji : .stickerSetChoiceYourStickers)
                }
            }
        }
        .navigationTitle(Text(isEmoji ? .stickerSetChoiceEmojiTitle : .stickerSetChoiceStickerTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if onSave != nil {
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(.commonDone, action: save)
                            .disabled(lookup == .searching || lookup == .notFound)
                    }
                }
            }
        }
        .task { await load() }
        .task(id: name) { await search() }
        .alert(Text(.chatEditSaveFailed), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var picked: TdInt64
    @State private var name = ""
    @State private var lookup = TelegramStickerSetLookup.none
    @State private var installed: [StickerSetInfo]?
    @State private var isSaving = false
    @State private var hasLoaded = false
    @State private var errorMessage: String?
    @State private var showsError = false

    private let isEmoji: Bool
    private let initialId: TdInt64
    private let service: any TelegramService
    private let onPick: (TdInt64) -> Void
    private let onSave: ((TdInt64) async throws -> Void)?

    @ViewBuilder private var lookupRow: some View {
        switch lookup {
        case .none:
            EmptyView()
        case .searching:
            Text(.stickerSetChoiceSearching)
                .foregroundStyle(.secondary)
        case .notFound:
            VStack(alignment: .leading) {
                Text(.stickerSetChoiceNotFound)
                Text(.stickerSetChoiceNotFoundHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .found(_, let title, let count):
            LabeledContent(title, value: countText(count))
        }
    }

    private func countText(_ count: Int) -> String {
        String(localized: isEmoji ? .stickerSetChoiceEmojiCount(count) : .stickerSetCount(count))
    }

    private func load() async {
        let type: StickerType = isEmoji ? .stickerTypeCustomEmoji : .stickerTypeRegular
        if initialId != 0, name.isEmpty, let set = try? await service.getStickerSet(setId: initialId) {
            name = set.name
        }
        // Set with the name, so the lookup it starts sees it; before this the empty name mustn't
        // clear what's picked.
        hasLoaded = true
        installed = await (try? service.getInstalledStickerSets(stickerType: type))?.sets ?? []
    }

    /// Looks the typed name up after a short pause, like Telegram, and picks what it finds.
    private func search() async {
        guard hasLoaded else { return }
        let query = name.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else {
            lookup = .none
            update(TdInt64(0))
            return
        }
        lookup = .searching
        do {
            try await Task.sleep(for: .milliseconds(300))
            let set = try await service.searchStickerSet(ignoreCache: false, name: query)
            guard isEmoji == (set.stickerType == .stickerTypeCustomEmoji) else {
                lookup = .notFound
                return
            }
            lookup = .found(id: set.id.rawValue, title: set.title, count: set.stickers.count)
            update(set.id)
        } catch is CancellationError {
            return
        } catch {
            lookup = .notFound
        }
    }

    private func pick(_ set: StickerSetInfo) {
        name = set.name
    }

    private func update(_ id: TdInt64) {
        guard id != picked else { return }
        picked = id
        if onSave == nil {
            onPick(id)
        }
    }

    private func save() {
        guard let onSave, picked != initialId else {
            dismiss()
            return
        }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await onSave(picked)
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
