import SwiftUI

// MARK: - Submission rules

extension SubmissionStatus {
    /// A decision from the venue, which is dated by `decisionAt`.
    var isDecision: Bool {
        switch self {
        case .revisions, .accepted, .rejected: return true
        case .draft, .submitted, .underReview: return false
        }
    }

    var tint: Color? {
        switch self {
        case .draft:       return nil
        case .submitted:   return .blue
        case .underReview: return .orange
        case .revisions:   return .purple
        case .accepted:    return .green
        case .rejected:    return .red
        }
    }
}

extension Submission {
    /// Changes the status and, when it moves to Submitted or to a decision,
    /// fills the matching date with `today` if it is still empty.
    mutating func setStatus(_ newStatus: SubmissionStatus, today: Date = Date()) {
        status = newStatus
        if newStatus == .submitted && submittedAt == nil { submittedAt = today }
        if newStatus.isDecision && decisionAt == nil { decisionAt = today }
    }

    /// The date that matters most right now, with a word saying what it is.
    var keyDate: (label: String, date: Date)? {
        if status.isDecision, let decisionAt { return ("Decision", decisionAt) }
        if let submittedAt { return ("Submitted", submittedAt) }
        return nil
    }
}

// MARK: - Submissions list (Library tab, second segment)

/// Papers or reports for the active project, tracked from draft to decision.
struct SubmissionsView: View {
    @Environment(ProjectsModel.self) private var model
    /// Set by the Library toolbar or header to add a submission.
    @Binding var addRequested: Bool
    @State private var editing: Submission?
    @State private var isNew = false
    @State private var pendingDelete: Submission?

    private var submissions: [Submission] { model.activeRecords.submissions }

    var body: some View {
        Group {
            if model.active == nil {
                emptyState(title: "No project yet",
                           message: "Create a project first, then track its submissions here.",
                           showsAdd: false)
            } else if submissions.isEmpty {
                emptyState(title: "No submissions yet",
                           message: "Track a paper or report from draft to decision: where it went, its status and the key dates.",
                           showsAdd: true)
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: addRequested) { _, requested in
            guard requested else { return }
            addRequested = false
            startNew()
        }
        .sheet(item: $editing) { submission in
            SubmissionEditorSheet(submission: submission, isNew: isNew) { saved in
                save(saved)
            } onDelete: {
                delete(submission)
            }
        }
        .confirmationDialog(
            "Delete this submission?",
            isPresented: Binding(get: { pendingDelete != nil },
                                 set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { submission in
            Button("Delete", role: .destructive) { delete(submission) }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var list: some View {
        #if os(iOS)
        List {
            rows
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        #else
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                rows
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 26)
        }
        #endif
    }

    @ViewBuilder
    private var rows: some View {
        ForEach(submissions) { submission in
            Button { edit(submission) } label: {
                SubmissionRow(submission: submission)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("submission-row")
            .contextMenu {
                Picker("Status", selection: statusBinding(for: submission)) {
                    ForEach(SubmissionStatus.allCases) { Text($0.label).tag($0) }
                }
                Button("Edit…") { edit(submission) }
                Divider()
                Button("Delete", role: .destructive) { pendingDelete = submission }
            }
            #if os(iOS)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) { pendingDelete = submission } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            #endif
        }
    }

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
                Button("Add Submission") { startNew() }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("empty-add-submission-button")
            }
        }
        .frame(maxWidth: 420)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Actions

    private func startNew() {
        guard model.active != nil else { return }
        isNew = true
        editing = Submission()
    }

    private func edit(_ submission: Submission) {
        isNew = false
        editing = submission
    }

    private func save(_ submission: Submission) {
        model.mutateActiveRecords { records in
            if let idx = records.submissions.firstIndex(where: { $0.id == submission.id }) {
                records.submissions[idx] = submission
            } else {
                records.submissions.insert(submission, at: 0)
            }
        }
    }

    private func delete(_ submission: Submission) {
        model.mutateActiveRecords { records in
            records.submissions.removeAll { $0.id == submission.id }
        }
    }

    private func statusBinding(for submission: Submission) -> Binding<SubmissionStatus> {
        Binding(
            get: { submission.status },
            set: { newStatus in
                var updated = submission
                updated.setStatus(newStatus)
                save(updated)
            }
        )
    }
}

// MARK: - Row

struct SubmissionRow: View {
    let submission: Submission

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(submission.title.isEmpty ? "Untitled submission" : submission.title)
                    .font(.headline)
                    .foregroundStyle(submission.title.isEmpty ? .secondary : .primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                TagCapsule(text: submission.status.label, tint: submission.status.tint)
                    .fixedSize()
            }
            if !submission.venue.isEmpty {
                Text(submission.venue)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let key = submission.keyDate {
                Text("\(key.label) \(key.date.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Not submitted yet")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .card()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Editor

struct SubmissionEditorSheet: View {
    @State private var draft: Submission
    let isNew: Bool
    let onSave: (Submission) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    init(submission: Submission, isNew: Bool,
         onSave: @escaping (Submission) -> Void, onDelete: @escaping () -> Void) {
        _draft = State(initialValue: submission)
        self.isNew = isNew
        self.onSave = onSave
        self.onDelete = onDelete
    }

    private var statusBinding: Binding<SubmissionStatus> {
        Binding(get: { draft.status }, set: { draft.setStatus($0) })
    }

    private func dateToggle(_ date: Binding<Date?>) -> Binding<Bool> {
        Binding(get: { date.wrappedValue != nil },
                set: { date.wrappedValue = $0 ? (date.wrappedValue ?? Date()) : nil })
    }

    private func dateValue(_ date: Binding<Date?>) -> Binding<Date> {
        Binding(get: { date.wrappedValue ?? Date() }, set: { date.wrappedValue = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $draft.title, axis: .vertical)
                        .accessibilityIdentifier("submission-title-field")
                    TextField("Venue, such as a journal or conference", text: $draft.venue, axis: .vertical)
                        .accessibilityIdentifier("submission-venue-field")
                    Picker("Status", selection: statusBinding) {
                        ForEach(SubmissionStatus.allCases) { Text($0.label).tag($0) }
                    }
                    .accessibilityIdentifier("submission-status-picker")
                }
                Section("Dates") {
                    Toggle("Submitted", isOn: dateToggle($draft.submittedAt))
                    if draft.submittedAt != nil {
                        DatePicker("Submitted on", selection: dateValue($draft.submittedAt),
                                   displayedComponents: .date)
                    }
                    Toggle("Decision", isOn: dateToggle($draft.decisionAt))
                    if draft.decisionAt != nil {
                        DatePicker("Decision on", selection: dateValue($draft.decisionAt),
                                   displayedComponents: .date)
                    }
                }
                Section("Link") {
                    TextField("https://…", text: $draft.link)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                }
                Section("Notes") {
                    TextField("Reviewer comments, word limits, anything to remember", text: $draft.notes,
                              axis: .vertical)
                        .lineLimit(3...10)
                }
                if !isNew {
                    Section {
                        Button("Delete Submission", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "New Submission" : "Submission")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save") {
                        var saved = draft
                        saved.title = saved.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        saved.venue = saved.venue.trimmingCharacters(in: .whitespacesAndNewlines)
                        saved.link = saved.link.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(saved)
                        dismiss()
                    }
                    .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("save-submission-button")
                }
            }
            .confirmationDialog("Delete this submission?", isPresented: $confirmDelete,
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
        .frame(minWidth: 440, minHeight: 520)
        #endif
    }
}
