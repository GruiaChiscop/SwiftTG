// Utils.swift

import SwiftUI

enum Utils {
    /// `BetterTGTests` runs inside the real `BetterTG.app` process (it needs a host application to
    /// link against the app's own symbols), so without this check every test run - even one testing
    /// pure logic - would start a real TDLib client and register for push notifications.
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    @MainActor static var screen: UIScreen!
    static let applicationVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    static let modelName: String = {
        var simulator = false
        var systemInfo = utsname()
        uname(&systemInfo)
        let machineMirror = Mirror(reflecting: systemInfo.machine)
        var identifier = machineMirror.children.reduce("") { id, element in
            guard let value = element.value as? Int8, value != 0 else { return id }
            return id + String(UnicodeScalar(UInt8(value)))
        }

        if ["i386", "x86_64", "arm64"].contains(identifier) {
            identifier = ProcessInfo().environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "iOS"
            simulator = true
        }

        let model =
            switch identifier {
            case "iPhone12,1": "iPhone 11"
            case "iPhone12,3": "iPhone 11 Pro"
            case "iPhone12,5": "iPhone 11 Pro Max"
            case "iPhone12,8": "iPhone SE (2nd)"
            case "iPhone13,1": "iPhone 12 mini"
            case "iPhone13,2": "iPhone 12"
            case "iPhone13,3": "iPhone 12 Pro"
            case "iPhone13,4": "iPhone 12 Pro Max"
            case "iPhone14,2": "iPhone 13 Pro"
            case "iPhone14,3": "iPhone 13 Pro Max"
            case "iPhone14,4": "iPhone 13 mini"
            case "iPhone14,5": "iPhone 13"
            case "iPhone14,6": "iPhone SE (3rd)"
            case "iPhone14,7": "iPhone 14"
            case "iPhone14,8": "iPhone 14 Plus"
            case "iPhone15,2": "iPhone 14 Pro"
            case "iPhone15,3": "iPhone 14 Pro Max"
            case "iPhone15,4": "iPhone 15"
            case "iPhone15,5": "iPhone 15 Plus"
            case "iPhone16,1": "iPhone 15 Pro"
            case "iPhone16,2": "iPhone 15 Pro Max"
            case "iPhone17,1": "iPhone 16 Pro"
            case "iPhone17,2": "iPhone 16 Pro Max"
            case "iPhone17,3": "iPhone 16"
            case "iPhone17,4": "iPhone 16 Plus"
            case "iPhone17,5": "iPhone 16e"
            case "iPhone18,1": "iPhone 17 Pro"
            case "iPhone18,2": "iPhone 17 Pro Max"
            case "iPhone18,3": "iPhone 17"
            case "iPhone18,4": "iPhone Air"
            default: identifier
            }

        return simulator ? "Simulator \(model)" : model
    }()

    /// Mirrors Telegram-iOS's own bubble-width formula (`ChatMessageItemWidthFill.widthFor` and
    /// the `maximumContentWidth` derivation in `ChatMessageBubbleItemNode.layout`) instead of an
    /// arbitrary percentage: a compact-width screen (phone portrait, <=500pt) gets a *fixed* inset
    /// (`width - 36`), not a percentage - a percentage wastes the same proportion of every phone's
    /// width, while Telegram's fixed inset lets a Pro Max-class screen actually use its extra
    /// width for the bubble. Wide (iPad-class) screens instead fill 85% of it. `9` and `6` mirror
    /// Telegram's `edgeInset * 3` and `contentInsets.left`, its own margin between the bubble's
    /// background and the text it encloses.
    @MainActor static var maxMessageContentWidth: CGFloat {
        let width = screen.bounds.width
        // Telegram-iOS `maximumNumberOfPixels`: the bubble frame is width - 36 (85% when wider),
        // which includes a 6pt tail column this app doesn't draw.
        let tmpWidth = width <= 500 ? max(1, width - 36) : max(1, floor(width * 0.85))
        return floor(tmpWidth - 6)
    }
}
