import Foundation

// MARK: - Records
//
// Everything a person records *about* a project beyond ticking tasks: marks,
// word counts, feedback rounds, meetings, submissions, due times and when each
// stage was finished.
//
// These live in their own file per project (records/<project-uuid>.json), not
// inside the project JSON. Two reasons: an older version of the app on another
// device rewrites the project file without fields it doesn't know, which would
// silently drop them; and the project file is what gets exported to an AI
// assistant or shared as a template, where none of this belongs.
//
// Stage-keyed values use the stage's UUID string as the dictionary key, so
// the JSON stays a plain object.

struct WordEntry: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var stageID: UUID
    var date: Date
    /// Total words written for the stage as of `date` (not the day's delta).
    var count: Int
}

struct FeedbackRound: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var stageID: UUID
    var sentAt: Date
    var receivedAt: Date? = nil
    var revisedAt: Date? = nil
    var note: String = ""
}

struct MeetingAction: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var title: String
    var done: Bool = false
    /// Set once the action has been turned into a task on a stage.
    var taskID: UUID? = nil
}

struct Meeting: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var date: Date = Date()
    var title: String = ""
    var notes: String = ""
    var actions: [MeetingAction] = []
}

enum SubmissionStatus: String, Codable, CaseIterable, Identifiable {
    case draft, submitted, underReview, revisions, accepted, rejected

    var id: String { rawValue }

    var label: String {
        switch self {
        case .draft:       return "Draft"
        case .submitted:   return "Submitted"
        case .underReview: return "Under review"
        case .revisions:   return "Revisions"
        case .accepted:    return "Accepted"
        case .rejected:    return "Rejected"
        }
    }
}

struct Submission: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var title: String = ""
    var venue: String = ""
    var status: SubmissionStatus = .draft
    var submittedAt: Date? = nil
    var decisionAt: Date? = nil
    var link: String = ""
    var notes: String = ""
}

struct ProjectRecords: Codable, Equatable {
    /// Mark received for a stage, as a percentage 0...100. Key: stage UUID string.
    var marks: [String: Double] = [:]
    /// The overall grade the person is aiming for, as a percentage.
    var gradeTarget: Double? = nil
    /// When each stage was finished. Key: stage UUID string.
    var completedAt: [String: Date] = [:]
    /// Optional time of day a stage is due, "HH:mm" (24 hour). Key: stage UUID string.
    var dueTimes: [String: String] = [:]
    /// Word count target for a stage. Key: stage UUID string.
    var wordTargets: [String: Int] = [:]
    var wordLog: [WordEntry] = []
    var feedback: [FeedbackRound] = []
    var meetings: [Meeting] = []
    var submissions: [Submission] = []

    init() {}

