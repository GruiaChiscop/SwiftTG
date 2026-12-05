// ScheduleSendView.swift

import SwiftUI
import TDLibKit

/// Picking a date here immediately hands the chosen scheduling state to `onSchedule` and
/// dismisses - there's no separate "armed" state to confirm afterwards, matching Telegram's own
/// gesture. Used both to schedule a new send from the composer and to reschedule an already
/// -scheduled message from the Scheduled Messages screen.
struct ScheduleSendView: View {
    // MARK: Internal

    var title: LocalizedStringResource = .scheduleSendTitle
    /// Only offered for private chats, where TDLib can resolve "when the other user comes online";
    /// the caller is responsible for that check.
    var allowsSendWhenOnline: Bool
    var allowsRepeat = false
    var onSchedule: (MessageSchedulingState) -> Void

    var body: some View {
        NavigationStack {
            Form {
                if allowsSendWhenOnline {
                    Section {
                        Button(.scheduleSendWhenOnline) {
                            schedule(.messageSchedulingStateSendWhenOnline)
                        }
                    }
                }

                Section {
                    DatePicker(
                        String(localized: .scheduleSendAt),
                        selection: $sendDate,
                        in: Date()...Date().addingTimeInterval(Self.maximumScheduleInterval),
                        displayedComponents: [.date, .hourAndMinute],
                    )
                    if allowsRepeat {
                        Picker(String(localized: .scheduleSendRepeat), selection: $repeatPeriod) {
                            ForEach(TelegramMessageRepeatPeriod.allCases) { period in
                                Text(period.title).tag(period)
                            }
                        }
                    }
                } footer: {
                    Text(.scheduleSendFooter)
                }
            }
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(.scheduleSendSchedule) {
                        schedule(.messageSchedulingStateSendAtDate(.init(
                            repeatPeriod: repeatPeriod.rawValue,
                            sendDate: Int(sendDate.timeIntervalSince1970),
                        )))
                    }
                }
            }
        }
    }

    // MARK: Private

    private static let maximumScheduleInterval: TimeInterval = 367 * 24 * 60 * 60

    @Environment(\.dismiss) private var dismiss
    @State private var sendDate = Date().addingTimeInterval(60 * 60)
    @State private var repeatPeriod = TelegramMessageRepeatPeriod.never

    private func schedule(_ schedulingState: MessageSchedulingState) {
        dismiss()
        onSchedule(schedulingState)
    }
}
