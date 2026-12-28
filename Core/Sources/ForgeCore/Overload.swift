import Foundation

/// Suggested targets for an exercise from its recent history (progressive overload). Double progression: add reps until
/// every working set reaches the top of the rep range, then step the weight up. It holds or eases back after a long break,
/// a tougher day or a run of flat sessions. Every target says why in one line. Rules and sources: docs/progression.md.
public enum Overload {
    /// Sessions looked back over.
    public static let lookBack = 6
    /// A break this long repeats last time; `longGapDays` or more eases back a little.
    public static let gapDays = 21, longGapDays = 42
    /// This many sessions in a row at the same weight without more total reps is a stall.
    public static let stallSessions = 3
    /// A session whose best set (estimated one-rep max) is under this share of the one before is a tougher day. The best set,
    /// not the total, so a day with fewer sets doesn't count.
    public static let dipShare = 0.95
    /// Easing back takes the weight to this share, rounded to the step.
    public static let easeShare = 0.9

    public enum Change: String, Codable, Sendable {
        /// More weight: every set reached the top of the range.
        case stepUp
        /// One more rep on sets below the top.
        case addReps
        /// The same as last time.
        case same
        /// A little lighter, to build back up.
        case easeBack
    }

    /// The rule that decided a target, in the order the rules are tried (docs/progression.md).
    public enum Rule: Int, Sendable, CaseIterable {
        case longBreak = 1, stall, tougherDay, topOfRange, addReps
    }

    public struct Target: Equatable, Sendable {
        /// One per working set of the last session, in order.
        public var sets: [SetTarget]
        public var change: Change
        /// One sentence, never a judgment: today's kind of target, then why ("Slightly lighter today: …").
        public var reason: String
        /// Which rule decided it, for showing the working.
        public var rule: Rule?
        /// The reps every working set must reach before the weight goes up; nil where no weight is progressed.
        public var repsToStep: Int?

        public init(sets: [SetTarget], change: Change, reason: String, rule: Rule? = nil, repsToStep: Int? = nil) {
            self.sets = sets; self.change = change; self.reason = reason; self.rule = rule; self.repsToStep = repsToStep
        }
    }

    /// Exercises that get targets: weight and reps, weighted bodyweight (more weight is harder), and reps alone (one more rep).
    public static func applies(to tracking: TrackingType) -> Bool {
        Progression.applies(to: tracking) || tracking == .repsOnly
    }

    /// The target for the next session. `history` is newest first (as `Forge.exerciseHistory` returns it), every session
    /// before now; off days are skipped. Nil with no rep range (targets off for the exercise), no usable history, or an
    /// exercise that doesn't progress by weight or reps.
    public static func target(history: [ExerciseSession], range: ClosedRange<Int>?, tracking: TrackingType, stepKg: Double,
                              now: Int64) -> Target? {
        guard let range, applies(to: tracking) else { return nil }
        let weighted = Progression.applies(to: tracking)
        let sessions = history.filter { !$0.offDay && $0.startedAt < now }
            .map { (startedAt: $0.startedAt, sets: working($0.sets, weighted: weighted)) }
            .filter { !$0.sets.isEmpty }
            .prefix(lookBack)
        guard let last = sessions.first else { return nil }
        let days = Int((now - last.startedAt) / 86_400_000)
        let same = last.sets.map { SetTarget(weightKg: weighted ? $0.weightKg : nil, reps: $0.reps!) }
        let top = weighted ? Progression.repsBeforeAddingWeight(range: range, weightKg: last.sets.compactMap(\.weightKg).max() ?? 0, stepKg: stepKg) : nil

        if days >= gapDays {
            let weeks = days / 7
            if weighted, days >= longGapDays {
                return Target(sets: eased(last.sets, stepKg: stepKg), change: .easeBack,
                              reason: "Slightly lighter today: it's your first time in \(weeks) weeks.", rule: .longBreak, repsToStep: top)
            }
            return Target(sets: same, change: .same, reason: "Same as last time: it's your first time in \(weeks) weeks.", rule: .longBreak, repsToStep: top)
        }

        guard weighted else {
            if last.sets.allSatisfy({ $0.reps! >= range.upperBound }) {
                return Target(sets: same, change: .same,
                              reason: "Same as last time: you're at the top of the range, so a harder version works too.", rule: .topOfRange)
            }
            let sets = last.sets.map { SetTarget(reps: min($0.reps! + 1, max(range.upperBound, $0.reps!))) }
            return Target(sets: sets, change: .addReps, reason: "One more rep on each set than last time.", rule: .addReps)
        }

        if sessions.count >= stallSessions, isStall(Array(sessions.prefix(stallSessions)).map(\.sets)) {
            return Target(sets: eased(last.sets, stepKg: stepKg), change: .easeBack,
                          reason: "Slightly lighter today: \(stallSessions) sessions at this weight, so build back up from a step below.",
                          rule: .stall, repsToStep: top)
        }
        if sessions.count >= 2, best(last.sets) < dipShare * best(sessions[sessions.startIndex + 1].sets) {
            return Target(sets: same, change: .same, reason: "Same as last time: last session was a tougher day.", rule: .tougherDay, repsToStep: top)
        }
        guard let next = Progression.next(after: last.sets, range: range, stepKg: stepKg) else { return nil }
        let sets = next.sets.map { SetTarget(weightKg: $0.weightKg, reps: $0.reps ?? range.lowerBound) }
        switch next.step {
        case .addWeight:
            return Target(sets: sets, change: .stepUp, reason: "Step up in weight today: every set reached \(top ?? range.upperBound) reps last time.",
                          rule: .topOfRange, repsToStep: top)
        case .addReps:
            return Target(sets: sets, change: .addReps,
                          reason: "One more rep on sets under \(range.upperBound): the weight goes up once every set gets there.",
                          rule: .addReps, repsToStep: top)
        }
    }

