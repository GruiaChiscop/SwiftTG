// CallCameraPreviewView.swift

import SwiftUI

// MARK: - CallCameraPreviewView

struct CallCameraPreviewView: View {
    // MARK: Internal

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Group {
                    if selectedSource == .screen {
                        ContentUnavailableView(
                            String(localized: .callPreviewScreenShared),
                            systemImage: "rectangle.on.rectangle",
                        )
                    } else if let cameraPreviewView = session.cameraPreviewView {
                        CallVideoSurfaceView(videoView: cameraPreviewView)
                            .id(ObjectIdentifier(cameraPreviewView))
                            .accessibilityHidden(true)
                    } else {
                        ProgressView(.callPreviewPreparingCamera)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
                .clipShape(.rect(cornerRadius: 16))

                Picker(String(localized: .callPreviewVideoSource), selection: $selectedSource) {
                    Text(.callPreviewPhoneScreen).tag(VideoSource.screen)
                    Text(.callPreviewFrontCamera).tag(VideoSource.front)
                    Text(.callPreviewBackCamera).tag(VideoSource.back)
                }
                .pickerStyle(.segmented)

                ZStack {
                    Button(.callPreviewContinue, action: session.confirmCameraPreview)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                        .disabled(selectedSource != .screen && session.cameraPreviewView == nil)
                        .accessibilityHidden(selectedSource == .screen)

                    if selectedSource == .screen {
                        SystemBroadcastPickerButton(isEnabled: true, label: String(localized: .callPreviewContinue))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minHeight: 50)
            }
            .padding()
            .navigationTitle(Text(.callPreviewTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.commonCancel, action: session.cancelCameraPreview)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear {
            selectedSource = session.isUsingFrontCamera ? .front : .back
        }
        .onChange(of: selectedSource) { _, source in
            switch source {
            case .front:
                session.selectCamera(isFront: true)
            case .back:
                session.selectCamera(isFront: false)
            case .screen:
                break
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                session.cancelCameraPreview()
            }
        }
    }

    // MARK: Private

    private enum VideoSource: Hashable {
        case screen
        case front
        case back
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedSource = VideoSource.front
    @State private var session = TelegramCallSession.shared
}
