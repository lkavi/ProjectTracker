import Foundation

// MARK: - What to schedule
//
// The decision of which local notifications should be pending is a pure
// function of the projects, the reminder preferences and the records, kept
// apart from UNUserNotificationCenter so it can be unit tested.
// NotificationStore turns the plan into real requests.

/// One local notification the app wants pending.
struct PlannedNotification: Equatable, Identifiable {
    enum Kind: Equatable {
        /// Repeating daily-reminder for a stage, one request per weekday.
        case reminder
        /// One-off "due in 7 days" / "due tomorrow" alert.
        case deadlineAlert
    }

    enum Trigger: Equatable {
        /// Repeats every week on `weekday` (1 = Sunday ... 7 = Saturday).
        case weekly(weekday: Int, hour: Int, minute: Int)
        /// Fires once at this local date and time.
        case once(DateComponents)
    }

    var id: String
    var kind: Kind
    var projectID: UUID
    var stageID: UUID
    var title: String
    var subtitle: String
    var body: String
    var trigger: Trigger
    /// When a one-off notification fires; nil for repeating reminders.
    var fireDate: Date?
}

struct NotificationPlan: Equatable {
    var requests: [PlannedNotification]
    /// Notifications left out to stay within the system's pending limit.
    var droppedCount: Int
}

enum NotificationPlanner {
    /// iOS keeps at most 64 pending local notifications per app and silently
    /// discards the rest, so the plan never asks for more.
    static let pendingLimit = 64
    static let reminderPrefix = "fyp-stage-"
    static let deadlinePrefix = "fyp-deadline-"
    /// Deadline alerts go out at 09:00 local time.
    static let alertHour = 9
    /// How many days before a deadline the alerts fire.
    static let alertLeadDays = [7, 1]

    static func isOwnIdentifier(_ id: String) -> Bool {
        id.hasPrefix(reminderPrefix) || id.hasPrefix(deadlinePrefix)
    }

    static func reminderID(stageID: UUID, weekday: Int) -> String {
        "\(reminderPrefix)\(stageID.uuidString)-wd\(weekday)"
    }

    static func deadlineAlertID(stageID: UUID, leadDays: Int) -> String {
        "\(deadlinePrefix)\(stageID.uuidString)-d\(leadDays)"
    }

    /// Everything that should be pending right now, nearest deadlines first.
    ///
    /// - Reminders: every project's stages whose preference is on, never for a
    ///   stage that is done.
    /// - Deadline alerts (when `deadlineAlerts` is on): 7 days and 1 day
    ///   before each not-done stage's deadline, at 09:00, if still ahead.
    /// - At most `limit` requests. Stages are ranked by deadline (stages
    ///   without one last); a stage's weekly reminders are kept or dropped
    ///   together so no stage ends up with a partial week.
    static func plan(projects: [Project],
                     prefs: [UUID: StageNotificationPref],
                     records: [UUID: ProjectRecords],
                     deadlineAlerts: Bool,
                     now: Date = Date(),
                     calendar: Calendar = .current,
                     limit: Int = pendingLimit) -> NotificationPlan {
        struct Unit {
            var priority: Date
            var order: Int
            var items: [PlannedNotification]
        }

        let showsProjectName = projects.count > 1
        var units: [Unit] = []
        var usedIDs: Set<String> = []
        var order = 0

        func addUnit(_ items: [PlannedNotification], priority: Date) {
            // A stage id can appear in two projects (a template shared to
            // oneself); the first one wins so identifiers stay unique.
            let fresh = items.filter { !usedIDs.contains($0.id) }
            guard !fresh.isEmpty else { return }
            fresh.forEach { usedIDs.insert($0.id) }
            units.append(Unit(priority: priority, order: order, items: fresh))
            order += 1
        }

        for project in projects {
            let recs = records[project.id] ?? ProjectRecords()
            let projectName = project.definition.name
            for stage in project.definition.stages where !project.isStageDone(stage) {
                let dueTime = normalizedDueTime(recs.dueTime(for: stage.id))
                let deadline = recs.deadlineDateTime(for: stage) ?? stage.deadlineDate
                let priority = deadline ?? .distantFuture

                if deadlineAlerts, let day = stage.deadlineDate {
                    for lead in alertLeadDays {
                        guard let alertDay = calendar.date(byAdding: .day, value: -lead,
                                                           to: calendar.startOfDay(for: day)),
                              let fire = calendar.date(bySettingHour: alertHour, minute: 0,
                                                       second: 0, of: alertDay),
                              fire > now else { continue }
                        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                        let alert = PlannedNotification(
                            id: deadlineAlertID(stageID: stage.id, leadDays: lead),
                            kind: .deadlineAlert,
                            projectID: project.id,
                            stageID: stage.id,
                            title: lead == 1 ? "Due tomorrow" : "Due in \(lead) days",
                            subtitle: showsProjectName ? projectName : "",
                            body: alertBody(stageTitle: stage.title, leadDays: lead,
                                            deadline: day, dueTime: dueTime, calendar: calendar),
                            trigger: .once(comps),
                            fireDate: fire)
                        addUnit([alert], priority: priority)
                    }
                }

                if let pref = prefs[stage.id], pref.isEnabled, !pref.weekdays.isEmpty {
                    var subtitle = stage.deadlineDate
                        .map { "Deadline \(formattedDay($0, calendar: calendar))" } ?? "No deadline"
                    if stage.deadlineDate != nil, let dueTime { subtitle += " at \(dueTime)" }
                    if showsProjectName { subtitle = "\(projectName) · \(subtitle)" }
                    let reminders = pref.weekdays.sorted().map { weekday in
                        PlannedNotification(
                            id: reminderID(stageID: stage.id, weekday: weekday),
                            kind: .reminder,
                            projectID: project.id,
                            stageID: stage.id,
                            title: "Project reminder",
                            // A repeating request keeps the text it was created
                            // with, so it names the fixed deadline date rather
                            // than a relative "due in 5 days".
                            subtitle: subtitle,
                            body: "Time to work on: \(stage.title)",
                            trigger: .weekly(weekday: weekday, hour: pref.hour, minute: pref.minute),
                            fireDate: nil)
                    }
                    addUnit(reminders, priority: priority)
                }
            }
        }

        units.sort { ($0.priority, $0.order) < ($1.priority, $1.order) }
        var requests: [PlannedNotification] = []
        var dropped = 0
        for unit in units {
            if requests.count + unit.items.count <= limit {
                requests.append(contentsOf: unit.items)
            } else {
                dropped += unit.items.count
            }
        }
        return NotificationPlan(requests: requests, droppedCount: dropped)
    }

