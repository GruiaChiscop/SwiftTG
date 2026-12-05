// VideoChatRtmpView.swift

import SwiftUI
import TDLibKit

// MARK: - VideoChatRtmpView

struct VideoChatRtmpView: View {
    // MARK: Internal

    let chatId: Int64
    let service: any TelegramService
    let createsStream: Bool
    let onCreated: ((GroupCall) -> Void)?

    var body: some View {
        Form {
            if isLoading {
                Section {
                    HStack {
                        Spacer()
                        ProgressView(.rtmpPreparing)
                        Spacer()
                    }
                }
            } else if let credentials {
                Section(.rtmpStreamingSoftware) {
                    LabeledContent(.rtmpServerURL, value: credentials.url)
                        .textSelection(.enabled)
                    LabeledContent(.rtmpStreamKey, value: credentials.streamKey)
                        .textSelection(.enabled)
                }
                Section {
                    ShareLink(item: credentials.url) {
                        Label(.rtmpShareServerURL, systemImage: "square.and.arrow.up")
                    }
                    ShareLink(item: credentials.streamKey) {
                        Label(.rtmpShareStreamKey, systemImage: "key")
                    }
                    Button(.rtmpResetStreamKey, systemImage: "arrow.triangle.2.circlepath", role: .destructive) {
                        Task { await replaceCredentials() }
                    }
                }
            }
        }
        .navigationTitle(Text(.rtmpTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(.commonDone) { dismiss() }
            }
        }
        .task { await load() }
        .alert(Text(.rtmpError), isPresented: errorIsPresented) {
            Button(.commonOK) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @State private var credentials: RtmpUrl?
    @State private var errorMessage: String?
    @State private var isLoading = true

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

    @MainActor private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            if createsStream {
                let created = try await service.createVideoChat(
                    chatId: chatId,
                    isRtmpStream: true,
                    startDate: 0,
                    title: "",
                )
                let call = try await service.getGroupCall(groupCallId: created.id)
                onCreated?(call)
            }
            credentials = try await service.getVideoChatRtmpUrl(chatId: chatId)
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }

    @MainActor private func replaceCredentials() async {
        do {
            credentials = try await service.replaceVideoChatRtmpUrl(chatId: chatId)
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }
}
