// ChatInfoReassignBoostsView.swift

import SwiftUI
@preconcurrency import TDLibKit

/// Telegram's Reassign Boosts screen: the user's boosts on other chats, to move here. A boost
/// moved in the last day can't move again yet.
struct ChatInfoReassignBoostsView: View {
    // MARK: Internal

    let store: TelegramBoostLevels
    /// Telegram's note about what moved, shown after this closes.
    let onReassigned: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(.reassignBoostDescription(store.chatTitle, store.boostsPerGift))
                }
                Section {
                    ForEach(store.occupiedSlots, id: \.slotId) { slot in
                        ChatInfoChoiceRow(isSelected: selected.contains(slot.slotId)) {
                            toggle(slot)
                        } content: {
                            VStack(alignment: .leading) {
                                Text(store.slotChatTitles[slot.currentlyBoostedChatId] ?? "")
                                Text(subtitle(slot))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle(Text(.reassignBoostTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(.reassignBoostTitle, action: reassign)
                        .disabled(selected.isEmpty || isSaving)
                }
            }
        }
        .toast($toast)
        .alert(Text(.boostLevelsErrorTitle), isPresented: $showsError) {} message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<Int>()
    @State private var isSaving = false
    @State private var toast: String?
    @State private var errorMessage: String?
    @State private var showsError = false

    private func isCoolingDown(_ slot: ChatBoostSlot) -> Bool {
        slot.cooldownUntilDate > Int(Date.now.timeIntervalSince1970)
    }

    private func subtitle(_ slot: ChatBoostSlot) -> String {
        if isCoolingDown(slot) {
            let wait = Duration.seconds(slot.cooldownUntilDate - Int(Date.now.timeIntervalSince1970))
            return String(localized: .reassignBoostAvailableIn(
                wait.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2)),
            ))
        }
        let expires = Date(timeIntervalSince1970: TimeInterval(slot.expirationDate))
        return String(localized: .boostsExpiresOn(expires.formatted(date: .abbreviated, time: .omitted)))
    }

    /// Like Telegram, a boost that can't move yet says when it can.
    private func toggle(_ slot: ChatBoostSlot) {
        guard !isCoolingDown(slot) else {
            toast = String(localized: .reassignBoostWaitForCooldown(store.boostsPerGift))
            return
        }
        if selected.contains(slot.slotId) {
            selected.remove(slot.slotId)
        } else {
            selected.insert(slot.slotId)
        }
    }

    private func reassign() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let note = try await store.reassign(slotIds: Array(selected))
                onReassigned(note)
                dismiss()
            } catch {
                errorMessage = telegramErrorDescription(error)
                showsError = true
            }
        }
    }
}
