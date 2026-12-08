import ForgeCore
import Testing
@testable import ForgeUI

@Suite struct PlanViewTests {
    @Test func weekStripReadsTheDaysDone() {
        #expect(WeekStrip.summary([]) == "None yet this week")
        #expect(WeekStrip.summary([0]) == "Done Monday")
        #expect(WeekStrip.summary([0, 2, 6]) == "Done Monday, Wednesday and Sunday")
    }

    @Test func howOftenReadsInWords() {
        #expect(PlanItemEditor.often(7) == "Every day")
        #expect(PlanItemEditor.often(1) == "Once a week")
        #expect(PlanItemEditor.often(4) == "4 days a week")
    }

    @Test func guideRowSaysHowOftenThisWeek() {
        #expect(GuideRow.weekLabel(0) == nil)
        #expect(GuideRow.weekLabel(1) == "Done 1 day this week")
        #expect(GuideRow.weekLabel(3) == "Done 3 days this week")
    }

    @Test func theWeekChipSaysWhatWasDoneAndNeverBehind() {
        func p(_ status: PlanProgress.Status, done: Int, today: Bool = false, due: Bool = false) -> PlanProgress {
            PlanProgress(itemID: "x", status: status, doneDays: (0..<done).map { "2026-12-0\($0 + 1)" }, target: 7, doneToday: today, dueToday: due)
        }
        #expect(PlanLine.chipText(p(.done, done: 7), forToday: false) == "Done")
        #expect(PlanLine.chipText(p(.open, done: 2, today: true), forToday: false) == "Done today")
        #expect(PlanLine.chipText(p(.open, done: 0, due: true), forToday: true) == "Today")
        #expect(PlanLine.chipText(p(.open, done: 2, due: true), forToday: true) == "Today · 2 this week")
        #expect(PlanLine.chipText(p(.open, done: 2), forToday: false) == "2 this week")
        #expect(PlanLine.chipText(p(.open, done: 0), forToday: false) == nil)
        #expect(PlanLine.chipText(p(.notTracked, done: 0), forToday: true) == "Today")
        #expect(PlanLine.chipText(p(.notTracked, done: 0), forToday: false) == nil)
    }
}

#if os(macOS)
import AppKit

@Suite struct RoutineIconDrawTests {
    @Test func everyIconChoiceIsARealSymbol() {
        for symbol in RoutineIcon.symbols + ["calendar"] {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }
}
#endif
