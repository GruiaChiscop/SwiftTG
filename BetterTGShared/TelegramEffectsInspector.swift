// TelegramEffectsInspector.swift

import SwiftUI

struct TelegramEffectsInspector: View {
    // MARK: Internal

    @Bindable var editorState: TelegramMediaEditorState

    var body: some View {
        VStack(alignment: .leading) {
            LabeledContent(String(localized: .effectsInspectorBrightness)) {
                Text(editorState.effects.brightness, format: .number.precision(.fractionLength(2)))
                    .monospacedDigit()
            }
            Slider(
                value: $editorState.effects.brightness,
                in: -1...1,
                onEditingChanged: editingChanged,
            )
            LabeledContent(String(localized: .effectsInspectorContrast)) {
                Text(editorState.effects.contrast, format: .number.precision(.fractionLength(2)))
                    .monospacedDigit()
            }
            Slider(
                value: $editorState.effects.contrast,
                in: 0.5...2,
                onEditingChanged: editingChanged,
            )
            LabeledContent(String(localized: .effectsInspectorSaturation)) {
                Text(editorState.effects.saturation, format: .number.precision(.fractionLength(2)))
                    .monospacedDigit()
            }
            Slider(
                value: $editorState.effects.saturation,
                in: 0...2,
                onEditingChanged: editingChanged,
            )
            LabeledContent(String(localized: .effectsInspectorBlur)) {
                Text(editorState.effects.blurRadius, format: .number.precision(.fractionLength(1)))
                    .monospacedDigit()
            }
            Slider(
                value: $editorState.effects.blurRadius,
                in: 0...20,
                onEditingChanged: editingChanged,
            )
            Button(.effectsInspectorResetEffects, systemImage: "arrow.counterclockwise", action: editorState.resetEffects)
                .buttonStyle(.bordered)
                .disabled(editorState.effects.isIdentity)
        }
    }

    // MARK: Private

    private func editingChanged(_ isEditing: Bool) {
        if isEditing {
            editorState.beginInteraction()
        } else {
            editorState.endInteraction()
        }
    }
}