    // One unreadable section must not take the others with it.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        marks       = (try? c.decodeIfPresent([String: Double].self, forKey: .marks)) ?? [:]
        gradeTarget = (try? c.decodeIfPresent(Double.self, forKey: .gradeTarget)) ?? nil
        completedAt = (try? c.decodeIfPresent([String: Date].self, forKey: .completedAt)) ?? [:]
        dueTimes    = (try? c.decodeIfPresent([String: String].self, forKey: .dueTimes)) ?? [:]
        wordTargets = (try? c.decodeIfPresent([String: Int].self, forKey: .wordTargets)) ?? [:]
        wordLog     = (try? c.decodeIfPresent([WordEntry].self, forKey: .wordLog)) ?? []
        feedback    = (try? c.decodeIfPresent([FeedbackRound].self, forKey: .feedback)) ?? []
        meetings    = (try? c.decodeIfPresent([Meeting].self, forKey: .meetings)) ?? []
        submissions = (try? c.decodeIfPresent([Submission].self, forKey: .submissions)) ?? []
    }

    var isEmpty: Bool { self == ProjectRecords() }

    // MARK: Stage-keyed accessors

    func mark(for stageID: UUID) -> Double? { marks[stageID.uuidString] }
    mutating func setMark(_ mark: Double?, for stageID: UUID) { marks[stageID.uuidString] = mark }

    func completionDate(for stageID: UUID) -> Date? { completedAt[stageID.uuidString] }

    func dueTime(for stageID: UUID) -> String? { dueTimes[stageID.uuidString] }
    mutating func setDueTime(_ time: String?, for stageID: UUID) { dueTimes[stageID.uuidString] = time }

    func wordTarget(for stageID: UUID) -> Int? { wordTargets[stageID.uuidString] }
    mutating func setWordTarget(_ target: Int?, for stageID: UUID) { wordTargets[stageID.uuidString] = target }

    /// Word log entries for a stage, oldest first.
    func wordEntries(for stageID: UUID) -> [WordEntry] {
        wordLog.filter { $0.stageID == stageID }.sorted { $0.date < $1.date }
    }

    /// Latest logged total for a stage, 0 when nothing is logged.
    func currentWords(for stageID: UUID) -> Int {
        wordEntries(for: stageID).last?.count ?? 0
    }

    /// Records the stage's total word count. A second entry on the same
    /// calendar day replaces the first, so the log has one point per day.
    mutating func logWords(_ count: Int, for stageID: UUID, on date: Date = Date()) {
        let cal = Calendar.current
        wordLog.removeAll { $0.stageID == stageID && cal.isDate($0.date, inSameDayAs: date) }
        wordLog.append(WordEntry(stageID: stageID, date: date, count: max(0, count)))
    }

    func feedbackRounds(for stageID: UUID) -> [FeedbackRound] {
        feedback.filter { $0.stageID == stageID }.sorted { $0.sentAt < $1.sentAt }
    }

    /// Deadline of a stage with its due time applied, when it has both.
    func deadlineDateTime(for stage: ProjectStage) -> Date? {
        guard let day = stage.deadlineDate, let time = dueTime(for: stage.id) else { return nil }
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }

    /// Keeps `completedAt` in step with which stages are done: stamps a stage
    /// the moment it becomes done, clears the stamp when it is reopened, and
    /// leaves existing stamps alone.
    mutating func syncCompletion(with project: Project, now: Date = Date()) {
        for stage in project.definition.stages {
            let key = stage.id.uuidString
            if project.isStageDone(stage) {
                if completedAt[key] == nil { completedAt[key] = now }
            } else {
                completedAt[key] = nil
            }
        }
    }
}

// MARK: - Store

/// One JSON file of records per project, next to the projects folder, synced
/// through the same iCloud Drive container.
@MainActor
enum RecordsStore {
    static var recordsDir: URL {
        CloudContainer.baseURL.appendingPathComponent("records", isDirectory: true)
    }

    private static func fileURL(for projectID: UUID) -> URL {
        recordsDir.appendingPathComponent("\(projectID.uuidString).json")
    }

    static func load(projectID: UUID) -> ProjectRecords {
        guard let data = CloudContainer.read(at: fileURL(for: projectID)),
              let records = try? decoder.decode(ProjectRecords.self, from: data)
        else { return ProjectRecords() }
        return records
    }

    static func save(_ records: ProjectRecords, projectID: UUID) {
        let url = fileURL(for: projectID)
        // Don't create a file for a project nothing has been recorded about.
        if records.isEmpty && !FileManager.default.fileExists(atPath: url.path) { return }
        do {
            CloudContainer.write(try encoder.encode(records), to: url)
        } catch {
            StorageErrors.shared.report("save the project records", error: error)
        }
    }

    static func delete(projectID: UUID) {
        let url = fileURL(for: projectID)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        CloudContainer.delete(at: url)
    }

    /// Moves records written to local storage (before iCloud resolved) into
    /// iCloud. A project whose records already exist in the cloud keeps the
    /// cloud copy. Idempotent.
    static func mergeLocalIntoCloud() {
        guard CloudContainer.isAvailable else { return }
        let localDir = CloudContainer.localFallback.appendingPathComponent("records", isDirectory: true)
        guard localDir.path != recordsDir.path,
              let contents = try? FileManager.default.contentsOfDirectory(
                  at: localDir, includingPropertiesForKeys: nil) else { return }
        var fullyMerged = true
        for file in contents where file.pathExtension == "json" {
            let dest = recordsDir.appendingPathComponent(file.lastPathComponent)
            if CloudContainer.downloadStatus(dest) == nil {
                _ = CloudContainer.copyIn(from: file, to: dest)
            } else {
                fullyMerged = fullyMerged && CloudContainer.downloadStatus(dest) != .notDownloaded
            }
        }
        if fullyMerged { try? FileManager.default.removeItem(at: localDir) }
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
