import Testing
@testable import ForgeUI

@Suite struct PlanViewTests {
    @Test func weekStripReadsTheDaysDone() {
        #expect(WeekStrip.summary([]) == "Nothing done yet this week")
        #expect(WeekStrip.summary([0]) == "Done Monday")
        #expect(WeekStrip.summary([0, 2, 6]) == "Done Monday, Wednesday and Sunday")
    }

    @Test func howOftenReadsInWords() {
        #expect(PlanItemEditor.often(7) == "Every day")
        #expect(PlanItemEditor.often(1) == "Once a week")
        #expect(PlanItemEditor.often(4) == "4 days a week")
    }

    @Test func guideRowSaysHowOftenThisWeek() {
        #expect(GuideRow.weekLabel(0) == "Not done yet this week")
        #expect(GuideRow.weekLabel(1) == "Done 1 day this week")
        #expect(GuideRow.weekLabel(3) == "Done 3 days this week")
    }
}
