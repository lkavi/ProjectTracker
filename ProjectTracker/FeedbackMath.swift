import Foundation

// MARK: - Feedback round steps
//
// A round goes: sent to the supervisor, feedback received, revised. These
// pure functions decide where a round is and how long each part took, with
// "today" and the calendar passed in so they can be unit tested.

enum FeedbackStep: Equatable {
    /// Sent, waiting for feedback.
    case waiting
    /// Feedback is back, revising.
    case revising
    /// Revised: the round is finished.
    case revised

    /// Label for the button that moves a round on from this step.
    var nextActionTitle: String {
        switch self {
        case .waiting:  return "Feedback received"
        case .revising: return "Mark revised"
        case .revised:  return "New round"
        }
    }
}

enum FeedbackMath {
    static func step(of round: FeedbackRound) -> FeedbackStep {
        if round.receivedAt != nil && round.revisedAt != nil { return .revised }
        if round.receivedAt != nil { return .revising }
        return .waiting
    }

    /// Whole calendar days between two dates, never negative.
    static func days(from start: Date, to end: Date, calendar: Calendar = .current) -> Int {
        let d = calendar.dateComponents([.day],
                                        from: calendar.startOfDay(for: start),
                                        to: calendar.startOfDay(for: end)).day ?? 0
        return max(0, d)
    }

    /// Days since the round was sent, while still waiting for feedback.
    static func waitingDays(_ round: FeedbackRound, today: Date, calendar: Calendar = .current) -> Int? {
        guard step(of: round) == .waiting else { return nil }
        return days(from: round.sentAt, to: today, calendar: calendar)
    }

    /// Days from sending to getting feedback back.
    static func turnaroundDays(_ round: FeedbackRound, calendar: Calendar = .current) -> Int? {
        guard let received = round.receivedAt else { return nil }
        return days(from: round.sentAt, to: received, calendar: calendar)
    }

    /// Days from getting feedback to finishing the revision.
    static func revisionDays(_ round: FeedbackRound, calendar: Calendar = .current) -> Int? {
        guard let received = round.receivedAt, let revised = round.revisedAt else { return nil }
        return days(from: received, to: revised, calendar: calendar)
    }

    /// Mean feedback turnaround over the rounds that have one, rounded.
    static func averageTurnaround(_ rounds: [FeedbackRound], calendar: Calendar = .current) -> Int? {
        let values = rounds.compactMap { turnaroundDays($0, calendar: calendar) }
        guard !values.isEmpty else { return nil }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    /// Moves a round to its next step, dated `date` (never before the step
    /// before it). A finished round is left alone.
    static func advance(_ round: inout FeedbackRound, on date: Date) {
        switch step(of: round) {
        case .waiting:
            round.receivedAt = max(date, round.sentAt)
        case .revising:
            round.revisedAt = max(date, round.receivedAt ?? round.sentAt)
        case .revised:
            break
        }
    }

    /// Keeps a round's dates in order after editing: feedback can't come back
    /// before it was sent, and a round can't be revised before feedback.
    /// The note is trimmed unless `keepingNote` (while it's still being typed).
    static func normalized(_ round: FeedbackRound, keepingNote: Bool = false) -> FeedbackRound {
        var r = round
        if let received = r.receivedAt, received < r.sentAt { r.receivedAt = r.sentAt }
        if r.receivedAt == nil { r.revisedAt = nil }
        if let revised = r.revisedAt, let received = r.receivedAt, revised < received { r.revisedAt = received }
        if !keepingNote { r.note = r.note.trimmingCharacters(in: .whitespacesAndNewlines) }
        return r
    }

    // MARK: Wording

    static func dayCount(_ n: Int) -> String { n == 1 ? "1 day" : "\(n) days" }

    private static func shortDate(_ date: Date, today: Date, calendar: Calendar) -> String {
        calendar.isDate(date, inSameDayAs: today) ? "today" : WritingMath.shortDate(date)
    }

    /// One compact line for the latest round of a stage, e.g.
    /// "Round 2 · Sent 4 Mar · Waiting 6 days".
    static func statusLine(rounds: [FeedbackRound], today: Date, calendar: Calendar = .current) -> String {
        guard let round = rounds.last else { return "" }
        let number = rounds.count
        switch step(of: round) {
        case .waiting:
            let waited = waitingDays(round, today: today, calendar: calendar) ?? 0
            let sent = "Round \(number) · Sent \(shortDate(round.sentAt, today: today, calendar: calendar))"
            return waited == 0 ? sent : sent + " · Waiting \(dayCount(waited))"
        case .revising:
            let took = turnaroundDays(round, calendar: calendar) ?? 0
            return "Round \(number) · Feedback back in \(dayCount(took)) · Revising"
        case .revised:
            let revised = round.revisedAt.map { shortDate($0, today: today, calendar: calendar) } ?? ""
            var line = number == 1
                ? "1 round · Revised \(revised)"
                : "\(number) rounds · Last revised \(revised)"
            if let average = averageTurnaround(rounds, calendar: calendar) {
                line += number == 1
                    ? " · Feedback took \(dayCount(average))"
                    : " · Feedback took \(dayCount(average)) on average"
            }
            return line
        }
    }
}
