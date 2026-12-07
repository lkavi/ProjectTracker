import Foundation

// MARK: - Grade maths
//
// Pure calculations behind the grade tracker. Weights come from the free-text
// `ProjectStage.weight` ("15%", "15", "15 %", "15.5%"); marks are percentages
// 0...100 keyed by stage UUID string, as stored in `ProjectRecords.marks`.
//
// When the weights don't add up to 100 everything is worked out relative to
// the total weight that is present, so "20%" + "30%" behaves like 40/60.

enum GradeMath {

    /// Reads a weight such as "15%", "15", "15 %", "15.5%" or "15,5%".
    /// Returns nil for missing, unreadable, zero or over-100 weights.
    static func weight(from text: String?) -> Double? {
        guard let value = firstNumber(in: text), value > 0, value <= 100 else { return nil }
        return value
    }

    /// Reads a typed mark or target such as "68", "68%" or "68.5". Must be 0...100.
    static func percent(from text: String?) -> Double? {
        guard let value = firstNumber(in: text), value >= 0, value <= 100 else { return nil }
        return value
    }

    private static func firstNumber(in text: String?) -> Double? {
        guard let text else { return nil }
        let normalised = text.replacingOccurrences(of: ",", with: ".")
        guard let range = normalised.range(of: #"\d+(\.\d+)?|\.\d+"#, options: .regularExpression) else {
            return nil
        }
        // A minus sign right before the number means it is negative: reject it.
        if range.lowerBound > normalised.startIndex,
           normalised[normalised.index(before: range.lowerBound)] == "-" {
            return nil
        }
        return Double(normalised[range])
    }

    /// "68%" or "70.5%". Whole numbers drop the decimal.
    static func format(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded.formatted(.number.precision(.fractionLength(0...1))) + "%"
    }

    /// Points out of 100 without a percent sign: "27.4" or "40".
    static func points(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// One weighted stage with its mark, if any.
    struct Item: Equatable {
        let stage: ProjectStage
        let weight: Double
        let mark: Double?
    }

    /// What the target means for the stages still to be marked.
    enum Outcome: Equatable {
        /// No target set.
        case noTarget
        /// Every weighted stage has a mark; `reached` says whether the target was met.
        case finished(reached: Bool)
        /// The target is met whatever the remaining marks turn out to be.
        case secured
        /// Average needed on the remaining weighted stages, 0...100.
        case needs(average: Double)
        /// Even full marks on the rest fall short. `best` is the most still possible.
        case unreachable(best: Double)
    }

    struct Summary: Equatable {
        let items: [Item]
        let target: Double?
        /// Sum of all parseable weights.
        let totalWeight: Double
        /// Sum of the weights of stages that have a mark.
        let markedWeight: Double
        /// Weight points earned so far (weight × mark / 100, summed).
        let earned: Double

        var remainingWeight: Double { max(0, totalWeight - markedWeight) }
        /// True when the weights don't add up to 100.
        var isRelative: Bool { abs(totalWeight - 100) > 0.01 }
        var hasMarks: Bool { markedWeight > 0 }
        var allMarked: Bool { remainingWeight < 0.0001 }

        /// Average mark across the marked stages, weighted. Nil before any mark.
        var averageSoFar: Double? {
            markedWeight > 0 ? earned / markedWeight * 100 : nil
        }

        /// Share of the total weight that has been marked, 0...100.
        var markedShare: Double { totalWeight > 0 ? markedWeight / totalWeight * 100 : 0 }
        /// Share of the total weight still to be marked, 0...100.
        var remainingShare: Double { max(0, 100 - markedShare) }

        /// Overall grade already banked, as if every unmarked stage scored 0.
        var secured: Double { totalWeight > 0 ? earned / totalWeight * 100 : 0 }
        /// Overall grade if every unmarked stage scored 100.
        var bestPossible: Double {
            totalWeight > 0 ? (earned + remainingWeight) / totalWeight * 100 : 0
        }

        /// Points scored out of the points marked so far, with the whole
        /// project counted as 100: "27.4 / 40". Nil before any mark.
        var scoreText: String? {
            guard hasMarks else { return nil }
            return "\(GradeMath.points(secured)) / \(GradeMath.points(markedShare))"
        }

        /// The same for reading aloud: "27.4 out of 40".
        var scoreSpoken: String? {
            guard hasMarks else { return nil }
            return "\(GradeMath.points(secured)) out of \(GradeMath.points(markedShare))"
        }

        var outcome: Outcome {
            guard let target else { return .noTarget }
            let tolerance = 0.0001
            if allMarked { return .finished(reached: secured + tolerance >= target) }
            if secured + tolerance >= target { return .secured }
            let needed = (target / 100 * totalWeight - earned) / remainingWeight * 100
            if needed > 100 + tolerance { return .unreachable(best: bestPossible) }
            return .needs(average: min(100, max(0, needed)))
        }

        /// One plain sentence about the target.
        var sentence: String {
            switch outcome {
            case .noTarget:
                return hasMarks
                    ? "Set a target to see what you need on the rest."
                    : "Add marks as they come in and set a target to see what you need."
            case .finished(let reached):
                let target = GradeMath.format(self.target ?? 0)
                return reached
                    ? "Every weighted stage is marked. You reached your \(target) target."
                    : "Every weighted stage is marked. You finished below your \(target) target."
            case .secured:
                return "You have already secured \(GradeMath.format(target ?? 0)), whatever happens next."
            case .needs(let average):
                return "You need an average of \(GradeMath.format(average.roundedUpToTenth)) on the remaining \(GradeMath.format(remainingShare)) to reach \(GradeMath.format(target ?? 0))."
            case .unreachable(let best):
                return "\(GradeMath.format(target ?? 0)) is out of reach now. The most you can still reach is \(GradeMath.format(best))."
            }
        }

        /// Explains relative working when the weights don't add up to 100.
        var weightNote: String? {
            guard isRelative else { return nil }
            return "The weights add up to \(GradeMath.format(totalWeight)), not 100%, so everything here is worked out of \(GradeMath.format(totalWeight))."
        }
    }

    /// Nil when no stage has a parseable weight.
    static func summary(stages: [ProjectStage], marks: [String: Double], target: Double?) -> Summary? {
        let items: [Item] = stages.compactMap { stage in
            guard let w = weight(from: stage.weight) else { return nil }
            let mark = marks[stage.id.uuidString].map { min(100, max(0, $0)) }
            return Item(stage: stage, weight: w, mark: mark)
        }
        guard !items.isEmpty else { return nil }
        let total = items.reduce(0) { $0 + $1.weight }
        let marked = items.filter { $0.mark != nil }.reduce(0) { $0 + $1.weight }
        let earned = items.reduce(0) { $0 + $1.weight * ($1.mark ?? 0) / 100 }
        return Summary(items: items, target: target, totalWeight: total,
                       markedWeight: marked, earned: earned)
    }

    static func summary(for project: Project, records: ProjectRecords) -> Summary? {
        summary(stages: project.definition.stages, marks: records.marks, target: records.gradeTarget)
    }
}

private extension Double {
    /// Rounds up to one decimal so "needed" is never understated by rounding.
    var roundedUpToTenth: Double { (self * 10 - 0.000001).rounded(.up) / 10 }
}
