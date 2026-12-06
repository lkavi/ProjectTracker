import Foundation
import Testing
@testable import ProjectTracker

// MARK: - Helpers

private let cal = Calendar.current

/// Noon today, so day arithmetic never straddles midnight.
private let now: Date = cal.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!

private func dayString(_ offset: Int) -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone.current
    return f.string(from: cal.date(byAdding: .day, value: offset, to: now)!)
}

private func stage(_ title: String, dueIn days: Int?, tasks: Int = 2) -> ProjectStage {
    ProjectStage(title: title, deadline: days.map(dayString),
                 tasks: (0..<tasks).map { ProjectTask(title: "Task \($0)") })
}

private func project(_ name: String, _ stages: [ProjectStage]) -> Project {
    Project(definition: ProjectDefinition(name: name, stages: stages))
}

private func reminderOn(_ stage: ProjectStage, weekdays: Set<Int> = [2, 3, 4, 5, 6]) -> StageNotificationPref {
    StageNotificationPref(id: stage.id, isEnabled: true, hour: 9, minute: 0, weekdays: weekdays)
}

// MARK: - Scheduling decision

@MainActor
struct NotificationPlannerTests {

    @Test func remindersCoverEveryProject() {
        let a = stage("Proposal", dueIn: 20)
        let b = stage("Lit review", dueIn: 30)
        let p1 = project("Thesis", [a])
        let p2 = project("Module essay", [b])
        let plan = NotificationPlanner.plan(
            projects: [p1, p2],
            prefs: [a.id: reminderOn(a), b.id: reminderOn(b)],
            records: [:], deadlineAlerts: false, now: now)
        let stages = Set(plan.requests.map(\.stageID))
        #expect(stages == [a.id, b.id])
        #expect(plan.requests.count == 10)
        #expect(plan.requests.allSatisfy { $0.kind == .reminder })
        #expect(plan.droppedCount == 0)
    }

    @Test func doneStagesAreSkipped() {
        let done = stage("Proposal", dueIn: 5)
        let open = stage("Lit review", dueIn: 30)
        var p = project("Thesis", [done, open])
        for task in done.tasks { p.setTask(task.id, done: true) }
        let plan = NotificationPlanner.plan(
            projects: [p],
            prefs: [done.id: reminderOn(done), open.id: reminderOn(open)],
            records: [:], deadlineAlerts: true, now: now)
        #expect(!plan.requests.contains { $0.stageID == done.id })
        #expect(plan.requests.contains { $0.stageID == open.id && $0.kind == .reminder })
        #expect(plan.requests.contains { $0.stageID == open.id && $0.kind == .deadlineAlert })
    }

