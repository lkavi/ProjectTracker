import SwiftUI

/// Every weighted stage with its mark, the overall figures and the target.
/// Opened from the grade summary card on the Stages tab.
struct GradesView: View {
    @Environment(ProjectsModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID

    private static let quickTargets: [Double] = [40, 50, 60, 70]

    private var project: Project? { model.projects.first { $0.id == projectID } }
    private var records: ProjectRecords { model.records(for: projectID) }
    private var summary: GradeMath.Summary? {
        project.flatMap { GradeMath.summary(for: $0, records: records) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let summary {
                    form(summary)
                } else {
                    ContentUnavailableView("No weighted stages",
                                           systemImage: "percent",
                                           description: Text("Give a stage a weighting, such as 20%, in its editor to track grades."))
                }
            }
            .navigationTitle("Grades")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("grades-done-button")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 560, minHeight: 560, idealHeight: 680)
        #endif
    }

    private func form(_ summary: GradeMath.Summary) -> some View {
        Form {
            Section("Overall") {
                LabeledContent("Average so far") {
                    Text(summary.averageSoFar.map { GradeMath.format($0) } ?? "No marks yet")
                        .monospacedDigit()
                }
                LabeledContent("Weight marked") {
                    Text("\(GradeMath.format(summary.markedShare)) of the total")
                        .monospacedDigit()
                }
                if summary.hasMarks {
                    LabeledContent("Secured so far") {
                        Text(GradeMath.format(summary.secured))
                            .monospacedDigit()
                    }
                }
                Text(summary.sentence)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("grade-sentence")
                if let note = summary.weightNote {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section {
                PercentField(title: "Target",
                             prompt: "e.g. 70",
                             value: records.gradeTarget,
                             identifier: "grade-target-field") { newValue in
                    model.mutateRecords(projectID) { $0.gradeTarget = newValue }
                }
                HStack(spacing: 8) {
                    ForEach(Self.quickTargets, id: \.self) { value in
                        let selected = records.gradeTarget == value
                        Button {
                            model.mutateRecords(projectID) { $0.gradeTarget = value }
                        } label: {
                            Text(GradeMath.format(value))
                                .font(.subheadline.weight(selected ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(selected ? Color.accentColor : nil)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("grade-target-\(Int(value))")
                    }
                }
                if records.gradeTarget != nil {
                    Button("Clear Target", role: .destructive) {
                        model.mutateRecords(projectID) { $0.gradeTarget = nil }
                    }
                    .accessibilityIdentifier("clear-grade-target-button")
                }
            } header: {
                Text("Target")
            } footer: {
                Text("The overall grade you are aiming for.")
            }

            Section {
                ForEach(summary.items, id: \.stage.id) { item in
                    PercentField(title: item.stage.title,
                                 subtitle: "Worth \(GradeMath.format(item.weight))",
                                 prompt: "Mark",
                                 value: item.mark,
                                 identifier: "grade-mark-field") { newValue in
                        model.mutateRecords(projectID) { $0.setMark(newValue, for: item.stage.id) }
                    }
                }
            } header: {
                Text("Weighted stages")
            } footer: {
                Text("Enter each mark as a percentage. Leave it empty until the mark is back.")
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
    }
}

/// A labelled percentage field that saves as you type. Empty clears the
/// value; text that isn't a number from 0 to 100 is left unsaved.
private struct PercentField: View {
    let title: String
    var subtitle: String? = nil
    let prompt: String
    let value: Double?
    let identifier: String
    let onChange: (Double?) -> Void

    @State private var text = ""
    @State private var loaded = false

    private var isInvalid: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && GradeMath.percent(from: trimmed) == nil
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if isInvalid {
                    Text("Enter a number from 0 to 100")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                TextField(prompt, text: $text)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 70)
                    .labelsHidden()
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .accessibilityLabel(subtitle == nil ? title : "Mark for \(title)")
                    .accessibilityIdentifier(identifier)
                Text("%")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            text = Self.text(for: value)
        }
        .onChange(of: text) { _, newText in
            let trimmed = newText.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if value != nil { onChange(nil) }
            } else if let parsed = GradeMath.percent(from: trimmed), parsed != value {
                onChange(parsed)
            }
        }
        .onChange(of: value) { _, newValue in
            // Follow changes made elsewhere (quick picks, clear) without
            // rewriting what is being typed.
            let current = GradeMath.percent(from: text.trimmingCharacters(in: .whitespaces))
            if current != newValue { text = Self.text(for: newValue) }
        }
    }

    private static func text(for value: Double?) -> String {
        guard let value else { return "" }
        return value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never))
    }
}