    /// The step to suggest for an exercise: its own, else one learned for its equipment, else the app's setting.
    public static func step(block: Double?, learned: Double?, fallback: Double) -> Double { block ?? learned ?? fallback }

    /// The weight step most often taken between sessions, from each exercise's top working weight per session (oldest
    /// first). Nil with fewer than three steps up to go on.
    public static func learnedStep(_ topWeights: [[Double]]) -> Double? {
        var counts: [Int: Int] = [:]        // hundredths of a kg, so 2.27 kg (5 lb) steps count together
        for weights in topWeights {
            for (a, b) in zip(weights, weights.dropFirst()) where b > a + 0.01 {
                counts[Int(((b - a) * 100).rounded()), default: 0] += 1
            }
        }
        guard counts.values.reduce(0, +) >= 3,
              let best = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) else { return nil }
        return Double(best.key) / 100
    }

    /// True when a done set meets its target: at least the reps, at the weight or more.
    public static func hit(_ target: SetTarget, _ done: SetEntry) -> Bool {
        guard done.completed, let reps = done.reps, reps >= target.reps else { return false }
        guard let weight = target.weightKg else { return true }
        return (done.weightKg ?? 0) >= weight - 0.01
    }

    /// Of the exercises done with targets, how many met the targets of every set done. Sets left undone don't count either
    /// way (they aren't saved), and neither does an exercise left undone.
    public static func tally(_ blocks: [ExerciseBlock]) -> (hit: Int, total: Int) {
        let targeted = blocks.filter { $0.sets.contains { $0.target != nil && $0.completed } }
        let hits = targeted.filter { $0.sets.allSatisfy { set in !set.completed || (set.target.map { hit($0, set) } ?? true) } }
        return (hits.count, targeted.count)
    }

    // MARK: rules

    /// Completed working sets with reps (and a weight, for weighted exercises): no warm-ups or ramp-ups.
    static func working(_ sets: [SetEntry], weighted: Bool) -> [SetEntry] {
        sets.filter { $0.type != .warmup && !$0.isRamp && ($0.reps ?? 0) > 0 && (!weighted || $0.weightKg != nil) }
    }

    static func best(_ sets: [SetEntry]) -> Double { sets.map { e1RM(weightKg: $0.weightKg ?? 0, reps: $0.reps ?? 0) }.max() ?? 0 }

    /// Every session (newest first) at the same top weight, and the newest with no more total reps than the oldest.
    static func isStall(_ sessions: [[SetEntry]]) -> Bool {
        let tops = sessions.map { $0.compactMap(\.weightKg).max() ?? 0 }
        guard let first = tops.first, tops.allSatisfy({ abs($0 - first) < 0.01 }) else { return false }
        let reps = sessions.map { $0.reduce(0) { $0 + ($1.reps ?? 0) } }
        return reps.first! <= reps.last!
    }

    static func eased(_ sets: [SetEntry], stepKg: Double) -> [SetTarget] {
        sets.map { SetTarget(weightKg: $0.weightKg.map { Progression.lighter($0, fraction: easeShare, stepKg: stepKg) }, reps: $0.reps!) }
    }
}
