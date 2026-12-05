// VideoChatScheduleView.swift

import SwiftUI
import TDLibKit

// MARK: - VideoChatScheduleView

struct VideoChatScheduleView: View {
    // MARK: Internal

    let chatId: Int64
    let service: any TelegramService
    let onCreated: (GroupCall) -> Void

    var body: some View {
        Form {
            Section {
                TextField(String(localized: .videoChatScheduleTitlePlaceholder), text: $title)
                DatePicker(
                    String(localized: .videoChatScheduleStarts),
                    selection: $startDate,
                    in: minimumDate...maximumDate,
                    displayedComponents: [.date, .hourAndMinute],
                )
            } footer: {
                Text(.videoChatScheduleFooter)
            }
        }
        .navigationTitle(Text(.videoChatScheduleTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(.commonCancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(.videoChatScheduleButton) {
                    Task { await create() }
                }
                .disabled(isCreating)
            }
        }
        .alert(Text(.videoChatScheduleFailed), isPresented: errorIsPresented) {
            Button(.commonOK) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @State private var isCreating = false
    @State private var startDate = Foundation.Date().addingTimeInterval(3600)
    @State private var title = ""

    private var minimumDate: Foundation.Date { Foundation.Date().addingTimeInterval(10) }
    private var maximumDate: Foundation.Date { Foundation.Date().addingTimeInterval(8 * 24 * 60 * 60) }

    private var errorIsPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: {
                if !$0 {
                    errorMessage = nil
                }
            },
        )
    }

    @MainActor private func create() async {
        isCreating = true
        defer { isCreating = false }
        do {
            let created = try await service.createVideoChat(
                chatId: chatId,
                isRtmpStream: false,
                startDate: Int(startDate.timeIntervalSince1970),
                title: title,
            )
            let call = try await service.getGroupCall(groupCallId: created.id)
            onCreated(call)
            dismiss()
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }
}
