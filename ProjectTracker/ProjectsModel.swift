import SwiftUI

/// The projects and their records, shared by every tab through the
/// environment (`@Environment(ProjectsModel.self)`).
///
/// All changes go through `mutate` / `mutateRecords`, which update the
/// in-memory copy and write the file, so views never talk to the stores
/// directly for project data.
@MainActor
@Observable
final class ProjectsModel {
    var projects: [Project] = []
    var activeID: UUID?
    /// Set by any view to ask the app to show another tab (for example after
    /// picking a stage on the Overview tab). ContentView switches and clears it.
    var requestedTab: AppTab?
    /// Records per project id. Missing means "nothing recorded yet".
    private(set) var records: [UUID: ProjectRecords] = [:]
    /// The window's undo manager, handed over by ContentView. Project changes
    /// made through `mutate` register an undo that restores the previous value.
    @ObservationIgnored weak var undoManager: UndoManager?
    /// The model the app's window is showing, so Siri and Shortcuts can write
    /// through it instead of behind its back. Set on the first reload.
    static weak var live: ProjectsModel?

    var active: Project? {
        projects.first { $0.id == activeID } ?? projects.first
    }

    var activeRecords: ProjectRecords {
        active.map { records(for: $0.id) } ?? ProjectRecords()
    }

    func records(for projectID: UUID) -> ProjectRecords {
        records[projectID] ?? ProjectRecords()
    }

    // MARK: Loading

    /// Re-reads every project and its records from disk and settles which
    /// project is active.
    func reload() {
        projects = ProjectStore.loadAll()
        if activeID == nil || !projects.contains(where: { $0.id == activeID }) {
            let stored = ProjectStore.activeProjectID
            activeID = projects.first { $0.id == stored }?.id ?? projects.first?.id
        }
        ProjectStore.activeProjectID = activeID
        var loaded: [UUID: ProjectRecords] = [:]
        for project in projects {
            loaded[project.id] = RecordsStore.load(projectID: project.id)
        }
        records = loaded
        ProjectStore.refreshWidgetSnapshots()
        Self.live = self
        refreshNotifications()
    }

    func setActive(_ id: UUID) {
        activeID = id
        ProjectStore.activeProjectID = id
        ProjectStore.refreshWidgetSnapshots()
        // A project created in ContentView is appended and then made active.
        refreshNotifications()
    }

    // MARK: Project changes

    func mutateActive(_ change: (inout Project) -> Void) {
        guard let id = active?.id else { return }
        mutate(id, change)
    }

    func mutate(_ projectID: UUID, _ change: (inout Project) -> Void) {
        guard let idx = projects.firstIndex(where: { $0.id == projectID }) else { return }
        var project = projects[idx]
        change(&project)
        guard project != projects[idx] else { return }
        let previous = projects[idx]
        projects[idx] = project
        ProjectStore.save(project)
        registerUndo(restoring: previous)

        // Stamp or clear "finished on" dates for stages whose done state changed.
        var recs = records(for: projectID)
        let before = recs
        recs.syncCompletion(with: project)
        if recs != before {
            records[projectID] = recs
            RecordsStore.save(recs, projectID: projectID)
        }
        refreshNotifications()
    }

    /// Adds a project that has already been saved by ProjectStore.
    func add(_ project: Project) {
        if !projects.contains(where: { $0.id == project.id }) { projects.append(project) }
        setActive(project.id)
    }

    func delete(_ project: Project) {
        ProjectStore.delete(project)
        RecordsStore.delete(projectID: project.id)
        projects.removeAll { $0.id == project.id }
        records[project.id] = nil
        activeID = projects.first?.id
        ProjectStore.activeProjectID = activeID
        ProjectStore.refreshWidgetSnapshots()
        refreshNotifications()
    }

    /// Removes the per-stage notes and PDFs of a project that is about to be
    /// deleted. Stages that also appear in another project (one created from
    /// a template of this one keeps the stage ids) are left alone, because
    /// notes are keyed by stage id and that project still uses them.
    func deleteNotesAndFiles(of project: Project) {
        let stillUsed = Set(projects.filter { $0.id != project.id }
            .flatMap { $0.definition.stages.map(\.id) })
        for stage in project.definition.stages where !stillUsed.contains(stage.id) {
            ArtifactsStore.deleteStageArtifacts(stageKey: stage.id.uuidString)
        }
    }

    // MARK: Record changes

    func mutateActiveRecords(_ change: (inout ProjectRecords) -> Void) {
        guard let id = active?.id else { return }
        mutateRecords(id, change)
    }

    func mutateRecords(_ projectID: UUID, _ change: (inout ProjectRecords) -> Void) {
        var recs = records(for: projectID)
        let before = recs
        change(&recs)
        guard recs != before else { return }
        records[projectID] = recs
        RecordsStore.save(recs, projectID: projectID)
        if recs.dueTimes != before.dueTimes {
            // Due times show in notifications and the Lock Screen widget.
            ProjectStore.refreshWidgetSnapshots()
            refreshNotifications()
        }
    }

    // MARK: Undo and notifications

    /// Registers an undo that puts the project back as it was. Undoing goes
    /// through `mutate` again, which registers the matching redo.
    private func registerUndo(restoring previous: Project) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.mutate(previous.id) { $0 = previous }
            }
        }
    }

    /// Re-plans reminders and deadline alerts for every project.
    private func refreshNotifications() {
        NotificationStore.update(projects: projects, records: records)
    }
}
