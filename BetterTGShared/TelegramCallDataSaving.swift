// TelegramCallDataSaving.swift

enum TelegramCallDataSaving: String, CaseIterable, Hashable, Identifiable {
    case never
    case cellular
    case always

    // MARK: Internal

    var id: Self { self }

    var title: String {
        switch self {
        case .never: String(localized: .callDataSavingNever)
        case .cellular: String(localized: .callDataSavingCellular)
        case .always: String(localized: .callDataSavingAlways)
        }
    }
}