    /// "Lit review is due tomorrow at 13:00." /
    /// "Lit review is due in 7 days, on 12 Mar."
    static func alertBody(stageTitle: String, leadDays: Int, deadline: Date,
                          dueTime: String?, calendar: Calendar = .current) -> String {
        var clause = leadDays == 1
            ? "due tomorrow"
            : "due in \(leadDays) days, on \(formattedDay(deadline, calendar: calendar))"
        if let dueTime { clause += " at \(dueTime)" }
        return "\(stageTitle) is \(clause)."
    }

    private static func formattedDay(_ date: Date, calendar: Calendar) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.setLocalizedDateFormatFromTemplate("EEE d MMM")
        return f.string(from: date)
    }
}

// MARK: - Next deadline (Siri, Shortcuts)

enum NextDeadlineFinder {
    struct Pick: Equatable {
        var project: Project
        var stage: ProjectStage
    }

    /// The active project's next stage that isn't done. When the active
    /// project has nothing left, the soonest not-done stage across the other
    /// projects (stages with a deadline before those without).
    static func next(projects: [Project], activeID: UUID?,
                     records: [UUID: ProjectRecords]) -> Pick? {
        let active = projects.first { $0.id == activeID } ?? projects.first
        if let active, let stage = active.definition.stages.first(where: { !active.isStageDone($0) }) {
            return Pick(project: active, stage: stage)
        }
        var best: (pick: Pick, date: Date)?
        for project in projects {
            let recs = records[project.id] ?? ProjectRecords()
            for stage in project.definition.stages where !project.isStageDone(stage) {
                let date = recs.deadlineDateTime(for: stage) ?? stage.deadlineDate ?? .distantFuture
                if best == nil || date < best!.date {
                    best = (Pick(project: project, stage: stage), date)
                }
            }
        }
        return best?.pick
    }

    /// "Next up in Thesis: Lit review, due tomorrow at 13:00."
    static func sentence(for pick: Pick?, projectCount: Int,
                         records: [UUID: ProjectRecords], today: Date = Date()) -> String {
        guard let pick else {
            return projectCount == 0
                ? "You don't have any projects yet."
                : "Every stage is done. Nothing is due."
        }
        let lead = projectCount > 1 ? "Next up in \(pick.project.definition.name)" : "Next up"
        guard pick.stage.deadlineDate != nil else {
            return "\(lead): \(pick.stage.title). It has no deadline."
        }
        let recs = records[pick.project.id] ?? ProjectRecords()
        let due = dueTextWithTime(for: pick.stage.deadlineDate,
                                  time: recs.dueTime(for: pick.stage.id), from: today)
        return "\(lead): \(pick.stage.title), \(due.prefix(1).lowercased() + due.dropFirst())."
    }
}
