import Foundation
import CoreGraphics
import Testing
@testable import ProjectTracker

/// Shared fixtures: a fixed "today" and stages dated relative to it.
@MainActor
private enum Fixture {
    static let cal = Calendar.current
    /// Tuesday 10 March 2026, midday.
    static let today = cal.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!

    static func day(_ offset: Int) -> Date {
        cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: today))!
    }

    static func deadline(_ offset: Int) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        return f.string(from: day(offset))
    }

    /// A stage with one task; `done` ticks it.
    static func stage(_ title: String, _ offset: Int?, done: Bool = false,
                      into progress: inout Set<UUID>) -> ProjectStage {
        let task = ProjectTask(title: "Task")
        if done { progress.insert(task.id) }
        return ProjectStage(title: title, deadline: offset.map(deadline), tasks: [task])
    }

    static func project(_ name: String, createdOffset: Int = -30,
                        _ stages: [(String, Int?, Bool)]) -> Project {
        var progress: Set<UUID> = []
        let built = stages.map { stage($0.0, $0.1, done: $0.2, into: &progress) }
        var p = Project(definition: ProjectDefinition(name: name, stages: built),
                        progress: ProjectProgress(completedTaskIDs: progress))
        p.createdAt = day(createdOffset)
        return p
    }
}

// MARK: - This week

@MainActor
struct ThisWeekTests {
    @Test func groupsOverdueTodayTomorrowAndLaterDays() {
        let thesis = Fixture.project("Thesis", [
            ("Old and open", -2, false),
            ("Old but done", -3, true),
            ("Due today", 0, false),
            ("Due tomorrow", 1, false),
            ("Due Friday", 3, false),
            ("Next week", 7, false),
            ("No date", nil, false),
        ])
        let module = Fixture.project("Module", [
            ("Quiz", 0, true),
            ("Essay", 6, false),
        ])
        let groups = ThisWeek.groups(projects: [thesis, module], records: [:],
                                     daysEarly: 3, today: Fixture.today)

        #expect(groups.map(\.kind) == [.overdue, .today, .tomorrow,
                                       .day(Fixture.day(3)), .day(Fixture.day(6))])
        #expect(groups[0].items.map(\.stageTitle) == ["Old and open"])
        #expect(groups[0].items[0].status == .blocked)
        #expect(groups[0].title == "Overdue")
        // Open stages come before done ones on the same day.
        #expect(groups[1].items.map(\.stageTitle) == ["Due today", "Quiz"])
        #expect(groups[1].items[1].isDone)
        #expect(groups[1].items[1].status == .passed)
        #expect(groups[2].items.map(\.projectName) == ["Thesis"])
        #expect(groups[3].items.map(\.stageTitle) == ["Due Friday"])
        #expect(groups[4].items.map(\.stageTitle) == ["Essay"])
        // Seven days out and undated stages are left out.
        let all = groups.flatMap(\.items).map(\.stageTitle)
        #expect(!all.contains("Next week"))
        #expect(!all.contains("No date"))
        #expect(!all.contains("Old but done"))
    }

    @Test func emptyWhenNothingIsDue() {
        let p = Fixture.project("Quiet", [("Far away", 30, false), ("Undated", nil, false)])
        #expect(ThisWeek.groups(projects: [p], records: [:], daysEarly: 3, today: Fixture.today).isEmpty)
        #expect(ThisWeek.groups(projects: [], records: [:], daysEarly: 3, today: Fixture.today).isEmpty)
    }

    @Test func dueTimeOrdersAndAppearsInText() {
        let p = Fixture.project("Thesis", [("Afternoon", 0, false), ("Morning", 0, false)])
        var recs = ProjectRecords()
        recs.setDueTime("17:00", for: p.definition.stages[0].id)
        recs.setDueTime("09:30", for: p.definition.stages[1].id)
        let groups = ThisWeek.groups(projects: [p], records: [p.id: recs], daysEarly: 3, today: Fixture.today)
        #expect(groups.count == 1)
        #expect(groups[0].items.map(\.stageTitle) == ["Morning", "Afternoon"])
        #expect(groups[0].items[0].dueText.hasPrefix("Due today at "))
    }
}

// MARK: - Timeline layout

@MainActor
struct TimelineLayoutTests {
    private func layout(_ project: Project, records: ProjectRecords = ProjectRecords(),
                        width: CGFloat = 300) -> StageTimelineLayout {
        StageTimelineLayout(project: project, records: records, daysEarly: 3,
                            today: Fixture.today, availableWidth: width)
    }

