import SwiftUI

// MARK: - Rules (pure, unit tested)

extension Meeting {
    static let defaultTitle = "Supervisor meeting"

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Meeting.defaultTitle : trimmed
    }

    /// Newest first; meetings on the same moment keep a stable order.
    static func newestFirst(_ meetings: [Meeting]) -> [Meeting] {
        meetings.enumerated()
            .sorted { $0.element.date != $1.element.date ? $0.element.date > $1.element.date : $0.offset < $1.offset }
            .map(\.element)
    }
}

extension MeetingAction {
    /// The stage holding the task this action was turned into, if that task
    /// still exists in the project.
    func linkedStage(in project: Project?) -> ProjectStage? {
        guard let taskID, let project else { return nil }
        return project.definition.stages.first { stage in stage.tasks.contains { $0.id == taskID } }
    }

    /// Done follows the linked task once there is one; otherwise the action's own tick.
    func isDone(in project: Project?) -> Bool {
        if let taskID, let project, linkedStage(in: project) != nil {
            return project.isTaskDone(taskID)
        }
        return done
    }
}

extension Project {
    /// Appends a task to a stage, ticked if `done`. Returns false when the
    /// stage no longer exists.
    @discardableResult
    mutating func appendMeetingTask(_ task: ProjectTask, toStage stageID: UUID, done: Bool) -> Bool {
        guard let idx = definition.stages.firstIndex(where: { $0.id == stageID }) else { return false }
        definition.stages[idx].tasks.append(task)
        if done { setTask(task.id, done: true) }
        return true
    }
}

// MARK: - Meetings tab

/// The Meetings tab: dated supervisor meeting notes for the active project, with action items.
struct MeetingsView: View {
    @Environment(ProjectsModel.self) private var model
    @State private var editing: Meeting?
    @State private var isNew = false
    @State private var pendingDelete: Meeting?

    private var meetings: [Meeting] { Meeting.newestFirst(model.activeRecords.meetings) }

