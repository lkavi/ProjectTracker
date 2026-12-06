import Foundation
import Testing
@testable import ProjectTracker

// MARK: - Helpers

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/London")!
    return c
}()

/// Noon on a fixed day, offset by whole days, so time zones and DST don't bite.
private func day(_ offset: Int, hour: Int = 12) -> Date {
    let base = cal.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: hour))!
    return cal.date(byAdding: .day, value: offset, to: base)!
}

private let today = day(0)

// MARK: - Word targets

@MainActor
struct WritingMathTests {
    @Test func progressIsClamped() {
        #expect(WritingMath.progress(words: 0, target: 1000) == 0)
        #expect(WritingMath.progress(words: 250, target: 1000) == 0.25)
        #expect(WritingMath.progress(words: 1500, target: 1000) == 1)
        #expect(WritingMath.progress(words: 100, target: 0) == 0)
    }

    @Test func wordsPerDayRoundsUp() {
        #expect(WritingMath.wordsPerDay(remaining: 1000, days: 3) == 334)
        #expect(WritingMath.wordsPerDay(remaining: 900, days: 3) == 300)
        #expect(WritingMath.wordsPerDay(remaining: 500, days: 0) == 500)
        #expect(WritingMath.wordsPerDay(remaining: 0, days: 5) == 0)
    }

    @Test func displayRateRoundsLargeFiguresToTens() {
        #expect(WritingMath.displayRate(42) == 42)
        #expect(WritingMath.displayRate(312) == 320)
        #expect(WritingMath.displayRate(320) == 320)
    }

    @Test func guidancePerDayUntilTargetDate() {
        let g = WritingMath.guidance(words: 2000, target: 8000, targetDate: day(10), deadline: day(13),
                                     today: today, calendar: cal)
        #expect(g == .perDay(wordsPerDay: 600, by: day(10)))
        #expect(WritingMath.sentence(for: g).hasPrefix("About 600 words a day to finish by "))
    }

    @Test func guidanceWhenNothingLoggedUsesWholeTarget() {
        let g = WritingMath.guidance(words: 0, target: 3000, targetDate: day(10), deadline: day(10),
                                     today: today, calendar: cal)
        #expect(g == .perDay(wordsPerDay: 300, by: day(10)))
    }

    @Test func guidanceTargetReached() {
        let g = WritingMath.guidance(words: 8100, target: 8000, targetDate: day(-3), deadline: day(-1),
                                     today: today, calendar: cal)
        #expect(g == .reached)
        #expect(WritingMath.sentence(for: g) == "Target reached.")
    }

    @Test func guidanceWithoutDeadline() {
        let g = WritingMath.guidance(words: 500, target: 2000, targetDate: nil, deadline: nil,
                                     today: today, calendar: cal)
        #expect(g == .noDeadline(remaining: 1500))
        #expect(WritingMath.sentence(for: g) == "1,500 words to go. This stage has no deadline.")
    }

    @Test func guidanceTargetDateToday() {
        let g = WritingMath.guidance(words: 500, target: 2000, targetDate: day(0, hour: 0), deadline: day(3),
                                     today: today, calendar: cal)
        #expect(g == .targetToday(remaining: 1500))
    }

    @Test func guidancePastTargetPacesToDeadline() {
        let g = WritingMath.guidance(words: 0, target: 1000, targetDate: day(-1), deadline: day(2),
                                     today: today, calendar: cal)
        #expect(g == .pastTarget(wordsPerDay: 500, deadline: day(2)))
    }

    @Test func guidanceDueTodayAndOverdue() {
        #expect(WritingMath.guidance(words: 0, target: 1000, targetDate: day(-3), deadline: day(0),
                                     today: today, calendar: cal) == .dueToday(remaining: 1000))
        #expect(WritingMath.guidance(words: 400, target: 1000, targetDate: day(-5), deadline: day(-2),
                                     today: today, calendar: cal) == .overdue(remaining: 600))
    }

    @Test func singularWord() {
        #expect(WritingMath.words(1) == "1 word")
        #expect(WritingMath.words(1200) == "1,200 words")
    }
}

