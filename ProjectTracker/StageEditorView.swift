import SwiftUI

/// The editable list of stages. Lives inside a NavigationStack supplied by
/// the caller, so the paste-a-deadline-list flow can reuse it as a second
/// step and the stage editor sheet can wrap it directly.
struct StageListEditor: View {
    @Binding var stages: [ProjectStage]
    /// Optional note per stage, e.g. what an update changed ("Moved from 2 Jul").
    var notes: [UUID: String] = [:]
    /// Due times ("HH:mm") per stage. When nil the editor offers no time,
    /// for example while drafting stages for a project that doesn't exist yet.
    var dueTimes: Binding<[UUID: String]>? = nil

    /// Empty task titles are dropped; blank stage titles get a placeholder.
    static func cleaned(_ stages: [ProjectStage]) -> [ProjectStage] {
        stages.map { stage in
            var copy = stage
            copy.title = stage.title.trimmingCharacters(in: .whitespaces)
            if copy.title.isEmpty { copy.title = "Untitled stage" }
            copy.tasks = stage.tasks.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
            return copy
        }
    }

    /// Every stage needs at least one task, and there must be a stage.
    static func isValid(_ stages: [ProjectStage]) -> Bool {
        let c = cleaned(stages)
        return !c.isEmpty && c.allSatisfy { !$0.tasks.isEmpty }
    }

    var body: some View {
        List {
            Section {
                ForEach($stages) { $stage in
                    NavigationLink {
                        StageDetailEditor(stage: $stage, dueTime: dueTimeBinding(for: stage.id))
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stage.title.isEmpty ? "Untitled stage" : stage.title)
                            Text(subtitle(for: stage))
                                .font(.caption)
                                .foregroundStyle(stage.tasks.isEmpty ? .red : .secondary)
                            if let note = notes[stage.id] {
                                Text(note)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(note == StageUpdater.notInPasteNote ? Color.orange : Color.accentColor)
                            }
                        }
                    }
                    .contextMenu {
                        Button(role: .destructive) {
                            stages.removeAll { $0.id == stage.id }
                        } label: {
                            Label("Delete Stage", systemImage: "trash")
                        }
                    }
                }
                .onMove { stages.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { stages.remove(atOffsets: $0) }

                Button {
                    stages.append(ProjectStage(title: "", tasks: [ProjectTask(title: "")]))
                } label: {
                    Label("Add Stage", systemImage: "plus")
                }
                .accessibilityIdentifier("add-stage-button")
            } footer: {
                Text("Drag to reorder. Every stage needs at least one task. Ticked tasks keep their progress when renamed or moved.")
            }
        }
    }

    private func dueTimeBinding(for id: UUID) -> Binding<String?>? {
        guard let dueTimes else { return nil }
        return Binding(get: { dueTimes.wrappedValue[id] },
                       set: { dueTimes.wrappedValue[id] = $0 })
    }

    private func subtitle(for stage: ProjectStage) -> String {
        var parts: [String] = []
        parts.append(stage.tasks.isEmpty ? "No tasks yet" : "\(stage.tasks.count) task\(stage.tasks.count == 1 ? "" : "s")")
        if let d = stage.deadlineDate {
            var text = d.formatted(date: .abbreviated, time: .omitted)
            if let time = dueTimes?.wrappedValue[stage.id],
               let at = DueTimeFormat.date(from: time, on: d) {
                text += ", \(at.formatted(date: .omitted, time: .shortened))"
            }
            parts.append(text)
        }
        if let w = stage.weight { parts.append(w) }
        return parts.joined(separator: " · ")
    }
}

/// Add, rename, reorder and delete stages and tasks by hand. Edits a copy
/// and hands the result back on Done; ids are kept, so progress survives.
struct StageEditorView: View {
    @State private var stages: [ProjectStage]
    let onSave: ([ProjectStage]) -> Void
    @Environment(\.dismiss) private var dismiss
    /// Due times are kept in the project's records. Optional so the editor
    /// still works (without times) where the model isn't in the environment.
    @Environment(ProjectsModel.self) private var model: ProjectsModel?
    @State private var dueTimes: [UUID: String] = [:]
    @State private var originalIDs: [UUID]

    init(stages: [ProjectStage], onSave: @escaping ([ProjectStage]) -> Void) {
        _stages = State(initialValue: stages)
        _originalIDs = State(initialValue: stages.map(\.id))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            StageListEditor(stages: $stages, dueTimes: model == nil ? nil : $dueTimes)
                .navigationTitle("Edit Stages")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    #if os(iOS)
                    ToolbarItem(placement: .topBarTrailing) { EditButton() }
                    #endif
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            let cleaned = StageListEditor.cleaned(stages)
                            onSave(cleaned)
                            saveDueTimes(for: cleaned)
                            dismiss()
                        }
                        .disabled(!StageListEditor.isValid(stages))
                        .accessibilityIdentifier("save-stages-button")
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 620)
        #endif
        .onAppear {
            guard let model else { return }
            let records = model.activeRecords
            for id in originalIDs {
                if let time = records.dueTime(for: id) { dueTimes[id] = time }
            }
        }
    }

    /// Times only make sense with a deadline; deleted stages lose theirs.
    private func saveDueTimes(for saved: [ProjectStage]) {
        guard let model else { return }
        model.mutateActiveRecords { records in
            for id in originalIDs where !saved.contains(where: { $0.id == id }) {
                records.setDueTime(nil, for: id)
            }
            for stage in saved {
                records.setDueTime(stage.deadlineDate == nil ? nil : dueTimes[stage.id], for: stage.id)
            }
        }
    }
}

// MARK: - One stage

