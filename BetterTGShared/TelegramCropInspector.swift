// TelegramCropInspector.swift

import SwiftUI

struct TelegramCropInspector: View {
    // MARK: Internal

    @Bindable var editorState: TelegramMediaEditorState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(String(localized: .cropInspectorAspectRatio), selection: aspectRatio) {
                ForEach(TelegramMediaCropAspectRatio.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)

            LabeledContent(String(localized: .cropInspectorZoom)) {
                Slider(value: $editorState.cropZoom, in: 1...4, onEditingChanged: cropEditingChanged)
                    .frame(minWidth: 140)
            }
            LabeledContent(String(localized: .cropInspectorHorizontalPosition)) {
                Slider(value: $editorState.cropHorizontalOffset, in: -1...1, onEditingChanged: cropEditingChanged)
                    .frame(minWidth: 140)
            }
            LabeledContent(String(localized: .cropInspectorVerticalPosition)) {
                Slider(value: $editorState.cropVerticalOffset, in: -1...1, onEditingChanged: cropEditingChanged)
                    .frame(minWidth: 140)
            }
            LabeledContent(String(localized: .cropInspectorRotation)) {
                Text(editorState.cropRotationDegrees, format: .number.precision(.fractionLength(0)))
                    .monospacedDigit()
            }
            Slider(
                value: $editorState.cropRotationDegrees,
                in: -45...45,
                step: 1,
                onEditingChanged: cropEditingChanged,
            )
            .accessibilityLabel(Text(.cropInspectorRotation))
            .accessibilityValue(Text(.cropInspectorDegrees(Int(editorState.cropRotationDegrees.rounded()))))

            HStack {
                Button(.cropInspectorRotateLeft, systemImage: "rotate.left", action: editorState.rotateCropCounterclockwise)
                Button(
                    editorState.crop.isMirrored ? .cropInspectorRemoveMirror : .cropInspectorMirror,
                    systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                    action: editorState.toggleCropMirroring,
                )
                Button(.cropInspectorResetCrop, systemImage: "arrow.counterclockwise", action: editorState.resetCrop)
                    .disabled(editorState.crop.isIdentity)
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: Private

    private var aspectRatio: Binding<TelegramMediaCropAspectRatio> {
        Binding(
            get: { editorState.crop.aspectRatio },
            set: { editorState.setCropAspectRatio($0) },
        )
    }

    private func cropEditingChanged(_ isEditing: Bool) {
        if isEditing {
            editorState.beginInteraction()
        } else {
            editorState.endInteraction()
        }
    }
}
