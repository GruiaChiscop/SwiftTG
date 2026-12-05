// NewCallLinkView.swift

import SwiftUI
import TDLibKit

// MARK: - NewCallLinkView

struct NewCallLinkView: View {
    // MARK: Internal

    let service: any TelegramService

    var body: some View {
        Form {
            if isLoading {
                Section {
                    HStack {
                        Spacer()
                        ProgressView(.newCallLinkCreating)
                        Spacer()
                    }
                }
            } else if let call, let inviteURL {
                Section(.newCallLinkTitle) {
                    Text(inviteURL.absoluteString)
                        .textSelection(.enabled)
                    ShareLink(item: inviteURL) {
                        Label(.newCallLinkShare, systemImage: "square.and.arrow.up")
                    }
                }

                Section {
                    Button(.newCallLinkStart, systemImage: "phone.fill") {
                        Task { await startCall(inviteURL) }
                    }
                    Button(.newCallLinkReset, systemImage: "arrow.triangle.2.circlepath", role: .destructive) {
                        Task { await resetLink(call.id) }
                    }
                    Button(.newCallLinkDelete, systemImage: "trash", role: .destructive) {
                        showsDeleteConfirmation = true
                    }
                }
            }
        }
        .navigationTitle(Text(.newCallLinkTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(.commonDone) { dismiss() }
            }
        }
        .task { await create() }
        .alert(Text(.newCallLinkDeleteConfirm), isPresented: $showsDeleteConfirmation) {
            Button(.newCallLinkDeleteButton, role: .destructive) {
                Task { await deleteLink() }
            }
            Button(.commonCancel, role: .cancel) {}
        } message: {
            Text(.newCallLinkDeleteMessage)
        }
        .alert(Text(.newCallLinkError), isPresented: errorIsPresented) {
            Button(.commonOK) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var call: GroupCall?
    @State private var errorMessage: String?
    @State private var isLoading = true
    @State private var showsDeleteConfirmation = false

    private var inviteURL: URL? {
        guard let link = call?.inviteLink, !link.isEmpty else { return nil }
        return URL(string: link)
    }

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
        isLoading = true
        defer { isLoading = false }
        do {
            let created = try await service.createGroupCall(joinParameters: nil)
            call = try await service.getGroupCall(groupCallId: created.groupCallId)
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }

    @MainActor private func startCall(_ inviteURL: URL) async {
        let joined = await TelegramCallSession.shared.joinConference(
            inviteLink: inviteURL.absoluteString,
            isMuted: false,
        )
        if joined {
            dismiss()
        } else {
            errorMessage = String(localized: .newCallLinkStartFailed)
        }
    }

    @MainActor private func resetLink(_ groupCallId: Int) async {
        do {
            _ = try await service.revokeGroupCallInviteLink(groupCallId: groupCallId)
            call = try await service.getGroupCall(groupCallId: groupCallId)
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }

    @MainActor private func deleteLink() async {
        guard let call else { return }
        do {
            _ = try await service.endGroupCall(groupCallId: call.id)
            dismiss()
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }
}
