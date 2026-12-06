import SwiftUI

/// The Overview tab: what is due this week across every project, and the active project's timeline.
struct OverviewView: View {
    @Environment(ProjectsModel.self) private var model
    @State private var bufferDays: Int = ProgressStore.loadBufferDays()
    @State private var today = Date()

    var body: some View {
        Group {
            if model.projects.isEmpty {
                emptyState
            } else {
                content
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.appWindowBackground)
        #if os(iOS)
        .navigationTitle("Overview")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            bufferDays = ProgressStore.loadBufferDays()
            today = Date()
        }
    }

    // MARK: Content

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                #if os(macOS)
                Text("Overview")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                #endif

                ThisWeekSection(daysEarly: bufferDays, today: today)

                if let project = model.active {
                    timelineSection(project)
                        .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(platformPadding)
        }
    }

    private func timelineSection(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle("Timeline")
                Spacer(minLength: 8)
                if model.projects.count > 1 {
                    projectPicker(project)
                } else {
                    Text(project.definition.name)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            StageTimelineChart(project: project, daysEarly: bufferDays, today: today)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timeline-section")
    }

    private func projectPicker(_ project: Project) -> some View {
        Menu {
            ForEach(model.projects) { p in
                Button {
                    model.setActive(p.id)
                } label: {
                    if p.id == project.id {
                        Label(p.definition.name, systemImage: "checkmark")
                    } else {
                        Text(p.definition.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(project.definition.name)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.footnote)
        }
        .fixedSize()
        .accessibilityLabel("Timeline project, \(project.definition.name)")
        .accessibilityIdentifier("timeline-project-picker")
    }

    // MARK: Empty state

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 16) {
            #if os(macOS)
            Text("Overview")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            #endif
            VStack(spacing: 8) {
                Text("No projects yet")
                    .font(.title3.bold())
                Text("Once you add a project on the Stages tab, this page shows what is due this week and a timeline of its stages.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
            .padding(.top, 28)
            .accessibilityIdentifier("overview-empty")
        }
        .padding(platformPadding)
    }

    // MARK: Metrics (match the Stages tab)

    private var platformPadding: CGFloat {
        #if os(macOS)
        return 26
        #else
        return 16
        #endif
    }

    private var sectionSpacing: CGFloat {
        #if os(macOS)
        return 16
        #else
        return 12
        #endif
    }
}