// MARK: - Streak

@MainActor
struct WritingStreakTests {
    private let a = UUID()
    private let b = UUID()

    private func entry(_ stage: UUID, _ offset: Int, _ count: Int) -> WordEntry {
        WordEntry(stageID: stage, date: day(offset), count: count)
    }

    @Test func emptyLogHasNoStreak() {
        #expect(WritingMath.streak(entries: [], today: today, calendar: cal) == 0)
    }

    @Test func consecutiveIncreasesEndingToday() {
        let log = [entry(a, -2, 100), entry(a, -1, 300), entry(a, 0, 450)]
        #expect(WritingMath.streak(entries: log, today: today, calendar: cal) == 3)
    }

    @Test func streakEndingYesterdayStillCounts() {
        let log = [entry(a, -3, 100), entry(a, -2, 200), entry(a, -1, 300)]
        #expect(WritingMath.streak(entries: log, today: today, calendar: cal) == 3)
    }

    @Test func gapBreaksStreak() {
        let log = [entry(a, -5, 100), entry(a, -4, 200), entry(a, -1, 300), entry(a, 0, 400)]
        #expect(WritingMath.streak(entries: log, today: today, calendar: cal) == 2)
    }

    @Test func lastWriteTwoDaysAgoIsBroken() {
        let log = [entry(a, -3, 100), entry(a, -2, 200)]
        #expect(WritingMath.streak(entries: log, today: today, calendar: cal) == 0)
    }

    @Test func cuttingTextDoesNotCountAndBreaks() {
        let log = [entry(a, -2, 500), entry(a, -1, 400), entry(a, 0, 450)]
        #expect(WritingMath.streak(entries: log, today: today, calendar: cal) == 1)
    }

    @Test func totalsAreAcrossStages() {
        // Day -1: stage a cuts 50 words but stage b adds 200, so the project total goes up.
        let log = [entry(a, -2, 500), entry(b, -1, 200), entry(a, -1, 450), entry(b, 0, 300)]
        #expect(WritingMath.streak(entries: log, today: today, calendar: cal) == 3)
    }

    @Test func futureEntriesAreIgnored() {
        let log = [entry(a, -1, 100), entry(a, 0, 200), entry(a, 2, 300)]
        #expect(WritingMath.streak(entries: log, today: today, calendar: cal) == 2)
    }

    @Test func streakShownFromTwoDays() {
        #expect(WritingMath.streakText(1) == nil)
        #expect(WritingMath.streakText(2) == "Writing streak: 2 days")
    }
}

// MARK: - Feedback rounds

@MainActor
struct FeedbackMathTests {
    private let stage = UUID()

    @Test func stepsFollowDates() {
        var r = FeedbackRound(stageID: stage, sentAt: day(-6))
        #expect(FeedbackMath.step(of: r) == .waiting)
        r.receivedAt = day(-2)
        #expect(FeedbackMath.step(of: r) == .revising)
        r.revisedAt = day(0)
        #expect(FeedbackMath.step(of: r) == .revised)
    }

    @Test func waitingDaysOnlyWhileWaiting() {
        var r = FeedbackRound(stageID: stage, sentAt: day(-6))
        #expect(FeedbackMath.waitingDays(r, today: today, calendar: cal) == 6)
        r.receivedAt = day(-1)
        #expect(FeedbackMath.waitingDays(r, today: today, calendar: cal) == nil)
    }

    @Test func turnaroundAndRevision() {
        let r = FeedbackRound(stageID: stage, sentAt: day(-10), receivedAt: day(-4), revisedAt: day(-1))
        #expect(FeedbackMath.turnaroundDays(r, calendar: cal) == 6)
        #expect(FeedbackMath.revisionDays(r, calendar: cal) == 3)
    }

