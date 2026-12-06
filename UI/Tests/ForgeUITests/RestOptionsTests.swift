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
