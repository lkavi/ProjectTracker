import SwiftUI

/// Feedback and revision rounds for a stage, on its card.
///
/// One line for the latest round plus one button for its next step. Editing
/// dates and notes happens in `FeedbackRoundsView`.
struct StageFeedbackRow: View {
    @Environment(ProjectsModel.self) private var model
    let stage: ProjectStage

    @State private var showRounds = false

    var body: some View {
        let rounds = model.activeRecords.feedbackRounds(for: stage.id)
        Group {
            if let latest = rounds.last {
                filled(rounds: rounds, latest: latest)
            } else {
                Button("Log feedback round") { startRound() }
                    .font(.caption)
                    .buttonStyle(.borderless)
                    .accessibilityHint("Records that you sent this stage for feedback today")
                    .accessibilityIdentifier("log-feedback-button")
            }
        }
        .sheet(isPresented: $showRounds) {
            FeedbackRoundsView(stage: stage)
        }
    }

    private func filled(rounds: [FeedbackRound], latest: FeedbackRound) -> some View {
        let step = FeedbackMath.step(of: latest)
        let line = FeedbackMath.statusLine(rounds: rounds, today: Date())

        let summary = Button { showRounds = true } label: {
            Text(line)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Feedback: \(line)")
        .accessibilityHint("Shows all feedback rounds for this stage")
        .accessibilityIdentifier("feedback-rounds-open-button")

        let next = Button(step.nextActionTitle) { advance(latest, step: step) }
            .font(.caption)
            .buttonStyle(.borderless)
            .accessibilityIdentifier("feedback-next-step-button")

        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                summary
                Spacer(minLength: 4)
                next.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                summary
                next
            }
        }
        .padding(.top, 2)
    }

    private func startRound() {
        model.mutateActiveRecords { records in
            records.feedback.append(FeedbackRound(stageID: stage.id, sentAt: Date()))
        }
    }

    private func advance(_ round: FeedbackRound, step: FeedbackStep) {
        if step == .revised {
            startRound()
            return
        }
        model.mutateActiveRecords { records in
            guard let i = records.feedback.firstIndex(where: { $0.id == round.id }) else { return }
            FeedbackMath.advance(&records.feedback[i], on: Date())
        }
    }
}