    @Test func barsRunFromPreviousDeadlineToOwnDeadline() {
        let p = Fixture.project("Thesis", createdOffset: -10, [
            ("Proposal", 0, true),
            ("Draft", 10, false),
            ("Undated", nil, false),
            ("Same day", 10, false),
        ])
        let l = layout(p)
        #expect(l.bars.count == 3)
        #expect(l.undated.map(\.title) == ["Undated"])
        #expect(l.undated.first?.number == 3)

        // First bar starts on the day the project was created.
        #expect(l.bars[0].start == Fixture.day(-10))
        #expect(l.bars[0].end == Fixture.day(0))
        // Next bar starts the day after the previous deadline.
        #expect(l.bars[1].start == Fixture.day(1))
        #expect(l.bars[1].end == Fixture.day(10))
        // Same date as the previous stage: a one day bar on that date.
        #expect(l.bars[2].start == Fixture.day(10))
        #expect(l.bars[2].end == Fixture.day(10))
        #expect(l.bars[2].number == 4)

        #expect(l.bars[0].isDone)
        #expect(!l.bars[1].isDone)
    }

    @Test func dateToXIsLinearInDays() {
        let p = Fixture.project("Thesis", createdOffset: -10, [("A", 0, false), ("B", 20, false)])
        let l = layout(p, width: 100)  // narrow: falls back to the minimum day width
        #expect(l.pointsPerDay == StageTimelineLayout.minPointsPerDay)
        // Axis starts a few days before the earliest bar.
        #expect(l.axisStart == Fixture.day(-10 - StageTimelineLayout.paddingDays))
        #expect(l.x(for: l.axisStart) == 0)
        let ppd = l.pointsPerDay
        #expect(abs(l.x(for: Fixture.day(5)) - l.x(for: Fixture.day(0)) - 5 * ppd) < 0.001)
        // Any time during a day maps to the start of that day.
        #expect(l.x(for: Fixture.today) == l.x(for: Fixture.day(0)))
        #expect(l.todayX == l.x(for: Fixture.day(0)) + ppd / 2)
        // 31 days of bars plus padding on both sides.
        #expect(l.dayCount == 31 + 2 * StageTimelineLayout.paddingDays)
        #expect(l.width == CGFloat(l.dayCount) * ppd)

        let frame = l.frame(of: l.bars[1])
        #expect(abs(frame.x - l.x(for: Fixture.day(1))) < 0.001)
        #expect(abs(frame.width - 20 * ppd) < 0.001)   // days 1 to 20 inclusive
    }

    @Test func shortProjectsStretchToTheAvailableWidth() {
        let p = Fixture.project("Short", createdOffset: 0, [("Only", 4, false)])
        let l = layout(p, width: 1100)
        #expect(abs(l.width - 1100) < 0.001)
        #expect(l.pointsPerDay > StageTimelineLayout.minPointsPerDay)
        #expect(l.bars.count == 1)
        #expect(l.frame(of: l.bars[0]).width == 5 * l.pointsPerDay)
    }

    @Test func axisIncludesTodayForPastProjects() {
        let p = Fixture.project("Old", createdOffset: -100, [("A", -60, true), ("B", -40, true)])
        let l = layout(p)
        let end = Fixture.cal.date(byAdding: .day, value: l.dayCount, to: l.axisStart)!
        #expect(l.axisStart == Fixture.day(-103))
        #expect(end > Fixture.day(0))
        #expect(l.todayX > l.frame(of: l.bars[1]).x)
        #expect(l.bars.allSatisfy { $0.status == .passed })
    }

    @Test func deadlineBeforeCreationStillGetsABar() {
        let p = Fixture.project("Imported", createdOffset: 0, [("Earlier", -5, false)])
        let l = layout(p)
        #expect(l.bars[0].start == Fixture.day(-5))
        #expect(l.bars[0].end == Fixture.day(-5))
        #expect(l.frame(of: l.bars[0]).width == l.pointsPerDay)
    }

    @Test func noDeadlinesMeansNoBars() {
        let p = Fixture.project("Undated", [("A", nil, false), ("B", nil, true)])
        let l = layout(p)
        #expect(!l.hasDeadlines)
        #expect(l.undated.count == 2)
        #expect(l.undated[1].status == .passed)
        #expect(l.width > 0)
    }

