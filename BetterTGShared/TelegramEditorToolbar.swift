// TelegramEditorToolbar.swift

import SwiftUI

struct TelegramEditorToolbar: View {
    // MARK: Internal

    @Bindable var editorState: TelegramMediaEditorState

    let addText: () -> Void
    let addEmoji: () -> Void
    let addSticker: () -> Void
    let addCutout: () -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack {
                Button(.editorToolbarSelect, systemImage: editorState.tool == .select ? "cursorarrow.rays" : "cursorarrow") {
                    editorState.tool = .select
                }
                .tint(editorState.tool == .select ? .accentColor : .secondary)
                .accessibilityAddTraits(editorState.tool == .select ? .isSelected : [])

                Button(.editorToolbarDraw, systemImage: editorState.tool == .draw ? "pencil.tip.crop.circle.fill" : "pencil.tip") {
                    editorState.tool = .draw
                    editorState.select(nil)
                }
                .tint(editorState.tool == .draw ? .accentColor : .secondary)
                .accessibilityAddTraits(editorState.tool == .draw ? .isSelected : [])

                Button(.editorToolbarText, systemImage: "textformat", action: addText)
                Button(.editorToolbarEmoji, systemImage: "face.smiling", action: addEmoji)
                Button(.editorToolbarSticker, systemImage: "photo.on.rectangle.angled", action: addSticker)
                Button(.editorToolbarCutout, systemImage: "person.crop.rectangle", action: addCutout)
                Button(
                    .editorToolbarEffects,
                    systemImage: "camera.filters",
                    action: showEffects,
                )
                .tint(editorState.tool == .effects ? .accentColor : .secondary)
                .accessibilityAddTraits(editorState.tool == .effects ? .isSelected : [])

                Button(
                    .editorToolbarCrop,
                    systemImage: "crop.rotate",
                    action: showCrop,
                )
                .tint(editorState.tool == .crop ? .accentColor : .secondary)
                .accessibilityAddTraits(editorState.tool == .crop ? .isSelected : [])

                Divider()
                    .frame(height: 24)

                Button(.editorToolbarUndo, systemImage: "arrow.uturn.backward", action: editorState.undo)
                    .disabled(!editorState.canUndo)
                Button(.editorToolbarRedo, systemImage: "arrow.uturn.forward", action: editorState.redo)
                    .disabled(!editorState.canRedo)
            }
            .buttonStyle(.bordered)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Private

    private func showEffects() {
        editorState.tool = .effects
        editorState.select(nil)
    }

    private func showCrop() {
        editorState.tool = .crop
        editorState.select(nil)
    }
}
