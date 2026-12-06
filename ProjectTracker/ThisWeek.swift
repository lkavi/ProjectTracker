import SwiftUI

// MARK: - Selection (pure, unit tested)

/// One stage that is due soon or overdue, from any project.
struct ThisWeekItem: Identifiable, Equatable {
    var id: String { "\(projectID.uuidString)-\(stageID.uuidString)" }
    let projectID: UUID
    let projectName: String
    let stageID: UUID
    let stageTitle: String
    /// Start of the day the stage is due.
    let deadline: Date
    /// Deadline with the stage's due time applied, when it has one.
    let deadlineDateTime: Date?
    let status: StageStatus
    let isDone: Bool
    /// "Due today at 17:00", "Overdue by 2 days", "Due in 4 days".
    let dueText: String
}

/// A day heading on the This week list and the stages under it.
struct ThisWeekGroup: Identifiable, Equatable {
    enum Kind: Hashable {
        case overdue
        case today
        case tomorrow
        /// Start of a later day inside the window.
        case day(Date)
    }

    let kind: Kind
    let items: [ThisWeekItem]

    var id: Kind { kind }

    var title: String {
        switch kind {
        case .overdue:  return "Overdue"
        case .today:    return "Today"
        case .tomorrow: return "Tomorrow"
        case .day(let date):
            let f = DateFormatter()
            f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
            return f.string(from: date)
        }
    }
}

enum ThisWeek {
    /// Number of days the list looks ahead, counting today.
    static let windowDays = 7

    /// Everything due from today through the next six days across all
    /// projects (done or not), plus anything overdue that is not done,
    /// grouped as Overdue, Today, Tomorrow, then one group per later day.
    static func groups(projects: [Project],
                       records: [UUID: ProjectRecords],
                       daysEarly: Int,
                       today: Date,
                       calendar: Calendar = .current) -> [ThisWeekGroup] {
        let startOfToday = calendar.startOfDay(for: today)
        var overdue: [ThisWeekItem] = []
        var byDay: [Int: [ThisWeekItem]] = [:]

        for project in projects {
            let recs = records[project.id] ?? ProjectRecords()
            for stage in project.definition.stages {
                guard let deadline = stage.deadlineDate else { continue }
                let day = calendar.startOfDay(for: deadline)
                guard let diff = calendar.dateComponents([.day], from: startOfToday, to: day).day else { continue }
                let done = project.isStageDone(stage)
                if diff < 0 && done { continue }
                if diff >= windowDays { continue }

                let dateTime = recs.deadlineDateTime(for: stage)
                var text = dueText(for: deadline, from: today)
                if diff >= 0, let dateTime {
                    text += " at " + dateTime.formatted(date: .omitted, time: .shortened)
                }
                let item = ThisWeekItem(
                    projectID: project.id,
                    projectName: project.definition.name,
                    stageID: stage.id,
                    stageTitle: stage.title,
                    deadline: day,
                    deadlineDateTime: dateTime,
                    status: stage.status(done: done, daysEarly: daysEarly, today: today),
                    isDone: done,
                    dueText: text
                )
                if diff < 0 { overdue.append(item) } else { byDay[diff, default: []].append(item) }
            }
        }

        var result: [ThisWeekGroup] = []
        if !overdue.isEmpty {
            result.append(ThisWeekGroup(kind: .overdue, items: sorted(overdue)))
        }
        for diff in byDay.keys.sorted() {
            let kind: ThisWeekGroup.Kind
            switch diff {
            case 0: kind = .today
            case 1: kind = .tomorrow
            default:
                kind = .day(calendar.date(byAdding: .day, value: diff, to: startOfToday) ?? startOfToday)
            }
            result.append(ThisWeekGroup(kind: kind, items: sorted(byDay[diff] ?? [])))
        }
        return result
    }

    /// Earliest first; a stage with a due time comes before one due "some
    /// time that day"; open stages before done ones; then by project name.
    private static func sorted(_ items: [ThisWeekItem]) -> [ThisWeekItem] {
        items.enumerated().sorted { a, b in
            let l = a.element, r = b.element
            if l.deadline != r.deadline { return l.deadline < r.deadline }
            let lt = l.deadlineDateTime ?? .distantFuture
            let rt = r.deadlineDateTime ?? .distantFuture
            if lt != rt { return lt < rt }
            if l.isDone != r.isDone { return !l.isDone }
            if l.projectName != r.projectName {
                return l.projectName.localizedStandardCompare(r.projectName) == .orderedAscending
            }
            return a.offset < b.offset
        }.map(\.element)
    }
}

// MARK: - View

/// The "This week" section of the Overview tab.
struct ThisWeekSection: View {
    @Environment(ProjectsModel.self) private var model
    let daysEarly: Int
    let today: Date

    var body: some View {
        let groups = ThisWeek.groups(projects: model.projects, records: model.records,
                                     daysEarly: daysEarly, today: today)
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("This week")
            if groups.isEmpty {
                Text("Nothing is due in the next 7 days.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                    .accessibilityIdentifier("this-week-empty")
            } else {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(group.kind == .overdue ? Color.red : Color.primary)
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                                if index > 0 { Divider().padding(.leading, 14) }
                                row(item)
                            }
                        }
                        .card()
                    }
                    .padding(.top, 2)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("this-week-section")
    }

    private func row(_ item: ThisWeekItem) -> some View {
        Button {
            model.setActive(item.projectID)
            model.requestedTab = .pipeline
        } label: {
            HStack(alignment: .center, spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(item.status.color)
                    .frame(width: 4)
                    .frame(maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.stageTitle)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .strikethrough(item.isDone, color: .secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.projectName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        // "Overdue by 2 days" already says it; skip the badge then.
                        if item.status != .blocked {
                            StatusBadge(status: item.status)
                        }
                        Text(item.dueText)
                            .font(.caption.weight(item.status == .blocked ? .medium : .regular))
                            .foregroundStyle(item.status == .blocked ? Color.red : Color.secondary)
                    }
                    .padding(.top, 1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 11)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.stageTitle), \(item.projectName), \(item.dueText), \(item.status.label)")
        .accessibilityHint("Opens the project on the Stages tab")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("this-week-row")
    }
}
