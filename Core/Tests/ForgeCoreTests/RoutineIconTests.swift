import Foundation
import Testing
@testable import ForgeCore

@Suite struct RoutineIconTests {
    @Test func aTitleSuggestsAnIconAndTheKindIsTheFallback() {
        #expect(RoutineIcon.suggested(for: "Push Day", isGuide: false) == "figure.strengthtraining.traditional")
        #expect(RoutineIcon.suggested(for: "Pull Day", isGuide: false) == "figure.rower")
        #expect(RoutineIcon.suggested(for: "Leg Day", isGuide: false) == "figure.strengthtraining.functional")
        #expect(RoutineIcon.suggested(for: "Easy Run", isGuide: false) == "figure.run")
        #expect(RoutineIcon.suggested(for: "Morning Bodyweight (5 min)", isGuide: false) == "figure.core.training")
        #expect(RoutineIcon.suggested(for: "Warm-up", isGuide: true) == "figure.arms.open")
        #expect(RoutineIcon.suggested(for: "Cool-down stretch", isGuide: true) == "figure.flexibility")
        #expect(RoutineIcon.suggested(for: "Hip mobility", isGuide: true) == "figure.taichi")
        #expect(RoutineIcon.suggested(for: "Something new", isGuide: false) == "figure.strengthtraining.traditional")
        #expect(RoutineIcon.suggested(for: "Something new", isGuide: true) == "figure.flexibility")
    }

    @Test func theChoicesAreDistinct() {
        #expect(Set(RoutineIcon.symbols).count == RoutineIcon.symbols.count)
    }

    @Test func aRoutineKeepsSetsAndClearsItsIcon() throws {
        let f = try Forge.inMemory()
        let r = try f.putRoutine(RoutineInput(title: "Leg Day"), author: .me)
        #expect(r.icon == "figure.strengthtraining.functional")   // a new routine gets the suggestion stored
        try f.putRoutine(RoutineInput(id: r.id, title: "Leg Day", icon: "figure.climbing"), author: .claude)
        #expect(try f.routine(id: r.id)?.icon == "figure.climbing")
        try f.putRoutine(RoutineInput(id: r.id, title: "Legs"), author: .claude)   // left out: kept
        #expect(try f.routine(id: r.id)?.icon == "figure.climbing")
        try f.putRoutine(RoutineInput(id: r.id, title: "Legs", icon: ""), author: .claude)
        let cleared = try #require(try f.routine(id: r.id))
        #expect(cleared.icon == nil && cleared.shownIcon == "figure.strengthtraining.functional")
        #expect(throws: ForgeError.self) { try f.putRoutine(RoutineInput(id: r.id, title: "Legs", icon: "star.fill"), author: .claude) }
    }

    @Test func aGuideKeepsSetsAndClearsItsIcon() throws {
        let f = try Forge.inMemory()
        let g = try f.putGuide(GuideInput(title: "Hip mobility", sections: []), author: .me)
        #expect(g.icon == "figure.taichi")
        try f.putGuide(GuideInput(id: g.id, title: "Hip mobility", sections: [], icon: "figure.yoga"), author: .claude)
        try f.putGuide(GuideInput(id: g.id, title: "Hips", sections: []), author: .claude)
        #expect(try f.guide(id: g.id)?.icon == "figure.yoga")
        try f.putGuide(GuideInput(id: g.id, title: "Hips", sections: [], icon: ""), author: .claude)
        #expect(try f.guide(id: g.id)?.icon == nil)
        #expect(throws: ForgeError.self) { try f.putGuide(GuideInput(id: g.id, title: "Hips", sections: [], icon: "nope"), author: .claude) }
    }

    @Test func aRoutineWrittenWithoutAnIconStillReads() throws {
        // What an older copy sends: no icon key at all.
        let json = #"{"id":"r","title":"Leg Day","position":0,"exercises":[],"createdAt":1,"updatedAt":1}"#
        let r = try JSONDecoder().decode(Routine.self, from: Data(json.utf8))
        #expect(r.icon == nil && r.shownIcon == "figure.strengthtraining.functional")
        let g = try JSONDecoder().decode(Guide.self, from: Data(#"{"id":"g","title":"Stretch","position":0,"sections":[],"createdAt":1,"updatedAt":1}"#.utf8))
        #expect(g.icon == nil)
    }

    @Test func undoPutsTheOldIconBack() throws {
        let f = try Forge.inMemory()
        let r = try f.putRoutine(RoutineInput(title: "Leg Day"), author: .me)
        try f.putRoutine(RoutineInput(id: r.id, title: "Leg Day", icon: "figure.hiking"), author: .claude)
        _ = try f.undo(author: .claude)
        #expect(try f.routine(id: r.id)?.icon == "figure.strengthtraining.functional")
    }

    @Test func setIconChangesOnlyTheIcon() throws {
        let f = try Forge.inMemory()
        let r = try f.putRoutine(RoutineInput(title: "Leg Day", folder: "Lifts"), author: .me)
        let g = try f.putGuide(GuideInput(title: "Stretch", notes: "Hold 30 s", sections: []), author: .me)
        #expect(try f.setIcon(id: r.id, icon: "figure.hiking", author: .claude) != nil)
        #expect(try f.setIcon(id: r.id, icon: "figure.hiking", author: .claude) == nil)
        let after = try #require(try f.routine(id: r.id))
        #expect(after.icon == "figure.hiking" && after.folder == "Lifts" && after.title == "Leg Day")
        try f.setIcon(id: g.id, icon: "figure.yoga", author: .claude)
        #expect(try f.guide(id: g.id)?.notes == "Hold 30 s")
        #expect(try f.guide(id: g.id)?.icon == "figure.yoga")
        #expect(throws: ForgeError.self) { try f.setIcon(id: "nope", icon: "figure.yoga", author: .claude) }
        #expect(throws: ForgeError.self) { try f.setIcon(id: g.id, icon: "star", author: .claude) }
    }
}