    @Test func reopeningAStageBringsItsRemindersBack() {
        let s = stage("Proposal", dueIn: 5)
        var p = project("Thesis", [s])
        for task in s.tasks { p.setTask(task.id, done: true) }
        let prefs = [s.id: reminderOn(s)]
        #expect(NotificationPlanner.plan(projects: [p], prefs: prefs, records: [:],
                                         deadlineAlerts: false, now: now).requests.isEmpty)
        p.setTask(s.tasks[0].id, done: false)
        #expect(NotificationPlanner.plan(projects: [p], prefs: prefs, records: [:],
                                         deadlineAlerts: false, now: now).requests.count == 5)
    }

    @Test func disabledPrefsScheduleNothing() {
        let s = stage("Proposal", dueIn: 20)
        var pref = reminderOn(s)
        pref.isEnabled = false
        let plan = NotificationPlanner.plan(projects: [project("Thesis", [s])], prefs: [s.id: pref],
                                            records: [:], deadlineAlerts: false, now: now)
        #expect(plan.requests.isEmpty)
    }

    @Test func capKeepsNearestDeadlinesFirst() {
        // 20 stages x 5 weekdays = 100 reminders, more than the limit of 64.
        let stages = (0..<20).map { stage("Stage \($0)", dueIn: 40 - $0) }
        let p = project("Thesis", stages)
        var prefs: [UUID: StageNotificationPref] = [:]
        for s in stages { prefs[s.id] = reminderOn(s) }
        let plan = NotificationPlanner.plan(projects: [p], prefs: prefs, records: [:],
                                            deadlineAlerts: false, now: now)
        #expect(plan.requests.count <= NotificationPlanner.pendingLimit)
        #expect(plan.requests.count == 60)   // 12 whole stages of 5
        #expect(plan.droppedCount == 40)
        // The kept stages are the 12 with the nearest deadlines (the last 12).
        let kept = Set(plan.requests.map(\.stageID))
        #expect(kept == Set(stages.suffix(12).map(\.id)))
        // No stage is left with a partial week.
        for id in kept {
            #expect(plan.requests.filter { $0.stageID == id }.count == 5)
        }
    }

    @Test func capCountsDeadlineAlertsToo() {
        let stages = (0..<40).map { stage("Stage \($0)", dueIn: 10 + $0) }
        let plan = NotificationPlanner.plan(projects: [project("Thesis", stages)], prefs: [:],
                                            records: [:], deadlineAlerts: true, now: now)
        #expect(plan.requests.count == 64)
        #expect(plan.droppedCount == 16)
        // The nearest deadline's alerts are in; the furthest's are not.
        #expect(plan.requests.contains { $0.stageID == stages[0].id })
        #expect(!plan.requests.contains { $0.stageID == stages[39].id })
    }

    @Test func noDeadlineStagesComeLast() {
        let undated = stage("Someday", dueIn: nil)
        let dated = (0..<13).map { stage("Stage \($0)", dueIn: 10 + $0) }
        var prefs: [UUID: StageNotificationPref] = [undated.id: reminderOn(undated)]
        for s in dated { prefs[s.id] = reminderOn(s) }
        let plan = NotificationPlanner.plan(projects: [project("Thesis", [undated] + dated)],
                                            prefs: prefs, records: [:], deadlineAlerts: false, now: now)
        #expect(!plan.requests.contains { $0.stageID == undated.id })
    }

    @Test func deadlineAlertDatesAre7DaysAnd1DayBeforeAt9() throws {
        let s = stage("Lit review", dueIn: 10)
        let plan = NotificationPlanner.plan(projects: [project("Thesis", [s])], prefs: [:],
                                            records: [:], deadlineAlerts: true, now: now)
        let alerts = plan.requests.filter { $0.kind == .deadlineAlert }
        #expect(alerts.count == 2)
        let deadline = try #require(s.deadlineDate)
        for (lead, id) in [(7, "fyp-deadline-\(s.id.uuidString)-d7"), (1, "fyp-deadline-\(s.id.uuidString)-d1")] {
            let alert = try #require(alerts.first { $0.id == id })
            let fire = try #require(alert.fireDate)
            let expectedDay = cal.date(byAdding: .day, value: -lead, to: deadline)!
            #expect(cal.isDate(fire, inSameDayAs: expectedDay))
            #expect(cal.component(.hour, from: fire) == 9)
            #expect(cal.component(.minute, from: fire) == 0)
            if case .once(let comps) = alert.trigger {
                #expect(comps.hour == 9)
                #expect(comps.day == cal.component(.day, from: expectedDay))
            } else {
                Issue.record("Deadline alerts must fire once")
            }
        }
    }

    @Test func pastAlertsAreNotScheduled() {
        // Due in 3 days: the 7-day alert is already in the past.
        let s = stage("Lit review", dueIn: 3)
        let plan = NotificationPlanner.plan(projects: [project("Thesis", [s])], prefs: [:],
                                            records: [:], deadlineAlerts: true, now: now)
        #expect(plan.requests.map(\.id) == ["fyp-deadline-\(s.id.uuidString)-d1"])
        // Due tomorrow at noon: today's 09:00 alert has passed too.
        let tomorrow = stage("Draft", dueIn: 1)
        #expect(NotificationPlanner.plan(projects: [project("Thesis", [tomorrow])], prefs: [:],
                                         records: [:], deadlineAlerts: true, now: now).requests.isEmpty)
    }

    @Test func alertsOffSchedulesNoAlerts() {
        let s = stage("Lit review", dueIn: 10)
        let plan = NotificationPlanner.plan(projects: [project("Thesis", [s])], prefs: [:],
                                            records: [:], deadlineAlerts: false, now: now)
        #expect(plan.requests.isEmpty)
    }

    @Test func remindersAndAlertsUseDistinctIdentifiers() {
        let s = stage("Lit review", dueIn: 10)
        let plan = NotificationPlanner.plan(projects: [project("Thesis", [s])], prefs: [s.id: reminderOn(s)],
                                            records: [:], deadlineAlerts: true, now: now)
        let ids = plan.requests.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(plan.requests.filter { $0.kind == .reminder }.allSatisfy { $0.id.hasPrefix("fyp-stage-") })
        #expect(plan.requests.filter { $0.kind == .deadlineAlert }.allSatisfy { $0.id.hasPrefix("fyp-deadline-") })
    }

    @Test func dueTimeIsMentioned() {
        let s = stage("Lit review", dueIn: 10)
        let p = project("Thesis", [s])
        var recs = ProjectRecords()
        recs.setDueTime("13:00", for: s.id)
        let plan = NotificationPlanner.plan(projects: [p], prefs: [s.id: reminderOn(s)],
                                            records: [p.id: recs], deadlineAlerts: true, now: now)
        let tomorrow = plan.requests.first { $0.id.hasSuffix("-d1") }
        #expect(tomorrow?.title == "Due tomorrow")
        #expect(tomorrow?.body == "Lit review is due tomorrow at 13:00.")
        let week = plan.requests.first { $0.id.hasSuffix("-d7") }
        #expect(week?.title == "Due in 7 days")
        #expect(week?.body.hasPrefix("Lit review is due in 7 days, on ") == true)
        #expect(week?.body.hasSuffix(" at 13:00.") == true)
        #expect(plan.requests.first { $0.kind == .reminder }?.subtitle.hasSuffix("at 13:00") == true)
    }

    @Test func noDueTimeMeansNoTime() {
        let s = stage("Lit review", dueIn: 10)
        let plan = NotificationPlanner.plan(projects: [project("Thesis", [s])], prefs: [:],
                                            records: [:], deadlineAlerts: true, now: now)
        #expect(plan.requests.first { $0.id.hasSuffix("-d1") }?.body == "Lit review is due tomorrow.")
    }

    @Test func projectNameOnlyWithSeveralProjects() {
        let a = stage("Proposal", dueIn: 10)
        let single = NotificationPlanner.plan(projects: [project("Thesis", [a])], prefs: [a.id: reminderOn(a)],
                                              records: [:], deadlineAlerts: true, now: now)
        #expect(single.requests.allSatisfy { !$0.subtitle.contains("Thesis") && !$0.body.contains("Thesis") })

        let b = stage("Essay", dueIn: 12)
        let multi = NotificationPlanner.plan(
            projects: [project("Thesis", [a]), project("Module", [b])],
            prefs: [a.id: reminderOn(a)], records: [:], deadlineAlerts: true, now: now)
        for request in multi.requests where request.stageID == a.id {
            #expect(request.subtitle.contains("Thesis"))
        }
        for request in multi.requests where request.stageID == b.id {
            #expect(request.subtitle.contains("Module"))
        }
    }

    @Test func notificationTextHasNoEmDashes() {
        let s = stage("Lit review", dueIn: 10)
        let p = project("Thesis", [s])
        var recs = ProjectRecords()
        recs.setDueTime("08:30", for: s.id)
        let plan = NotificationPlanner.plan(
            projects: [p, project("Other", [stage("X", dueIn: 9)])],
            prefs: [s.id: reminderOn(s)], records: [p.id: recs], deadlineAlerts: true, now: now)
        for r in plan.requests {
            #expect(!(r.title + r.subtitle + r.body).contains("\u{2014}"))
        }
    }
}

