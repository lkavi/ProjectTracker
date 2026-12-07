import SwiftUI

/// Points scored so far out of the points marked, shown under the next-up card
/// on the Stages tab. Shows nothing until at least one stage has a mark.
struct GradeSummaryCard: View {
    @Environment(ProjectsModel.self) private var model
    let project: Project
    @State private var showGrades = false

    private var summary: GradeMath.Summary? {
        GradeMath.summary(for: project, records: model.records(for: project.id))
    }

    var body: some View {
        if let summary, summary.hasMarks {
            Button { showGrades = true } label: {
                content(summary)
            }
            .buttonStyle(.plain)
            .card()
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens your grades")
            .accessibilityIdentifier("grade-summary-card")
            .onAppear { if UITestSupport.scene == "grades" { showGrades = true } }
            .sheet(isPresented: $showGrades) {
                GradesView(projectID: project.id)
                    .environment(model)
            }
        }
    }

    private func content(_ summary: GradeMath.Summary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Grade")
                    .font(.appLabel)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(summary.scoreText ?? "")
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .accessibilityLabel(summary.scoreSpoken ?? "")
                Text("scored so far, out of 100")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: min(summary.secured, 100), total: 100)
                .accessibilityHidden(true)

            if summary.target != nil {
                Text(summary.sentence)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