/// Edits a single stage from its card: title, deadline, weighting, tasks.
/// Ids are kept, so ticked tasks stay ticked.
struct SingleStageEditorView: View {
    @State private var stage: ProjectStage
    let onSave: (ProjectStage) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    /// Optional for the same reason as in `StageEditorView`.
    @Environment(ProjectsModel.self) private var model: ProjectsModel?
    @State private var dueTime: String?

    init(stage: ProjectStage, onSave: @escaping (ProjectStage) -> Void, onDelete: @escaping () -> Void) {
        _stage = State(initialValue: stage)
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var body: some View {
        NavigationStack {
            StageDetailEditor(stage: $stage, dueTime: model == nil ? nil : $dueTime, onDelete: {
                dismiss()
                onDelete()
            })
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let cleaned = StageListEditor.cleaned([stage]).first {
                            onSave(cleaned)
                            let time = cleaned.deadlineDate == nil ? nil : dueTime
                            model?.mutateActiveRecords { $0.setDueTime(time, for: cleaned.id) }
                        }
                        dismiss()
                    }
                    .disabled(!StageListEditor.isValid([stage]))
                    .accessibilityIdentifier("save-stage-button")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 520)
        #endif
        .onAppear {
            if let model { dueTime = model.activeRecords.dueTime(for: stage.id) }
        }
    }
}

struct StageDetailEditor: View {
    @Binding var stage: ProjectStage
    /// Optional due time ("HH:mm"). The time control only shows when this is set.
    var dueTime: Binding<String?>? = nil
    /// Shows a "Delete Stage" button at the bottom when set.
    var onDelete: (() -> Void)? = nil
    @State private var hasDeadline: Bool
    @State private var deadline: Date
    @State private var weight: String
    @State private var confirmDelete = false

    init(stage: Binding<ProjectStage>, dueTime: Binding<String?>? = nil, onDelete: (() -> Void)? = nil) {
        _stage = stage
        self.dueTime = dueTime
        self.onDelete = onDelete
        _hasDeadline = State(initialValue: stage.wrappedValue.deadlineDate != nil)
        _deadline = State(initialValue: stage.wrappedValue.deadlineDate ?? Date())
        _weight = State(initialValue: stage.wrappedValue.weight ?? "")
    }

    var body: some View {
        Form {
            Section("Stage") {
                TextField("Title", text: $stage.title)
                Toggle("Has a deadline", isOn: $hasDeadline)
                if hasDeadline {
                    DatePicker("Deadline", selection: $deadline, displayedComponents: .date)
                    if let dueTime {
                        Toggle("Due at a set time", isOn: hasTimeBinding(dueTime))
                            .accessibilityIdentifier("due-time-toggle")
                        if dueTime.wrappedValue != nil {
                            DatePicker("Time", selection: timeBinding(dueTime), displayedComponents: .hourAndMinute)
                                .accessibilityIdentifier("due-time-picker")
                        }
                    }
                }
                TextField("Weighting, e.g. 15% (optional)", text: $weight)
            }

            Section {
                ForEach($stage.tasks) { $task in
                    HStack {
                        TextField("Task", text: $task.title)
                        Button(role: .destructive) {
                            stage.tasks.removeAll { $0.id == task.id }
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Delete task")
                    }
                }
                .onMove { stage.tasks.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { stage.tasks.remove(atOffsets: $0) }

                Button {
                    stage.tasks.append(ProjectTask(title: ""))
                } label: {
                    Label("Add Task", systemImage: "plus")
                }
            } header: {
                Text("Tasks")
            } footer: {
                Text("A stage counts as done when every task is ticked. Keep tasks short and specific.")
            }

            if onDelete != nil {
                Section {
                    Button("Delete Stage", role: .destructive) { confirmDelete = true }
                        .accessibilityIdentifier("delete-stage-button")
                }
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .confirmationDialog("Delete \"\(stage.title.isEmpty ? "this stage" : stage.title)\"?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Stage", role: .destructive) { onDelete?() }
        } message: {
            Text("Its tasks and ticks are removed. Notes and PDFs stay in iCloud Drive.")
        }
        .navigationTitle(stage.title.isEmpty ? "Stage" : stage.title)
        .onChange(of: hasDeadline) { _, on in
            stage.deadline = on ? Self.string(from: deadline) : nil
            if !on { dueTime?.wrappedValue = nil }
        }
        .onChange(of: deadline) { _, date in
            if hasDeadline { stage.deadline = Self.string(from: date) }
        }
        .onChange(of: weight) { _, text in
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            stage.weight = trimmed.isEmpty ? nil : trimmed
        }
    }

    private func hasTimeBinding(_ dueTime: Binding<String?>) -> Binding<Bool> {
        Binding(get: { dueTime.wrappedValue != nil },
                set: { on in dueTime.wrappedValue = on ? (dueTime.wrappedValue ?? DueTimeFormat.defaultTime) : nil })
    }

    private func timeBinding(_ dueTime: Binding<String?>) -> Binding<Date> {
        Binding(get: { DueTimeFormat.date(from: dueTime.wrappedValue ?? DueTimeFormat.defaultTime, on: deadline) ?? deadline },
                set: { dueTime.wrappedValue = DueTimeFormat.string(from: $0) })
    }

    private static func string(from date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }
}

// MARK: - Due time format

/// Due times are stored as "HH:mm" (24 hour) in `ProjectRecords.dueTimes`.
enum DueTimeFormat {
    static let defaultTime = "12:00"

    static func string(from date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// The time applied to `day`; nil when the text isn't a valid "HH:mm".
    static func date(from time: String, on day: Date) -> Date? {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }
}