// MARK: - Due wording and Siri sentence

@MainActor
struct DueWordingTests {
    @Test func dueTextWithTimeWording() {
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now)!
        let inFive = cal.date(byAdding: .day, value: 5, to: now)!
        let past = cal.date(byAdding: .day, value: -2, to: now)!
        #expect(dueTextWithTime(for: tomorrow, time: "13:00", from: now) == "Due tomorrow at 13:00")
        #expect(dueTextWithTime(for: inFive, time: "9:5", from: now) == "Due in 5 days at 09:05")
        #expect(dueTextWithTime(for: tomorrow, time: nil, from: now) == "Due tomorrow")
        #expect(dueTextWithTime(for: tomorrow, time: "25:00", from: now) == "Due tomorrow")
        #expect(dueTextWithTime(for: past, time: "13:00", from: now) == "Overdue by 2 days")
        #expect(dueTextWithTime(for: nil, time: "13:00", from: now) == "No deadline")
    }

    @Test func nextDeadlinePrefersActiveProject() {
        let a = stage("Proposal", dueIn: 30)
        let b = stage("Essay", dueIn: 2)
        let p1 = project("Thesis", [a])
        let p2 = project("Module", [b])
        let pick = NextDeadlineFinder.next(projects: [p1, p2], activeID: p1.id, records: [:])
        #expect(pick?.stage.id == a.id)
        #expect(NextDeadlineFinder.sentence(for: pick, projectCount: 2, records: [:], today: now)
                == "Next up in Thesis: Proposal, due in 30 days.")
    }

    @Test func nextDeadlineFallsBackToSoonestAcrossProjects() {
        let a = stage("Proposal", dueIn: 5)
        var p1 = project("Thesis", [a])
        for t in a.tasks { p1.setTask(t.id, done: true) }
        let late = stage("Essay", dueIn: 9)
        let soon = stage("Poster", dueIn: 4)
        let p2 = project("Module", [late])
        let p3 = project("Lab", [soon])
        let pick = NextDeadlineFinder.next(projects: [p1, p2, p3], activeID: p1.id, records: [:])
        #expect(pick?.stage.id == soon.id)
    }

    @Test func nextDeadlineSentenceWithTimeAndEdgeCases() {
        let s = stage("Lit review", dueIn: 1)
        let p = project("Thesis", [s])
        var recs = ProjectRecords()
        recs.setDueTime("13:00", for: s.id)
        let pick = NextDeadlineFinder.next(projects: [p], activeID: p.id, records: [p.id: recs])
        #expect(NextDeadlineFinder.sentence(for: pick, projectCount: 1, records: [p.id: recs], today: now)
                == "Next up: Lit review, due tomorrow at 13:00.")
        #expect(NextDeadlineFinder.sentence(for: nil, projectCount: 0, records: [:]) == "You don't have any projects yet.")
        #expect(NextDeadlineFinder.sentence(for: nil, projectCount: 1, records: [:]) == "Every stage is done. Nothing is due.")
    }
}

