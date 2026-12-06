import SwiftUI

/// Running weighted grade for the project, shown under the next-up card on the Stages tab.
struct GradeSummaryCard: View {
    @Environment(ProjectsModel.self) private var model
    let project: Project

    var body: some View {
        EmptyView()
    }
}
