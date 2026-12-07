import SwiftUI

/// The mark of a weighted stage, on its card. Nothing until there is a mark
/// (adding one starts from the card's More menu); then one line, "Mark 68%"
/// with the points it earned, which opens a small inline field when tapped.
struct StageGradeRow: View {
    @Environment(ProjectsModel.self) private var model
    let stage: ProjectStage
    /// Set by the card's More menu to open the field.
    @Binding var editRequested: Bool

    @State private var editing = false
    @State private var text = ""
    @FocusState private var fieldFocused: Bool

    private var weight: Double? { GradeMath.weight(from: stage.weight) }
    private var mark: Double? { model.activeRecords.mark(for: stage.id) }
    private var parsed: Double? { GradeMath.percent(from: text) }

    var body: some View {
        Group {
            if let weight, editing || mark != nil {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if editing {
                        editor
                    } else if let mark {
                        Button { startEditing() } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("Mark \(GradeMath.format(mark))")
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                Text("\(GradeMath.points(weight * mark / 100)) of \(GradeMath.points(weight)) points")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edits the mark")
                        .accessibilityIdentifier("stage-mark-label")
                    }
                    Spacer(minLength: 0)
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderless)
                .lineLimit(1)
                .padding(.top, 2)
            }
        }
        .onChange(of: editRequested) { _, requested in
            guard requested else { return }
            editRequested = false
            startEditing()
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
            if mark != nil {
                Button("Remove", role: .destructive) {
                    model.mutateActiveRecords { $0.setMark(nil, for: stage.id) }
                    editing = false
                }
                .accessibilityLabel("Remove mark")
                .accessibilityIdentifier("clear-mark-button")
            }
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
