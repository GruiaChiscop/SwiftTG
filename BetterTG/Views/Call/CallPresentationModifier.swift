// CallPresentationModifier.swift

import SwiftUI
import UIKit

// MARK: - CallPresentationModifier

/// The call screen, rating sheet and thank-you overlay. Applied above the per-account root, so
/// switching accounts mid-call rebuilds the app underneath without touching the call screen.
private struct CallPresentationModifier: ViewModifier {
    // MARK: Internal

    func body(content: Content) -> some View {
        content
            .overlay {
                if callSession.callRatingSuccessToken != nil {
                    CallFeedbackSuccessView()
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: callSession.callRatingSuccessToken)
            .task(id: callSession.callRatingSuccessToken) {
                await presentCallRatingSuccessIfNeeded()
            }
            .fullScreenCover(isPresented: Binding(
                get: { callSession.shouldShowCallView },
                set: { isPresented in
                    if isPresented {
                        callSession.restoreCallView()
                    }
                },
            )) {
                CallView()
            }
            .sheet(item: $callSession.pendingCallRating, content: CallRatingView.init)
    }

    // MARK: Private

    @State private var callSession = TelegramCallSession.shared

    private func presentCallRatingSuccessIfNeeded() async {
        guard let token = callSession.callRatingSuccessToken else { return }
        do {
            try await Task.sleep(for: .milliseconds(300))
        } catch {
            return
        }
        guard callSession.callRatingSuccessToken == token else { return }
        UIAccessibility.post(notification: .announcement, argument: String(localized: .rootThanksForFeedback))
        do {
            try await Task.sleep(for: .seconds(2))
        } catch {
            return
        }
        callSession.dismissCallRatingSuccess(token: token)
    }
}

extension View {
    func callPresentation() -> some View {
        modifier(CallPresentationModifier())
    }
}
