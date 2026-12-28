import Testing
@testable import ForgeCore

struct DoneOrderTests {
    private func block(_ id: String, phase: BlockPhase? = nil, superset: Int? = nil, alternatives: [String]? = nil) -> ExerciseBlock {
        ExerciseBlock(exerciseID: id, supersetID: superset, alternatives: alternatives, phase: phase)
    }

    private func ids(_ blocks: [ExerciseBlock]?) -> [String]? { blocks?.map(\.exerciseID) }

    @Test func theOrderDoneBecomesTheOrder() {
        let planned = [block("a"), block("b"), block("c")]
        #expect(ids(DoneOrder.reordered(planned, done: ["c", "a", "b"])) == ["c", "a", "b"])
    }

    @Test func theSameOrderChangesNothing() {
        #expect(DoneOrder.reordered([block("a"), block("b")], done: ["a", "b"]) == nil)
        #expect(DoneOrder.reordered([block("a"), block("b")], done: []) == nil)
    }

    @Test func aSkippedExerciseKeepsItsPlace() {
        let planned = [block("a"), block("b"), block("c"), block("d")]
        #expect(ids(DoneOrder.reordered(planned, done: ["d", "c", "a"])) == ["d", "b", "c", "a"])
    }

    @Test func anExerciseAddedForTheDayIsNotAddedToTheRoutine() {
        #expect(ids(DoneOrder.reordered([block("a"), block("b")], done: ["extra", "b", "a"])) == ["b", "a"])
    }

    @Test func eachPartIsReorderedWithinItself() {
        let planned = [block("warm", phase: .before), block("a"), block("b"), block("cool", phase: .after)]
        #expect(ids(DoneOrder.reordered(planned, done: ["b", "cool", "a", "warm"])) == ["warm", "b", "a", "cool"])
    }

    @Test func aSupersetMovesAsOnePieceInItsOwnOrder() {
        let planned = [block("a"), block("s1", superset: 1), block("s2", superset: 1), block("b")]
        #expect(ids(DoneOrder.reordered(planned, done: ["s2", "s1", "b", "a"])) == ["s1", "s2", "b", "a"])
    }

    @Test func aSlotDoneWithItsAlternativeCountsAsDone() {
        let planned = [block("a"), block("b", alternatives: ["b2"])]
        #expect(ids(DoneOrder.reordered(planned, done: ["b2", "a"])) == ["b", "a"])
    }
}
