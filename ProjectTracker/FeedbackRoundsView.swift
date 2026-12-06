import SwiftUI

/// Every feedback round for one stage, with editable dates, a note per round
/// and delete. Changes are kept in a draft and written when the person taps Done.
struct FeedbackRoundsView: View {
    @Environment(ProjectsModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let stage: ProjectStage

    @State private var rounds: [FeedbackRound] = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                if rounds.isEmpty {
                    Section {
                        Text("No feedback rounds yet.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(Array(rounds.enumerated()), id: \.element.id) { index, round in
                    roundSection(index: index, round: round)
                }
                Section {
                    Button("Start a new round") {
                        rounds.append(FeedbackRound(stageID: stage.id, sentAt: Date()))
                    }
                    .accessibilityIdentifier("feedback-new-round-button")
                } footer: {
                    Text("A round starts when you send work for feedback. Mark when feedback comes back and when you've finished revising.")
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .navigationTitle("Feedback")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .accessibilityIdentifier("feedback-rounds-done-button")
                }
            }
            .keyboardDismissToolbar()
        }
        .onAppear(perform: load)
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    private func roundSection(index: Int, round: FeedbackRound) -> some View {
        Section {
            DatePicker("Sent", selection: sentBinding(round.id), displayedComponents: .date)

            Toggle("Feedback received", isOn: receivedOnBinding(round.id))
            if round.receivedAt != nil {
                DatePicker("Received", selection: receivedBinding(round.id),
                           in: Calendar.current.startOfDay(for: round.sentAt)...,
                           displayedComponents: .date)
            }

            if round.receivedAt != nil {
                Toggle("Revised", isOn: revisedOnBinding(round.id))
                if round.revisedAt != nil {
                    DatePicker("Revised on", selection: revisedBinding(round.id),
                               in: Calendar.current.startOfDay(for: round.receivedAt ?? round.sentAt)...,
                               displayedComponents: .date)
                }
            }

            TextField("What the feedback was (optional)", text: noteBinding(round.id), axis: .vertical)
                .lineLimit(2...6)

            Button("Delete Round", role: .destructive) {
                rounds.removeAll { $0.id == round.id }
            }
        } header: {
            Text("Round \(index + 1)")
        } footer: {
            if let text = durations(round) { Text(text) }
        }
    }

    private func durations(_ round: FeedbackRound) -> String? {
        var parts: [String] = []
        if let turnaround = FeedbackMath.turnaroundDays(round) {
            parts.append("Feedback took \(FeedbackMath.dayCount(turnaround))")
        } else if let waiting = FeedbackMath.waitingDays(round, today: Date()), waiting > 0 {
            parts.append("Waiting \(FeedbackMath.dayCount(waiting)) so far")
        }
        if let revision = FeedbackMath.revisionDays(round) {
            parts.append("revising took \(FeedbackMath.dayCount(revision))")
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: ", ") + "."
    }

    // MARK: Bindings into the draft

    private func index(of id: UUID) -> Int? { rounds.firstIndex { $0.id == id } }

    private func sentBinding(_ id: UUID) -> Binding<Date> {
        Binding(
            get: { index(of: id).map { rounds[$0].sentAt } ?? Date() },
            set: { newValue in
                guard let i = index(of: id) else { return }
                rounds[i].sentAt = newValue
                rounds[i] = FeedbackMath.normalized(rounds[i], keepingNote: true)
            }
        )
    }

    private func receivedOnBinding(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { index(of: id).map { rounds[$0].receivedAt != nil } ?? false },
            set: { on in
                guard let i = index(of: id) else { return }
                if on {
                    rounds[i].receivedAt = max(Date(), rounds[i].sentAt)
                } else {
                    rounds[i].receivedAt = nil
                    rounds[i].revisedAt = nil
                }
            }
        )
    }

    private func receivedBinding(_ id: UUID) -> Binding<Date> {
        Binding(
            get: { index(of: id).flatMap { rounds[$0].receivedAt } ?? Date() },
            set: { newValue in
                guard let i = index(of: id) else { return }
                rounds[i].receivedAt = newValue
                rounds[i] = FeedbackMath.normalized(rounds[i], keepingNote: true)
            }
        )
    }

    private func revisedOnBinding(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { index(of: id).map { rounds[$0].revisedAt != nil } ?? false },
            set: { on in
                guard let i = index(of: id) else { return }
                rounds[i].revisedAt = on ? max(Date(), rounds[i].receivedAt ?? rounds[i].sentAt) : nil
            }
        )
    }

    private func revisedBinding(_ id: UUID) -> Binding<Date> {
        Binding(
            get: { index(of: id).flatMap { rounds[$0].revisedAt } ?? Date() },
            set: { newValue in
                guard let i = index(of: id) else { return }
                rounds[i].revisedAt = newValue
                rounds[i] = FeedbackMath.normalized(rounds[i], keepingNote: true)
            }
        )
    }

    private func noteBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { index(of: id).map { rounds[$0].note } ?? "" },
            set: { newValue in
                guard let i = index(of: id) else { return }
                rounds[i].note = newValue
            }
        )
    }

    // MARK: Load and save

    private func load() {
        guard !loaded else { return }
        loaded = true
        rounds = model.activeRecords.feedbackRounds(for: stage.id)
    }

    private func save() {
        let edited = rounds.map { FeedbackMath.normalized($0) }
        model.mutateActiveRecords { records in
            records.feedback.removeAll { $0.stageID == stage.id }
            records.feedback.append(contentsOf: edited)
        }
        dismiss()
    }
}
