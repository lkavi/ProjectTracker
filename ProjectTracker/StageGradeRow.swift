import SwiftUI

/// Mark entry for a weighted stage, on its card. One line tall: "Add mark",
/// "Mark 68%" with Edit and Clear, or a small inline field while editing.
struct StageGradeRow: View {
    @Environment(ProjectsModel.self) private var model
    let stage: ProjectStage

    @State private var editing = false
    @State private var text = ""
    @FocusState private var fieldFocused: Bool

    private var weight: Double? { GradeMath.weight(from: stage.weight) }
    private var mark: Double? { model.activeRecords.mark(for: stage.id) }
    private var parsed: Double? { GradeMath.percent(from: text) }

    var body: some View {
        if weight != nil {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if editing {
                    editor
                } else if let mark {
                    Text("Mark \(GradeMath.format(mark))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("stage-mark-label")
                    Button("Edit") { startEditing() }
                        .accessibilityLabel("Edit mark")
                        .accessibilityIdentifier("edit-mark-button")
                    Button("Clear") {
                        model.mutateActiveRecords { $0.setMark(nil, for: stage.id) }
                    }
                    .accessibilityLabel("Clear mark")
                    .accessibilityIdentifier("clear-mark-button")
                } else {
                    Button("Add mark") { startEditing() }
                        .accessibilityIdentifier("add-mark-button")
                }
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.borderless)
            .lineLimit(1)
        }
    }

    private var editor: some View {
        Group {
            Text("Mark")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 2) {
                TextField("0 to 100", text: $text)
                    .font(.caption)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 72)
                    .focused($fieldFocused)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .onSubmit(save)
                    .accessibilityLabel("Mark for \(stage.title), percent")
                    .accessibilityIdentifier("stage-mark-field")
                Text("%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Button("Save", action: save)
                .disabled(parsed == nil)
                .accessibilityIdentifier("save-mark-button")
            Button("Cancel") { editing = false }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("cancel-mark-button")
        }
    }

    private func startEditing() {
        text = mark.map { $0.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) } ?? ""
        editing = true
        // The field has to exist before focus can move to it.
        DispatchQueue.main.async { fieldFocused = true }
    }

    private func save() {
        guard let value = parsed else { return }
        model.mutateActiveRecords { $0.setMark(value, for: stage.id) }
        editing = false
    }
}
