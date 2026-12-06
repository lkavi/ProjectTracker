import Foundation
import Testing
@testable import ProjectTracker

// MARK: - Weight and percent parsing

@MainActor
struct GradeParsingTests {
    @Test func readsCommonWeightSpellings() {
        #expect(GradeMath.weight(from: "15%") == 15)
        #expect(GradeMath.weight(from: "15") == 15)
        #expect(GradeMath.weight(from: "15 %") == 15)
        #expect(GradeMath.weight(from: " 15.5% ") == 15.5)
        #expect(GradeMath.weight(from: "15,5%") == 15.5)
        #expect(GradeMath.weight(from: "Worth 20% of the module") == 20)
    }

    @Test func rejectsUnusableWeights() {
        #expect(GradeMath.weight(from: nil) == nil)
        #expect(GradeMath.weight(from: "") == nil)
        #expect(GradeMath.weight(from: "formative") == nil)
        #expect(GradeMath.weight(from: "0%") == nil)
        #expect(GradeMath.weight(from: "-5%") == nil)
        #expect(GradeMath.weight(from: "120%") == nil)
    }

    @Test func readsMarks() {
        #expect(GradeMath.percent(from: "68") == 68)
        #expect(GradeMath.percent(from: "68%") == 68)
        #expect(GradeMath.percent(from: "0") == 0)
        #expect(GradeMath.percent(from: "100") == 100)
        #expect(GradeMath.percent(from: "101") == nil)
        #expect(GradeMath.percent(from: "abc") == nil)
    }
}

// MARK: - Summary maths

@MainActor
struct GradeSummaryTests {
    private func stage(_ weight: String?) -> ProjectStage {
        ProjectStage(title: "Stage", weight: weight, tasks: [ProjectTask(title: "Task")])
    }

    private func marks(_ pairs: [(ProjectStage, Double)]) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: pairs.map { ($0.0.id.uuidString, $0.1) })
    }

    @Test func noWeightsMeansNoSummary() {
        let stages = [stage(nil), stage("formative")]
        #expect(GradeMath.summary(stages: stages, marks: [:], target: 70) == nil)
    }

    @Test func weightedGradeSoFar() throws {
        let a = stage("20%"), b = stage("25%"), c = stage("55%")
        let s = try #require(GradeMath.summary(stages: [a, b, c],
                                               marks: marks([(a, 60), (b, 80)]),
                                               target: nil))
        #expect(s.totalWeight == 100)
        #expect(!s.isRelative)
        #expect(s.markedWeight == 45)
        #expect(abs(s.markedShare - 45) < 0.001)
        // (20×60 + 25×80) / 45 = 71.1
        #expect(abs((s.averageSoFar ?? 0) - 3200.0 / 45) < 0.001)
        #expect(abs(s.secured - 32) < 0.001)
        #expect(s.outcome == .noTarget)
    }

    @Test func averageNeededOnTheRest() throws {
        let a = stage("20%"), b = stage("25%"), c = stage("55%")
        let s = try #require(GradeMath.summary(stages: [a, b, c],
                                               marks: marks([(a, 60), (b, 80)]),
                                               target: 70))
        // Need 70 points, have 32, so 38 over 55 weight = 69.09...
        guard case .needs(let average) = s.outcome else {
            Issue.record("expected .needs, got \(s.outcome)")
            return
        }
        #expect(abs(average - 38.0 / 55 * 100) < 0.001)
        #expect(s.sentence.hasPrefix("You need an average of"))
        #expect(s.sentence.contains("on the remaining 55%"))
        #expect(s.sentence.hasSuffix("to reach 70%."))
    }

    @Test func nothingMarkedYetNeedsTheTargetItself() throws {
        let a = stage("40%"), b = stage("60%")
        let s = try #require(GradeMath.summary(stages: [a, b], marks: [:], target: 60))
        #expect(s.averageSoFar == nil)
        guard case .needs(let average) = s.outcome else {
            Issue.record("expected .needs, got \(s.outcome)")
            return
        }
        #expect(abs(average - 60) < 0.001)
    }

    @Test func weightsNotSummingTo100WorkRelativeToTheTotal() throws {
        let a = stage("20%"), b = stage("30%")
        let s = try #require(GradeMath.summary(stages: [a, b], marks: marks([(a, 50)]), target: 60))
        #expect(s.totalWeight == 50)
        #expect(s.isRelative)
        #expect(s.weightNote != nil)
        #expect(abs(s.markedShare - 40) < 0.001)
        // Need 0.6 × 50 = 30 points, have 10, so 20 over 30 weight = 66.7
        guard case .needs(let average) = s.outcome else {
            Issue.record("expected .needs, got \(s.outcome)")
            return
        }
        #expect(abs(average - 200.0 / 3) < 0.001)
    }

    @Test func targetAlreadySecured() throws {
        let a = stage("60%"), b = stage("40%")
        let s = try #require(GradeMath.summary(stages: [a, b], marks: marks([(a, 90)]), target: 50))
        #expect(s.outcome == .secured)
        #expect(s.sentence.contains("already secured"))
    }

    @Test func targetNoLongerReachable() throws {
        let a = stage("60%"), b = stage("40%")
        let s = try #require(GradeMath.summary(stages: [a, b], marks: marks([(a, 30)]), target: 70))
        // Best possible: 18 + 40 = 58
        guard case .unreachable(let best) = s.outcome else {
            Issue.record("expected .unreachable, got \(s.outcome)")
            return
        }
        #expect(abs(best - 58) < 0.001)
        #expect(s.sentence.contains("out of reach"))
    }

    @Test func allStagesMarked() throws {
        let a = stage("50%"), b = stage("50%")
        let reached = try #require(GradeMath.summary(stages: [a, b], marks: marks([(a, 70), (b, 80)]), target: 70))
        #expect(reached.allMarked)
        #expect(reached.outcome == .finished(reached: true))
        #expect(abs((reached.averageSoFar ?? 0) - 75) < 0.001)

        let missed = try #require(GradeMath.summary(stages: [a, b], marks: marks([(a, 50), (b, 60)]), target: 70))
        #expect(missed.outcome == .finished(reached: false))
    }

    @Test func marksOnUnweightedStagesAreIgnored() throws {
        let a = stage("100%"), b = stage(nil)
        let s = try #require(GradeMath.summary(stages: [a, b], marks: marks([(b, 90)]), target: nil))
        #expect(s.items.count == 1)
        #expect(s.markedWeight == 0)
    }
}

