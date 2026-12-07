import SwiftUI

/// Inline field on a stage card for adding one task without opening the editor.
/// Return adds the task and keeps the field focused for the next one.
struct StageQuickAddTask: View {
    @Environment(ProjectsModel.self) private var model
    let stage: ProjectStage

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 0) {
            // Sits where the checkboxes are, so the field lines up with the task titles.
            Image(systemName: "plus")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .frame(width: checklistIndent, alignment: .leading)
                .accessibilityHidden(true)
            TextField("Add a task", text: $text)
                .font(.subheadline)
                .textFieldStyle(.plain)
                .focused($focused)
                #if os(iOS)
                .submitLabel(.next)
                #endif
                .onSubmit(add)
                .accessibilityLabel("Add a task to \(stage.title)")
                .accessibilityIdentifier("quick-add-task-field")
        }
    }

    private var checklistIndent: CGFloat {
        #if os(iOS)
        32
        #else
        20
        #endif
    }

    private func add() {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let stageID = stage.id
        model.mutateActive { project in
            guard let index = project.definition.stages.firstIndex(where: { $0.id == stageID }) else { return }
            project.definition.stages[index].tasks.append(ProjectTask(title: title))
        }
        text = ""
        // Submitting ends editing on iOS; ask for focus back for the next task.
        DispatchQueue.main.async { focused = true }
    }
}