// MARK: - Expanded stages per project

@MainActor
struct ExpandedStageStoreTests {
    private func freshDefaults() -> UserDefaults {
        let name = "RemindersTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func newProjectExpandsOnlyUnfinishedStages() {
        let done = stage("Proposal", dueIn: -5)
        let open = stage("Lit review", dueIn: 10)
        var p = project("Thesis", [done, open])
        for t in done.tasks { p.setTask(t.id, done: true) }
        #expect(ExpandedStageStore.defaultExpanded(for: p) == [open.id])
        #expect(ExpandedStageStore.load(for: p, defaults: freshDefaults()) == [open.id])
    }

    @Test func stateIsRememberedPerProject() {
        let defaults = freshDefaults()
        let a1 = stage("A1", dueIn: 1), a2 = stage("A2", dueIn: 2)
        let b1 = stage("B1", dueIn: 3), b2 = stage("B2", dueIn: 4)
        let pa = project("A", [a1, a2])
        let pb = project("B", [b1, b2])
        ExpandedStageStore.save([a2.id], for: pa.id, defaults: defaults)
        ExpandedStageStore.save([], for: pb.id, defaults: defaults)
        #expect(ExpandedStageStore.load(for: pa, defaults: defaults) == [a2.id])
        // Everything collapsed is a saved state too, not "no state".
        #expect(ExpandedStageStore.load(for: pb, defaults: defaults) == [])
    }

    @Test func legacyKeyIsStillRead() {
        let defaults = freshDefaults()
        let a1 = stage("A1", dueIn: 1), a2 = stage("A2", dueIn: 2)
        let pa = project("A", [a1, a2])
        defaults.set([a1.id.uuidString], forKey: "fyp-expanded-stages-v2")
        #expect(ExpandedStageStore.load(for: pa, defaults: defaults) == [a1.id])
        // The old list belongs to another project: fall back to the default.
        let other = project("B", [stage("B1", dueIn: 3)])
        #expect(ExpandedStageStore.load(for: other, defaults: defaults)
                == ExpandedStageStore.defaultExpanded(for: other))
    }

    @Test func removeForgetsProject() {
        let defaults = freshDefaults()
        let a1 = stage("A1", dueIn: 1)
        let pa = project("A", [a1])
        ExpandedStageStore.save([], for: pa.id, defaults: defaults)
        ExpandedStageStore.remove(projectID: pa.id, defaults: defaults)
        defaults.removeObject(forKey: "fyp-expanded-stages-v2")
        #expect(ExpandedStageStore.load(for: pa, defaults: defaults) == [a1.id])
    }
}
