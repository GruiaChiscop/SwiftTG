// ChatInfoAutoDeleteCustomTimeView.swift

import SwiftUI

/// Telegram's Set Custom Time screen for auto-delete (`ChatTimerScreen`'s autoremove mode): a
/// wheel of fixed times from 1 day to 1 year, then Set Auto-Delete, or Disable Auto-Delete when a
/// time is already set.
struct ChatInfoAutoDeleteCustomTimeView: View {
    // MARK: Lifecycle

    init(currentTime: Int, onSet: @escaping (Int) -> Void) {
        self.currentTime = currentTime
        self.onSet = onSet
        // Like Telegram, starts at the closest time not above the current one.
        let initial = Self.times.last { $0 <= currentTime } ?? Self.times[0]
        _selection = State(initialValue: initial)
    }

    // MARK: Internal

    /// Telegram's `autoremoveTimerValues`.
    static let times: [Int] = {
        let day = 86400
        return [1, 2, 3, 4, 5, 6, 7, 14, 21].map { $0 * day }
            + [31, 60, 93, 120, 155, 180, 365].map { $0 * day }
    }()

    let currentTime: Int
    let onSet: (Int) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Picker(.autoDeleteCustomTitle, selection: $selection) {
                    ForEach(Self.times, id: \.self) { seconds in
                        Text(ChatInfoView.autoDeleteLabel(seconds)).tag(seconds)
                    }
                }
                .pickerStyle(.wheel)
                .labelsHidden()

                Section {
                    Button(.autoDeleteCustomApply) { set(selection) }
                    if currentTime != 0 {
                        Button(.autoDeleteCustomDisable, role: .destructive) { set(0) }
                    }
                }
            }
            .navigationTitle(Text(.autoDeleteCustomTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel) { dismiss() }
                }
            }
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var selection: Int

    private func set(_ seconds: Int) {
        onSet(seconds)
        dismiss()
    }
}