    @Test func averageTurnaroundSkipsOpenRounds() {
        let rounds = [
            FeedbackRound(stageID: stage, sentAt: day(-20), receivedAt: day(-16), revisedAt: day(-14)),
            FeedbackRound(stageID: stage, sentAt: day(-10), receivedAt: day(-3), revisedAt: day(-1)),
            FeedbackRound(stageID: stage, sentAt: day(0)),
        ]
        #expect(FeedbackMath.averageTurnaround(rounds, calendar: cal) == 6)   // (4 + 7) / 2 rounded
    }

    @Test func advanceMovesThroughSteps() {
        var r = FeedbackRound(stageID: stage, sentAt: day(-5))
        FeedbackMath.advance(&r, on: day(0))
        #expect(r.receivedAt == day(0))
        FeedbackMath.advance(&r, on: day(1))
        #expect(r.revisedAt == day(1))
        let finished = r
        FeedbackMath.advance(&r, on: day(2))
        #expect(r == finished)
    }

    @Test func advanceNeverGoesBackInTime() {
        var r = FeedbackRound(stageID: stage, sentAt: day(3))
        FeedbackMath.advance(&r, on: day(0))
        #expect(r.receivedAt == day(3))
    }

    @Test func normalizedKeepsDatesInOrder() {
        let r = FeedbackRound(stageID: stage, sentAt: day(0), receivedAt: day(-2), revisedAt: day(-3), note: "  tighten intro \n")
        let n = FeedbackMath.normalized(r)
        #expect(n.receivedAt == day(0))
        #expect(n.revisedAt == day(0))
        #expect(n.note == "tighten intro")

        let orphan = FeedbackRound(stageID: stage, sentAt: day(0), receivedAt: nil, revisedAt: day(2))
        #expect(FeedbackMath.normalized(orphan).revisedAt == nil)
    }

    @Test func statusLineWording() {
        let waiting = [FeedbackRound(stageID: stage, sentAt: day(-20), receivedAt: day(-15), revisedAt: day(-12)),
                       FeedbackRound(stageID: stage, sentAt: day(-6))]
        let line = FeedbackMath.statusLine(rounds: waiting, today: today, calendar: cal)
        #expect(line.hasPrefix("Round 2 · Sent "))
        #expect(line.hasSuffix(" · Waiting 6 days"))

        let sentToday = [FeedbackRound(stageID: stage, sentAt: day(0))]
        #expect(FeedbackMath.statusLine(rounds: sentToday, today: today, calendar: cal) == "Round 1 · Sent today")

        let revising = [FeedbackRound(stageID: stage, sentAt: day(-3), receivedAt: day(-2))]
        #expect(FeedbackMath.statusLine(rounds: revising, today: today, calendar: cal)
                == "Round 1 · Feedback back in 1 day · Revising")

        let done = [FeedbackRound(stageID: stage, sentAt: day(-3), receivedAt: day(-1), revisedAt: day(0))]
        #expect(FeedbackMath.statusLine(rounds: done, today: today, calendar: cal)
                == "1 round · Revised today · Feedback took 2 days")
    }

    @Test func nextActionTitles() {
        #expect(FeedbackStep.waiting.nextActionTitle == "Feedback received")
        #expect(FeedbackStep.revising.nextActionTitle == "Mark revised")
        #expect(FeedbackStep.revised.nextActionTitle == "New round")
    }
}

// MARK: - Number entry

@MainActor
struct WordNumberParsingTests {
    @Test func acceptsSeparators() {
        #expect(WordNumberSheet.parse("8000") == 8000)
        #expect(WordNumberSheet.parse("8,000") == 8000)
        #expect(WordNumberSheet.parse(" 12 500 ") == 12500)
        #expect(WordNumberSheet.parse("") == nil)
        #expect(WordNumberSheet.parse("abc") == nil)
    }
}
