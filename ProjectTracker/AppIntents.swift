import AppIntents
import Foundation

// MARK: - Siri and Shortcuts
//
// Both intents run without opening the app. The system may have launched the
// app process just for the intent, before the iCloud container has resolved,
// so they wait for it (see CloudReadiness) before touching any file.

/// Spoken and shown when an intent can't do its job.
enum ProjectIntentError: Error, CustomLocalizedStringResourceConvertible {
    case stillConnecting
    case recordsNotDownloaded
    case noProjects
    case nothingToLog

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .stillConnecting:
            return "Project Tracker is still connecting to iCloud Drive. Try again in a moment."
        case .recordsNotDownloaded:
            return "Your project records are still downloading from iCloud. Try again in a moment."
        case .noProjects:
            return "You don't have any projects yet. Open Project Tracker to set one up."
        case .nothingToLog:
            return "Every stage in this project is done, so there's nowhere to log words."
        }
    }
}

/// The projects and records an intent works with: the open window's model
/// when there is one, otherwise read from the stores.
@MainActor
struct IntentProjectData {
    var projects: [Project]
    var activeID: UUID?
    var records: [UUID: ProjectRecords]

    static func load() async throws -> IntentProjectData {
        if await CloudReadiness.waitUntilSettled() == .timedOut {
            throw ProjectIntentError.stillConnecting
        }
        if let model = ProjectsModel.live {
            var records: [UUID: ProjectRecords] = [:]
            for project in model.projects { records[project.id] = model.records(for: project.id) }
            return IntentProjectData(projects: model.projects, activeID: model.active?.id, records: records)
        }
        let projects = ProjectStore.loadAll()
        var records: [UUID: ProjectRecords] = [:]
        for project in projects { records[project.id] = RecordsStore.load(projectID: project.id) }
        let stored = ProjectStore.activeProjectID
        let activeID = projects.first { $0.id == stored }?.id ?? projects.first?.id
        return IntentProjectData(projects: projects, activeID: activeID, records: records)
    }
}

struct NextDeadlineIntent: AppIntent {
    static var title: LocalizedStringResource { "Next Deadline" }
    static var description: IntentDescription {
        IntentDescription("Tells you the next stage that isn't done yet and when it's due.")
    }
    static var openAppWhenRun: Bool { false }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let data = try await IntentProjectData.load()
        let pick = NextDeadlineFinder.next(projects: data.projects, activeID: data.activeID,
                                           records: data.records)
        let sentence = NextDeadlineFinder.sentence(for: pick, projectCount: data.projects.count,
                                                   records: data.records)
        return .result(value: sentence, dialog: IntentDialog(stringLiteral: sentence))
    }
}

struct LogWordsIntent: AppIntent {
    static var title: LocalizedStringResource { "Log Words" }
    static var description: IntentDescription {
        IntentDescription("Records your total word count for the next stage of your current project.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Words",
               description: "Your total word count so far, not just today's.",
               inclusiveRange: (0, 10_000_000),
               requestValueDialog: IntentDialog("How many words have you written so far in total?"))
    var words: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$words) words")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let data = try await IntentProjectData.load()
        guard let project = data.projects.first(where: { $0.id == data.activeID }) ?? data.projects.first else {
            throw ProjectIntentError.noProjects
        }
        guard let stage = project.definition.stages.first(where: { !project.isStageDone($0) }) else {
            throw ProjectIntentError.nothingToLog
        }
        let count = max(0, words)

        if let model = ProjectsModel.live {
            model.mutateRecords(project.id) { $0.logWords(count, for: stage.id) }
        } else {
            // A records file that exists but couldn't be read (still in iCloud)
            // must not be replaced by one holding only this entry.
            let url = RecordsStore.recordsDir.appendingPathComponent("\(project.id.uuidString).json")
            let exists = FileManager.default.fileExists(atPath: url.path)
                || CloudContainer.downloadStatus(url) != nil
            if exists && CloudContainer.read(at: url) == nil {
                throw ProjectIntentError.recordsNotDownloaded
            }
            var records = RecordsStore.load(projectID: project.id)
            records.logWords(count, for: stage.id)
            RecordsStore.save(records, projectID: project.id)
        }

        var sentence = "Logged \(count.formatted()) words for \(stage.title)."
        if let target = data.records[project.id]?.wordTarget(for: stage.id), target > 0 {
            sentence = "Logged \(count.formatted()) of \(target.formatted()) words for \(stage.title)."
        }
        return .result(dialog: IntentDialog(stringLiteral: sentence))
    }
}

struct ProjectTrackerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NextDeadlineIntent(),
            phrases: [
                "What's my next deadline in \(.applicationName)",
                "Next deadline in \(.applicationName)",
                "When is my next deadline in \(.applicationName)",
                "\(.applicationName) next deadline",
            ],
            shortTitle: "Next Deadline",
            systemImageName: "calendar.badge.clock")
        AppShortcut(
            intent: LogWordsIntent(),
            phrases: [
                "Log words in \(.applicationName)",
                "Log my word count in \(.applicationName)",
                "Update my word count in \(.applicationName)",
            ],
            shortTitle: "Log Words",
            systemImageName: "pencil.line")
    }
}
