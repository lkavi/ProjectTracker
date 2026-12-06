import Foundation

// MARK: - Word count maths
//
// Pure functions behind the writing row and the word log, with "today" and
// the calendar passed in so they can be unit tested.

/// What the writing row says about the pace needed to reach a word target.
enum WritingGuidance: Equatable {
    /// The logged total has reached the target.
    case reached
    /// The stage has no deadline, so there's no pace to suggest.
    case noDeadline(remaining: Int)
    /// About `wordsPerDay` a day until the person's target date.
    case perDay(wordsPerDay: Int, by: Date)
    /// The target date is today.
    case targetToday(remaining: Int)
    /// The target date has passed but the deadline hasn't: pace to the deadline.
    case pastTarget(wordsPerDay: Int, deadline: Date)
    /// The deadline is today.
    case dueToday(remaining: Int)
    /// The deadline has passed.
    case overdue(remaining: Int)
}

enum WritingMath {
    /// Share of the target written, clamped to 0...1. Zero when there's no usable target.
    static func progress(words: Int, target: Int) -> Double {
        guard target > 0 else { return 0 }
        return min(1, max(0, Double(words) / Double(target)))
    }

    static func remaining(words: Int, target: Int) -> Int {
        max(0, target - words)
    }

    /// Whole calendar days from `today` to `date` (negative when `date` is past).
    static func days(from today: Date, to date: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day],
                                from: calendar.startOfDay(for: today),
                                to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// Words a day needed to write `remaining` words over `days` days, rounded up.
    /// With no days left the whole remainder is due at once.
    static func wordsPerDay(remaining: Int, days: Int) -> Int {
        guard remaining > 0 else { return 0 }
        guard days > 0 else { return remaining }
        return (remaining + days - 1) / days
    }

    /// A friendlier figure for "about N words a day": from 100 up, rounded up
    /// to the next ten so it doesn't read as falsely precise.
    static func displayRate(_ wordsPerDay: Int) -> Int {
        guard wordsPerDay >= 100 else { return wordsPerDay }
        return ((wordsPerDay + 9) / 10) * 10
    }

    /// Pace guidance for a stage. `targetDate` is the deadline minus the
    /// person's buffer days; both are nil when the stage has no deadline.
    ///
    /// Days are counted from today up to the target date, so a target date
    /// three days away gives today and the next two days to write in.
    static func guidance(words: Int, target: Int, targetDate: Date?, deadline: Date?,
                         today: Date, calendar: Calendar = .current) -> WritingGuidance {
        let left = remaining(words: words, target: target)
        guard left > 0 else { return .reached }
        guard let deadline else { return .noDeadline(remaining: left) }
        let target = targetDate ?? deadline

        let toDeadline = days(from: today, to: deadline, calendar: calendar)
        if toDeadline < 0 { return .overdue(remaining: left) }
        if toDeadline == 0 { return .dueToday(remaining: left) }

        let toTarget = days(from: today, to: target, calendar: calendar)
        if toTarget > 0 {
            return .perDay(wordsPerDay: wordsPerDay(remaining: left, days: toTarget), by: target)
        }
        if toTarget == 0 { return .targetToday(remaining: left) }
        return .pastTarget(wordsPerDay: wordsPerDay(remaining: left, days: toDeadline), deadline: deadline)
    }

    /// One plain sentence for the row.
    static func sentence(for guidance: WritingGuidance) -> String {
        switch guidance {
        case .reached:
            return "Target reached."
        case .noDeadline(let left):
            return "\(words(left)) to go. This stage has no deadline."
        case .perDay(let rate, let date):
            return "About \(words(displayRate(rate))) a day to finish by \(shortDate(date))."
        case .targetToday(let left):
            return "Today is your target date, with \(words(left)) to go."
        case .pastTarget(let rate, let deadline):
            return "Past your target date, so about \(words(displayRate(rate))) a day to make the \(shortDate(deadline)) deadline."
        case .dueToday(let left):
            return "Due today, with \(words(left)) to go."
        case .overdue(let left):
            return "The deadline has passed, with \(words(left)) to go."
        }
    }

    /// "1 word" / "1,200 words".
    static func words(_ count: Int) -> String {
        count == 1 ? "1 word" : "\(count.formatted()) words"
    }

    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated))
    }

    // MARK: Streak

    /// Consecutive days, ending today, on which the project's total logged
    /// words went up. If nothing went up today yet the run may end yesterday,
    /// so a streak isn't shown as broken before the person has written today.
    ///
    /// The project total on a day is the sum, over stages, of each stage's
    /// latest logged total on or before that day. Entries after `today` are
    /// ignored.
    static func streak(entries: [WordEntry], today: Date, calendar: Calendar = .current) -> Int {
        let todayStart = calendar.startOfDay(for: today)
        let sorted = entries
            .filter { calendar.startOfDay(for: $0.date) <= todayStart }
            .sorted { $0.date < $1.date }
        guard !sorted.isEmpty else { return 0 }

        var latest: [UUID: Int] = [:]
        var previousTotal = 0
        var wentUp: Set<Date> = []
        var index = 0
        while index < sorted.count {
            let day = calendar.startOfDay(for: sorted[index].date)
            while index < sorted.count && calendar.startOfDay(for: sorted[index].date) == day {
                latest[sorted[index].stageID] = sorted[index].count
                index += 1
            }
            let total = latest.values.reduce(0, +)
            if total > previousTotal { wentUp.insert(day) }
            previousTotal = total
        }

        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: todayStart) else { return 0 }
        var cursor = wentUp.contains(todayStart) ? todayStart : yesterday
        var count = 0
        while wentUp.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }

    /// The streak is only worth mentioning from two days up.
    static func streakText(_ streak: Int) -> String? {
        streak >= 2 ? "Writing streak: \(streak) days" : nil
    }
}
