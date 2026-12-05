// CallStatusView.swift

import SwiftUI
import TDLibKit

// MARK: - CallStatusView

struct CallStatusView: View {
    // MARK: Internal

    let call: Call?
    let connectedAt: Foundation.Date?
    let engineState: TelegramCallEngine.State?
    let signalBars: Int?

    var body: some View {
        HStack(spacing: 6) {
            if engineState == .reconnecting {
                Text(.callStatusReconnecting)
            } else if engineState == .failed {
                Text(.callStatusFailed)
            } else if let connectedAt {
                TimelineView(.periodic(from: connectedAt, by: 1)) { context in
                    Text(telegramClockDuration(Int(context.date.timeIntervalSince(connectedAt))))
                        .monospacedDigit()
                }
            } else {
                Text(pendingStatusText)
            }

            if connectedAt != nil, engineState != .reconnecting, let signalBars {
                CallSignalBarsView(bars: signalBars)
            }
        }
    }

    // MARK: Private

    private var pendingStatusText: String {
        // `call` goes nil the instant the call ends, but this view can stay on screen after that
        // (e.g. while a terminal tone plays out) - an empty string here would render a `Text` with
        // no label, an accessibility element VoiceOver focuses on and reads nothing for.
        guard let call else { return String(localized: .callStatusEnded) }
        switch call.state {
        case .callStatePending(let pending):
            if !call.isOutgoing {
                return String(localized: .callStatusIncoming)
            }
            return String(localized: pending.isReceived ? .callStatusRinging : .callStatusRequesting)
        case .callStateExchangingKeys, .callStateReady:
            return String(localized: .callStatusConnecting)
        case .callStateHangingUp:
            return String(localized: .callStatusEnding)
        case .callStateDiscarded, .callStateError:
            return String(localized: .callStatusEnded)
        }
    }
}
