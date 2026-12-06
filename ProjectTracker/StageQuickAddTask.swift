import SwiftUI

/// Inline field on a stage card for adding one task without opening the editor.
struct StageQuickAddTask: View {
    @Environment(ProjectsModel.self) private var model
    let stage: ProjectStage

    var body: some View {
        EmptyView()
    }
}
