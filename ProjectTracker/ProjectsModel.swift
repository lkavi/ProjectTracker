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
    }

    func setActive(_ id: UUID) {
        activeID = id
        ProjectStore.activeProjectID = id
        ProjectStore.refreshWidgetSnapshots()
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
        projects[idx] = project
        ProjectStore.save(project)

        // Stamp or clear "finished on" dates for stages whose done state changed.
        var recs = records(for: projectID)
        let before = recs
        recs.syncCompletion(with: project)
        if recs != before {
            records[projectID] = recs
            RecordsStore.save(recs, projectID: projectID)
        }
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
    }
}
