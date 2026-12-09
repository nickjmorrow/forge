import ForgeCore
import Testing
@testable import ForgeUI

struct RestOptionsTests {
    @Test func aQuickChoiceKeepsTheQuickChoicesAsTheyAre() {
        #expect(RestOptions.menuChoices(including: 90) == RestOptions.choices)
    }

    @Test func aCustomLengthIsAddedAfterTheQuickChoices() {
        #expect(RestOptions.menuChoices(including: 95) == RestOptions.choices + [95])
    }
}

@Suite struct RepRangeOptionsTests {
    @Test func aRangeOutsideTheChoicesIsStillOffered() {
        #expect(RepRangeOptions.choices(including: 5...8) == RepRangeOptions.choices)
        #expect(RepRangeOptions.choices(including: 3...6).last == 3...6)
        #expect(RepRangeOptions.choices(including: nil) == RepRangeOptions.choices)
        #expect(RepRangeOptions.label(for: 15...25) == "15–25 reps")
    }
}

@Suite struct StepOptionsTests {
    @Test func stepsAreOfferedInTheUnitAndKeepACustomOne() {
        #expect(StepOptions.choices(unit: .kg, including: nil) == [nil, 1, 1.25, 2.5, 5])
        #expect(StepOptions.choices(unit: .kg, including: 2).last == 2)
        #expect(StepOptions.choices(unit: .lb, including: Units.kg(fromPounds: 5)).count == 4)
        #expect(StepOptions.label(for: nil, unit: .lb) == "From your history")
    }
}
