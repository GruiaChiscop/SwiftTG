// TelegramEditorInspector.swift

import SwiftUI

struct TelegramEditorInspector: View {
    // MARK: Internal

    @Bindable var editorState: TelegramMediaEditorState

    var body: some View {
        if editorState.tool == .draw {
            VStack(alignment: .leading) {
                Picker(String(localized: .editorInspectorBrush), selection: $editorState.brushStyle) {
                    ForEach(TelegramBrushStyle.allCases) { style in
                        Text(style.title)
                            .tag(style)
                    }
                }
                ColorPicker(String(localized: .editorInspectorBrushColour), selection: $editorState.brushColor, supportsOpacity: true)
                LabeledContent(String(localized: .editorInspectorBrushSize)) {
                    Slider(value: $editorState.brushWidth, in: 0.003...0.05)
                        .frame(minWidth: 140)
                }
            }
        } else if editorState.tool == .effects {
            TelegramEffectsInspector(editorState: editorState)
        } else if editorState.tool == .crop {
            TelegramCropInspector(editorState: editorState)
        } else if editorState.selectedOverlay != nil {
            VStack(alignment: .leading) {
                LabeledContent(String(localized: .editorInspectorScale)) {
                    Slider(
                        value: $editorState.selectedScale,
                        in: 0.25...4,
                        onEditingChanged: scaleEditingChanged,
                    )
                    .frame(minWidth: 140)
                }
                LabeledContent(String(localized: .editorInspectorRotation)) {
                    Slider(
                        value: $editorState.selectedRotationDegrees,
                        in: -180...180,
                        onEditingChanged: rotationEditingChanged,
                    )
                    .frame(minWidth: 140)
                }
                if editorState.timelineDuration >= 0.1 {
                    LabeledContent(String(localized: .editorInspectorVisibleFrom)) {
                        Text(editorState.selectedStartTime, format: .number.precision(.fractionLength(1)))
                            .monospacedDigit()
                    }
                    Slider(
                        value: $editorState.selectedStartTime,
                        in: 0...max(0, editorState.selectedEndTime - 0.1),
                        step: 0.1,
                        onEditingChanged: timelineEditingChanged,
                    )
                    LabeledContent(String(localized: .editorInspectorVisibleUntil)) {
                        Text(editorState.selectedEndTime, format: .number.precision(.fractionLength(1)))
                            .monospacedDigit()
                    }
                    Slider(
                        value: $editorState.selectedEndTime,
                        in: min(editorState.timelineDuration, editorState.selectedStartTime + 0.1)...editorState
                            .timelineDuration,
                        step: 0.1,
                        onEditingChanged: timelineEditingChanged,
                    )
                }
                HStack {
                    Button(.editorInspectorDuplicate, systemImage: "plus.square.on.square", action: editorState.duplicateSelected)
                    Button(
                        .editorInspectorBringForward,
                        systemImage: "square.2.layers.3d.top.filled",
                        action: editorState.bringSelectedForward,
                    )
                    Button(.editorInspectorDelete, systemImage: "trash", role: .destructive, action: editorState.deleteSelected)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: Private

    private func scaleEditingChanged(_ isEditing: Bool) {
        if isEditing {
            editorState.beginInteraction()
        } else {
            editorState.endInteraction()
        }
    }

    private func rotationEditingChanged(_ isEditing: Bool) {
        if isEditing {
            editorState.beginInteraction()
        } else {
            editorState.endInteraction()
        }
    }

    private func timelineEditingChanged(_ isEditing: Bool) {
        if isEditing {
            editorState.beginInteraction()
        } else {
            editorState.endInteraction()
        }
    }
}
