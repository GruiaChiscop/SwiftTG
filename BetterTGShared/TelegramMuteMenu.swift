// TelegramMuteMenu.swift

import SwiftUI
@preconcurrency import TDLibKit

// MARK: - TelegramMuteMenuContent

/// Telegram-iOS's mute menu (`PeerInfoScreenPerformButtonAction`, `ChatContextMenus`): "Mute for…"
/// with the timed durations and "Mute until…", then "Disable sound"/"Enable sound", "Customise"
/// and "Mute forever". Content for a `Menu` or a context menu, on both platforms. Sound and
/// Customise are left out where they aren't given.
struct TelegramMuteMenuContent: View {
    let onSelect: (Int) -> Void
    let onMuteUntil: () -> Void
    var isSoundEnabled: Bool?
    var onSetSoundEnabled: (Bool) -> Void = { _ in }
    var onCustomise: (() -> Void)?

    var body: some View {
        Menu {
            ForEach(TelegramMutePreset.timed) { preset in
                Button(preset.title) { onSelect(preset.duration) }
            }
            Button(.muteMenuMuteUntil, action: onMuteUntil)
        } label: {
            Label {
                Text(.muteMenuMuteFor)
            } icon: {
                Image(systemName: "clock")
            }
        }
        if let isSoundEnabled {
            Button(
                isSoundEnabled ? .muteMenuDisableSound : .muteMenuEnableSound,
                systemImage: isSoundEnabled ? "bell.slash" : "bell",
            ) {
                onSetSoundEnabled(!isSoundEnabled)
            }
        }
        if let onCustomise {
            Button(.muteMenuCustomise, systemImage: "slider.horizontal.3", action: onCustomise)
        }
        Button(TelegramMutePreset.forever.title, systemImage: "speaker.slash", role: .destructive) {
            onSelect(TelegramMutePreset.forever.duration)
        }
    }
}

/// Telegram-iOS shows "Disable sound" while a chat's own sound isn't "None", "Enable sound"
/// otherwise. Off is TDLib sound id 0 without the default sound.
func telegramIsNotificationSoundEnabled(_ settings: ChatNotificationSettings) -> Bool {
    settings.useDefaultSound || settings.soundId.rawValue != 0
}

/// When a chat's own timed mute ends, counted from now; nil when it isn't muted, follows the
/// default, or is muted forever (TDLib treats more than 366 days as forever).
func telegramMuteExpiry(_ settings: ChatNotificationSettings) -> Foundation.Date? {
    guard !settings.useDefaultMuteFor else { return nil }
    return telegramMuteExpiry(muteFor: settings.muteFor)
}

func telegramMuteExpiry(muteFor: Int) -> Foundation.Date? {
    guard muteFor > 0, muteFor <= 366 * 24 * 60 * 60 else { return nil }
    return Foundation.Date().addingTimeInterval(TimeInterval(muteFor))
}

// MARK: - TelegramMuteUntilView

/// Telegram-iOS's "Mute Until..." screen (`ChatTimerScreen`, mode `.mute`): a date and time from
/// now on, confirmed with "Mute until <date>".
struct TelegramMuteUntilView: View {
    // MARK: Internal

    /// Called with the mute duration in seconds from now.
    let onMute: (Int) -> Void

    var body: some View {
        NavigationStack {
            Form {
                DatePicker(selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute]) {
                    Text(.muteMenuMuteUntil)
                }
                #if os(iOS)
                .datePickerStyle(.wheel)
                .labelsHidden()
                #endif

                Section {
                    Button(.muteUntilApply(date.formatted(date: .abbreviated, time: .shortened))) {
                        onMute(max(60, Int(date.timeIntervalSinceNow.rounded())))
                        dismiss()
                    }
                }
            }
            .navigationTitle(Text(.muteMenuMuteUntil))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.commonCancel) { dismiss() }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 260)
        #endif
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var date = Date().addingTimeInterval(60 * 60)
}
