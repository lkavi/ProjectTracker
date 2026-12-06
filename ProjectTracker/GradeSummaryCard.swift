import SwiftUI

/// Running weighted grade for the project, shown under the next-up card on the Stages tab.
/// Shows nothing unless at least one stage has a weight that can be read.
struct GradeSummaryCard: View {
    @Environment(ProjectsModel.self) private var model
    let project: Project
    @State private var showGrades = false

    private var summary: GradeMath.Summary? {
        GradeMath.summary(for: project, records: model.records(for: project.id))
    }

    var body: some View {
        if let summary {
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Grades")
                    .font(.appLabel)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 16) { figures(summary) }
                VStack(alignment: .leading, spacing: 4) { figures(summary) }
            }

            Text(summary.sentence)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            if summary.isRelative {
                Text("Worked out of \(GradeMath.format(summary.totalWeight)) because the weights don't add up to 100%.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func figures(_ summary: GradeMath.Summary) -> some View {
        if let average = summary.averageSoFar {
            figure(GradeMath.format(average), "so far")
        } else {
            figure("No marks", "yet")
        }
        figure(GradeMath.format(summary.markedShare), "of the weight marked")
        if let target = summary.target {
            figure(GradeMath.format(target), "target")
        }
    }

    private func figure(_ value: String, _ caption: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