    @Test func completionDatesAreKeptForDoneStages() {
        let p = Fixture.project("Thesis", [("Done", -2, true), ("Open", 5, false)])
        var recs = ProjectRecords()
        recs.completedAt[p.definition.stages[0].id.uuidString] = Fixture.day(-4)
        recs.completedAt[p.definition.stages[1].id.uuidString] = Fixture.day(-1)  // stale, stage reopened
        let l = layout(p, records: recs)
        #expect(l.bars[0].completedAt == Fixture.day(-4))
        #expect(l.bars[1].completedAt == nil)
    }

    @Test func monthTicksFallOnTheFirstOfEachMonth() {
        // 10 March 2026 to 20 May 2026.
        let p = Fixture.project("Spring", createdOffset: 0, [("A", 71, false)])
        let l = layout(p)
        let ticks = l.monthTicks
        let comps = ticks.map { Fixture.cal.dateComponents([.month, .day], from: $0) }
        #expect(comps.map(\.month) == [4, 5])
        #expect(comps.allSatisfy { $0.day == 1 })
        #expect(l.monthLabel(for: ticks[0], isFirst: true).contains("2026"))
        #expect(!l.monthLabel(for: ticks[1], isFirst: false).contains("2026"))
    }
}

// MARK: - Report, PDF and picture

@MainActor
struct ProgressReportTests {
    private func report(stageCount: Int) -> ProgressReport {
        var stages: [(String, Int?, Bool)] = []
        for i in 0..<stageCount {
            stages.append(("Stage number \(i + 1) with a reasonably long title to wrap", i * 3 - 6, i < 2))
        }
        let p = Fixture.project("Report test", stages)
        var recs = ProjectRecords()
        recs.setMark(72.5, for: p.definition.stages[0].id)
        return ProgressReport(project: p, records: recs, daysEarly: 3, today: Fixture.today)
    }

    @Test func summaryDescribesProgressAndNextStage() {
        let r = report(stageCount: 4)
        #expect(r.doneCount == 2)
        #expect(r.totalCount == 4)
        #expect(r.progressText == "2 of 4 stages done")
        #expect(r.summaryLine.hasPrefix("2 of 4 stages done. Next: Stage number 3"))
        #expect(r.rows[0].mark == 72.5)
        #expect(r.overallGrade == nil)
        #expect(!r.summaryLine.contains("\u{2014}"))
    }

    @Test func pdfIsProducedAndPaginates() throws {
        let short = report(stageCount: 5)
        let data = try ProgressReportPDF.data(for: short)
        #expect(data.count > 1000)
        #expect(data.prefix(4) == Data("%PDF".utf8))
        #expect(ProgressReportPDF.pageCount(for: short) == 1)

        let long = report(stageCount: 60)
        let pages = ProgressReportPDF.pageCount(for: long)
        #expect(pages >= 2)
        let longData = try ProgressReportPDF.data(for: long)
        let doc = try #require(CGDataProvider(data: longData as CFData).flatMap { CGPDFDocument($0) })
        #expect(doc.numberOfPages == pages)
        let page = try #require(doc.page(at: 1))
        #expect(abs(page.getBoxRect(.mediaBox).width - 595.28) < 0.5)

        let url = try ProgressReportPDF.writeFile(for: short)
        let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int
        #expect((size ?? 0) > 0)
        #expect(url.pathExtension == "pdf")
    }

    @Test func pdfHandlesAProjectWithNoStages() throws {
        let p = Project(definition: ProjectDefinition(name: "Empty", stages: []))
        let r = ProgressReport(project: p, records: ProjectRecords(), daysEarly: 3, today: Fixture.today)
        #expect(r.summaryLine == "No stages yet.")
        let data = try ProgressReportPDF.data(for: r)
        #expect(data.count > 0)
        #expect(ProgressReportPDF.pageCount(for: r) == 1)
    }

    @Test func pictureIsAPNGOfTheCardWidth() throws {
        let r = report(stageCount: 14)
        let result = try ProgressCardImage.writeFile(for: r)
        #expect(result.image.width == Int(ProgressCardView.width * 2))
        #expect(result.image.height > 200)
        let data = try Data(contentsOf: result.url)
        #expect(data.count > 1000)
        #expect(data.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func fileNameDropsCharactersThatBreakPaths() {
        let p = Project(definition: ProjectDefinition(name: "MSc: Thesis/Draft", stages: []))
        let r = ProgressReport(project: p, records: ProjectRecords(), daysEarly: 3, today: Fixture.today)
        #expect(!r.fileStem.contains("/"))
        #expect(!r.fileStem.contains(":"))
    }
}