    var body: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            macHeader
            #endif
            if model.active == nil {
                emptyState(title: "No project yet",
                           message: "Create a project first, then keep notes from your meetings here.",
                           showsAdd: false)
            } else if meetings.isEmpty {
                emptyState(title: "No meetings yet",
                           message: "Write down what was agreed at each supervisor meeting and tick off the action items. Any action can become a task on a stage.",
                           showsAdd: true)
            } else {
                meetingList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appWindowBackground)
        #if os(iOS)
        .navigationTitle("Meetings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { startNew() } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add Meeting")
                .accessibilityIdentifier("add-meeting-button")
                .disabled(model.active == nil)
            }
        }
        #endif
        .sheet(item: $editing) { meeting in
            MeetingEditorSheet(meeting: meeting, isNew: isNew) { saved in
                save(saved)
            } onDelete: {
                delete(meeting)
            }
        }
        .confirmationDialog(
            "Delete this meeting?",
            isPresented: Binding(get: { pendingDelete != nil },
                                 set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { meeting in
            Button("Delete", role: .destructive) { delete(meeting) }
            Button("Cancel", role: .cancel) {}
        } message: { meeting in
            Text("Notes and action items from \"\(meeting.displayTitle)\" will be removed. Tasks already added to stages stay.")
        }
    }

    private var meetingList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(meetings) { meeting in
                    MeetingCard(
                        meeting: meeting,
                        project: model.active,
                        onEdit: { edit(meeting) },
                        onToggle: { action, done in setAction(action, in: meeting, done: done) },
                        onAddAsTask: { action, stageID in addAsTask(action, in: meeting, stageID: stageID) }
                    )
                    .contextMenu {
                        Button("Edit…") { edit(meeting) }
                        Divider()
                        Button("Delete", role: .destructive) { pendingDelete = meeting }
                    }
                }
            }
            .padding(.horizontal, contentPadding)
            .padding(.top, topPadding)
            .padding(.bottom, contentPadding)
        }
    }

    #if os(macOS)
    private var macHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Meetings")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                if let project = model.active {
                    Text(project.definition.name)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { startNew() } label: {
                Label("Add", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.active == nil)
            .accessibilityIdentifier("add-meeting-button")
        }
        .padding(contentPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    #endif

    private func emptyState(title: String, message: String, showsAdd: Bool) -> some View {
        VStack(spacing: 14) {
            Text(title)
                .font(.title3.bold())
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if showsAdd {
                Button("Add Meeting") { startNew() }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("empty-add-meeting-button")
            }
        }
        .frame(maxWidth: 440)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var contentPadding: CGFloat {
        #if os(macOS)
        return 26
        #else
        return 16
        #endif
    }

    private var topPadding: CGFloat {
        #if os(macOS)
        return 0
        #else
        return 12
        #endif
    }

    // MARK: Actions

    private func startNew() {
        guard model.active != nil else { return }
        isNew = true
        editing = Meeting(date: Date(), title: Meeting.defaultTitle)
    }

    private func edit(_ meeting: Meeting) {
        isNew = false
        editing = meeting
    }

    private func save(_ meeting: Meeting) {
        model.mutateActiveRecords { records in
            if let idx = records.meetings.firstIndex(where: { $0.id == meeting.id }) {
                records.meetings[idx] = meeting
            } else {
                records.meetings.append(meeting)
            }
        }
    }

    private func delete(_ meeting: Meeting) {
        model.mutateActiveRecords { records in
            records.meetings.removeAll { $0.id == meeting.id }
        }
    }

    private func updateAction(_ actionID: UUID, in meetingID: UUID, _ change: (inout MeetingAction) -> Void) {
        model.mutateActiveRecords { records in
            guard let m = records.meetings.firstIndex(where: { $0.id == meetingID }),
                  let a = records.meetings[m].actions.firstIndex(where: { $0.id == actionID })
            else { return }
            change(&records.meetings[m].actions[a])
        }
    }

    /// Ticking a linked action ticks its task too, so the two never disagree.
    private func setAction(_ action: MeetingAction, in meeting: Meeting, done: Bool) {
        if let taskID = action.taskID, action.linkedStage(in: model.active) != nil {
            model.mutateActive { $0.setTask(taskID, done: done) }
        }
        updateAction(action.id, in: meeting.id) { $0.done = done }
    }

    private func addAsTask(_ action: MeetingAction, in meeting: Meeting, stageID: UUID) {
        let task = ProjectTask(title: action.title)
        let done = action.isDone(in: model.active)
        var added = false
        model.mutateActive { project in
            added = project.appendMeetingTask(task, toStage: stageID, done: done)
        }
        guard added else { return }
        updateAction(action.id, in: meeting.id) { $0.taskID = task.id }
    }
}

// MARK: - Meeting card

struct MeetingCard: View {
    let meeting: Meeting
    let project: Project?
    let onEdit: () -> Void
    let onToggle: (MeetingAction, Bool) -> Void
    let onAddAsTask: (MeetingAction, UUID) -> Void

    private var checkboxIndent: CGFloat {
        #if os(macOS)
        return 22
        #else
        return 32
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(meeting.displayTitle)
                        .font(.headline)
                    Text(meeting.date.formatted(date: .complete, time: .omitted))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Edit", action: onEdit)
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Edit \(meeting.displayTitle)")
                    .accessibilityIdentifier("edit-meeting-button")
            }

            // Plain text, not an editor: editing happens in the sheet, which
            // keeps a long list of meetings cheap to scroll.
            if !meeting.notes.isEmpty {
                Text(meeting.notes)
                    .font(.body)
                    .lineLimit(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !meeting.actions.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("Action items")
                    ForEach(meeting.actions) { action in
                        actionRow(action)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private func actionRow(_ action: MeetingAction) -> some View {
        let done = action.isDone(in: project)
        let linked = action.linkedStage(in: project)
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(get: { done }, set: { onToggle(action, $0) })) {
                Text(action.title)
                    .strikethrough(done)
                    .foregroundStyle(done ? .secondary : .primary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .checkboxToggleStyle()
            .accessibilityIdentifier("meeting-action-toggle")

            Group {
                if let linked {
                    Text("Task in \(linked.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let stages = project?.definition.stages, !stages.isEmpty {
                    Menu {
                        Section("Add to stage") {
                            ForEach(stages) { stage in
                                Button(stage.title) { onAddAsTask(action, stage.id) }
                            }
                        }
                    } label: {
                        Text("Add as Task")
                            .font(.caption.weight(.medium))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityIdentifier("add-action-as-task-button")
                }
            }
            .padding(.leading, checkboxIndent)
        }
    }
}

// MARK: - Editor

struct MeetingEditorSheet: View {
    @State private var draft: Meeting
    let isNew: Bool
    let onSave: (Meeting) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var newAction = ""
    @State private var confirmDelete = false

    init(meeting: Meeting, isNew: Bool,
         onSave: @escaping (Meeting) -> Void, onDelete: @escaping () -> Void) {
        _draft = State(initialValue: meeting)
        self.isNew = isNew
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $draft.title)
                        .accessibilityIdentifier("meeting-title-field")
                    DatePicker("Date", selection: $draft.date, displayedComponents: .date)
                        .accessibilityIdentifier("meeting-date-picker")
                }
                Section("Notes") {
                    TextField("What was discussed and agreed", text: $draft.notes, axis: .vertical)
                        .lineLimit(4...14)
                        .accessibilityIdentifier("meeting-notes-field")
                }
                Section("Action items") {
                    ForEach($draft.actions) { $action in
                        HStack {
                            TextField("Action", text: $action.title, axis: .vertical)
                            Button {
                                draft.actions.removeAll { $0.id == action.id }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove action \(action.title)")
                        }
                    }
                    HStack {
                        TextField("New action item", text: $newAction)
                            .onSubmit(addAction)
                            .accessibilityIdentifier("meeting-action-field")
                        Button("Add", action: addAction)
                            .buttonStyle(.borderless)
                            .disabled(newAction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("add-meeting-action-button")
                    }
                }
                if !isNew {
                    Section {
                        Button("Delete Meeting", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "New Meeting" : "Meeting")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save") { commit() }
                        .accessibilityIdentifier("save-meeting-button")
                }
            }
            .confirmationDialog("Delete this meeting?", isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    onDelete()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
            .keyboardDismissToolbar()
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 540)
        #endif
    }

    private func addAction() {
        let title = newAction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        draft.actions.append(MeetingAction(title: title))
        newAction = ""
    }

    private func commit() {
        var saved = draft
        // An action typed but not yet added still counts.
        let pending = newAction.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pending.isEmpty { saved.actions.append(MeetingAction(title: pending)) }
        saved.title = saved.displayTitle
        for i in saved.actions.indices {
            saved.actions[i].title = saved.actions[i].title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        saved.actions.removeAll { $0.title.isEmpty }
        onSave(saved)
        dismiss()
    }
}
