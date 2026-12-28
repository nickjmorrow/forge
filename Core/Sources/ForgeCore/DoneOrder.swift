import Foundation

/// The order a routine's exercises were done in becoming the order it lists them next time.
public enum DoneOrder {
    /// `planned` (a routine's exercises) rearranged to follow `done`, the exercise ids in the order each was first done.
    /// Each part of the workout (before, the lifting, after) is rearranged within itself; a superset moves as one piece, in
    /// its own order; an exercise that wasn't done keeps the place it had; an exercise done but not in the routine (added
    /// for the day) is ignored. A slot whose alternative was done counts as done. Nil when nothing moves.
    public static func reordered(_ planned: [ExerciseBlock], done: [String]) -> [ExerciseBlock]? {
        let rank = Dictionary(done.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [ExerciseBlock] = []
        for phase in [BlockPhase.before, nil, .after] {
            let units = units(planned.filter { $0.phase == phase })
            let ranks = units.map { unit in unit.compactMap { block in ([block.exerciseID] + (block.alternatives ?? [])).compactMap { rank[$0] }.min() }.min() }
            // The places done units held are handed back to them in the order they were done.
            var inDoneOrder = zip(units, ranks).filter { $0.1 != nil }.sorted { $0.1! < $1.1! }.map(\.0).makeIterator()
            for (unit, rank) in zip(units, ranks) { result += rank == nil ? unit : (inDoneOrder.next() ?? unit) }
        }
        return result == planned ? nil : result
    }

    /// Blocks grouped so that neighbours sharing a superset are one unit.
    private static func units(_ blocks: [ExerciseBlock]) -> [[ExerciseBlock]] {
        var units: [[ExerciseBlock]] = []
        for block in blocks {
            if let superset = block.supersetID, units.last?.last?.supersetID == superset { units[units.count - 1].append(block) } else { units.append([block]) }
        }
        return units
    }
}
