// TelegramPowerSavingSettingsView.swift

import SwiftUI

struct TelegramPowerSavingSettingsView: View {
    var body: some View {
        Form {
            Section {
                Slider(value: thresholdBinding, in: 0...100, step: 5)
                    .accessibilityLabel(Text(.powerSavingThreshold))
                    .accessibilityValue(statusText)
            } footer: {
                Text(.powerSavingFooter(statusText))
            }
        }
        .navigationTitle(Text(.youPowerSaving))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Private

    @AppStorage(TelegramPowerSavingSettings.thresholdDefaultsKey) private var threshold = 20

    private var thresholdBinding: Binding<Double> {
        Binding(
            get: { Double(threshold) },
            set: { newValue in
                threshold = Int(newValue)
                TelegramPowerSavingMonitor.shared.refresh()
            },
        )
    }

    private var statusText: String {
        switch threshold {
        case 0: String(localized: .powerSavingAlwaysOff)
        case 100: String(localized: .powerSavingAlwaysOn)
        default: String(localized: .powerSavingWhenBelow(threshold))
        }
    }
}