// MARK: - Deadline and finished wording

@MainActor
struct StageDateTextTests {
    private let cal = Calendar.current

    @Test func finishedRelativeToDeadline() {
        let deadline = cal.startOfDay(for: Date())
        let day = { (offset: Int) in self.cal.date(byAdding: .day, value: offset, to: deadline)! }
        #expect(StageDateText.finished(on: day(-3), deadline: deadline) == "Finished 3 days early")
        #expect(StageDateText.finished(on: day(-1), deadline: deadline) == "Finished 1 day early")
        #expect(StageDateText.finished(on: day(0).addingTimeInterval(3600 * 15), deadline: deadline) == "Finished on the due date")
        #expect(StageDateText.finished(on: day(1), deadline: deadline) == "Finished 1 day late")
        #expect(StageDateText.finished(on: day(2), deadline: deadline) == "Finished 2 days late")
        #expect(StageDateText.finished(on: deadline, deadline: nil).hasPrefix("Finished "))
    }

    @Test func dueTodayShowsTheTime() throws {
        let today = Date()
        let at = try #require(DueTimeFormat.date(from: "13:00", on: today))
        let time = at.formatted(date: .omitted, time: .shortened)
        #expect(StageDateText.due(deadline: cal.startOfDay(for: today), dueAt: at, from: today) == "Due today at \(time)")
        #expect(StageDateText.due(deadline: cal.startOfDay(for: today), dueAt: nil, from: today) == "Due today")

        let later = cal.date(byAdding: .day, value: 3, to: cal.startOfDay(for: today))!
        let laterAt = try #require(DueTimeFormat.date(from: "13:00", on: later))
        #expect(StageDateText.due(deadline: later, dueAt: laterAt, from: today) == "Due in 3 days")
    }

    @Test func deadlineLineIncludesTheTime() throws {
        let day = cal.startOfDay(for: Date())
        let at = try #require(DueTimeFormat.date(from: "13:00", on: day))
        let date = day.formatted(date: .abbreviated, time: .omitted)
        #expect(StageDateText.deadline(day, dueAt: nil) == date)
        #expect(StageDateText.deadline(day, dueAt: at) == "\(date), \(at.formatted(date: .omitted, time: .shortened))")
    }

    @Test func dueTimeFormatRoundTrips() throws {
        let day = cal.startOfDay(for: Date())
        let at = try #require(DueTimeFormat.date(from: "09:05", on: day))
        #expect(DueTimeFormat.string(from: at) == "09:05")
        #expect(DueTimeFormat.date(from: "25:00", on: day) == nil)
        #expect(DueTimeFormat.date(from: "noon", on: day) == nil)
    }
}
