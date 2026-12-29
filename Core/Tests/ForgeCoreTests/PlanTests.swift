import Foundation
import Testing
@testable import ForgeCore

/// A fixed calendar so weekdays don't depend on where the tests run.
private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

/// 2026-12-07 is a Monday.
private func day(_ d: Int, hour: Int = 9) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))!
}

private func workout(_ routine: String, on date: Date) -> Workout {
    Workout(title: "W", startedAt: Int64(date.timeIntervalSince1970 * 1000), routineID: routine)
}

@Suite struct PlanTests {
    @Test func putThenReadRoundTripsAndUndoRemovesIt() throws {
        let f = try Forge.inMemory()
        try f.perform([.putRoutine(Routine(id: "r", title: "Legs")), .putGuide(Guide(id: "g", title: "Mobility"))], author: .me)
        let saved = try f.putPlanItem(PlanItemInput(title: "  Strength ", daysPerWeek: 4, weekdays: [3, 1, 1, 5, 2], partOfDay: .evening,
                                                    routineIDs: ["r", "r"], guideIDs: ["g"], notes: " "), author: .claude)
        #expect(saved.title == "Strength" && saved.weekdays == [1, 2, 3, 5] && saved.routineIDs == ["r"] && saved.notes == nil)
        #expect(try f.planItems() == [saved])
        _ = try f.undo(author: .claude)
        #expect(try f.planItems().isEmpty)
    }

    @Test func replacingKeepsCreationTimeAndPosition() throws {
        let f = try Forge.inMemory()
        let first = try f.putPlanItem(PlanItemInput(title: "A", daysPerWeek: 7), author: .me)
        let second = try f.putPlanItem(PlanItemInput(title: "B", daysPerWeek: 1), author: .me)
        #expect(second.position == 1)
        let edited = try f.putPlanItem(PlanItemInput(id: first.id, title: "A2", daysPerWeek: 6), author: .me)
        #expect(edited.createdAt == first.createdAt && edited.position == 0)
        #expect(try f.planItems().map(\.title) == ["A2", "B"])
    }

    @Test func badLinesAreRefusedWithAReason() throws {
        let f = try Forge.inMemory()
        #expect(throws: ForgeError.invalid("a plan line needs a title")) { try f.putPlanItem(PlanItemInput(title: " ", daysPerWeek: 1), author: .me) }
        #expect(throws: ForgeError.invalid("daysPerWeek must be 1 to 7 (7 is every day)")) { try f.putPlanItem(PlanItemInput(title: "X", daysPerWeek: 8), author: .me) }
        #expect(throws: ForgeError.invalid("weekdays are 1 (Monday) to 7 (Sunday)")) { try f.putPlanItem(PlanItemInput(title: "X", daysPerWeek: 1, weekdays: [0]), author: .me) }
        #expect(throws: ForgeError.invalid("3 days a week don't fit in 2 allowed weekdays")) {
            try f.putPlanItem(PlanItemInput(title: "X", daysPerWeek: 3, weekdays: [6, 7]), author: .me)
        }
        #expect(throws: ForgeError.notFound("routine nope")) { try f.putPlanItem(PlanItemInput(title: "X", daysPerWeek: 1, routineIDs: ["nope"]), author: .me) }
        #expect(throws: ForgeError.notFound("guide nope")) { try f.putPlanItem(PlanItemInput(title: "X", daysPerWeek: 1, guideIDs: ["nope"]), author: .me) }
    }

    @Test func allSevenWeekdaysMeanAnyDay() throws {
        let item = try PlanItem(title: "X", daysPerWeek: 2, weekdays: [1, 2, 3, 4, 5, 6, 7]).normalized()
        #expect(item.weekdays == nil)
    }

    @Test func cadenceReadsInPlainWords() {
        #expect(PlanItem(title: "", daysPerWeek: 7, partOfDay: .morning).cadence == "Every day, in the morning")
        #expect(PlanItem(title: "", daysPerWeek: 4).cadence == "4 days a week")
        #expect(PlanItem(title: "", daysPerWeek: 1).cadence == "Once a week")
        #expect(PlanItem(title: "", daysPerWeek: 1, weekdays: [6, 7]).cadence == "Once on the weekend")
        #expect(PlanItem(title: "", daysPerWeek: 2, weekdays: [6, 7]).cadence == "Sat and Sun")
        #expect(PlanItem(title: "", daysPerWeek: 3, weekdays: [1, 3, 5]).cadence == "Mon, Wed and Fri")
        #expect(PlanItem(title: "", daysPerWeek: 1, weekdays: [2, 4]).cadence == "Once, on Tue or Thu")
        #expect(PlanItem(title: "", daysPerWeek: 5, weekdays: [1, 2, 3, 4, 5]).cadence == "Weekdays")
        #expect(PlanItem(title: "", daysPerWeek: 2, weekdays: [1, 2, 3, 4, 5]).cadence == "2 days a week, Mon to Fri")
    }

    @Test func strengthCountsDistinctDaysFromItsRoutinesThisWeekOnly() {
        let item = PlanItem(id: "s", title: "Strength", daysPerWeek: 4, routineIDs: ["legs", "back"])
        let workouts = [
            workout("legs", on: day(6)),                 // Sunday of last week: not counted
            workout("legs", on: day(7)), workout("back", on: day(7, hour: 18)),   // two on Monday: one day
            workout("other", on: day(8)),                // another routine: not counted
            workout("back", on: day(9)),
        ]
        let p = item.progress(workouts: workouts, now: day(9, hour: 20), calendar: calendar)
        #expect(p.doneDays == ["2026-12-07", "2026-12-09"])
        #expect(p.doneToday && !p.dueToday)
        #expect(p.status == .open)   // 2 more to go
    }

    @Test func anAlternativeOfAListedRoutineCountsLikeTheRoutine() {
        let item = PlanItem(title: "Cardio", daysPerWeek: 2, routineIDs: ["outdoor"])
        let routines = [Routine(id: "outdoor", title: "Easy Run", kind: .cardio, alternatives: ["treadmill"]), Routine(id: "treadmill", title: "Treadmill", kind: .cardio)]
        let marks = [GuideDone(guideID: "treadmill", date: "2026-12-07")]
        #expect(item.progress(workouts: [], guideDays: marks, routines: routines, now: day(7, hour: 20), calendar: calendar).doneDays == ["2026-12-07"])
        #expect(item.progress(workouts: [workout("treadmill", on: day(8))], routines: routines, now: day(8, hour: 20), calendar: calendar).doneDays == ["2026-12-08"])
        #expect(item.progress(workouts: [], guideDays: marks, now: day(7, hour: 20), calendar: calendar).doneDays.isEmpty)   // not alternatives: not counted
    }

    @Test func kindsAlternativesAGoalTagAndAFixedOrderAreStoredAndNamed() throws {
        let f = try Forge.inMemory()
        try f.perform([.putRoutine(Routine(id: "treadmill", title: "Treadmill", kind: .cardio)),
                       .putRoutine(Routine(id: "outdoor", title: "Easy Run", kind: .cardio, alternatives: ["treadmill"])),
                       .putRoutine(Routine(id: "lower", title: "Lower A", fixedOrder: true)),
                       .putGuide(Guide(id: "g", title: "Evening Stretch", sections: [GuideSection(steps: [GuideStep(name: "Hip opener")])], kind: .flexibility))],
                      author: .me)
        let all = try f.routines()
        let outdoor = try #require(all.first { $0.id == "outdoor" }), treadmill = try #require(all.first { $0.id == "treadmill" })
        #expect(outdoor.alternatives == ["treadmill"] && treadmill.alternatives == nil)
        #expect(outdoor.slot(in: all) == ["outdoor", "treadmill"] && treadmill.slot(in: all) == ["treadmill", "outdoor"])   // named from either side
        #expect(try f.routine(id: "lower")?.fixedOrder == true)
        let guide = try #require(try f.guide(id: "g"))
        #expect(guide.kind == .flexibility)
        #expect(EntryKind.strength.named("Lower A") == "Strength: Lower A")
        #expect(EntryKind.mobility.named("Mobility") == "Mobility" && EntryKind.other.named("Notes") == "Notes")
        #expect(GuideKind.suggested(title: "Morning Mobility") == .mobility && GuideKind.suggested(title: "Stretching") == .flexibility)
        #expect([EntryKind.flexibility, .cardio, .strength, .mobility, .bodyweight].sorted() == [.mobility, .strength, .bodyweight, .cardio, .flexibility])
    }

    @Test func goalsAreSavedCarriedByExercisesAndStepsAndComeOffWhenDeleted() throws {
        let f = try Forge.inMemory()
        try f.perform([.putExercise(Exercise(id: "bridge", name: "Bridge"))], author: .me)
        let climbing = try f.putGoal(GoalInput(name: " Climbing ", icon: "trophy.fill", note: "Spring trip"), author: .me)
        let grip = try f.putGoal(GoalInput(name: "Grip"), author: .me)
        #expect(climbing.name == "Climbing" && climbing.tooltip == "Climbing: Spring trip" && grip.icon == Goal.symbols[0])
        #expect(try f.goals().map(\.name) == ["Climbing", "Grip"])
        #expect(throws: ForgeError.self) { try f.putGoal(GoalInput(name: "climbing"), author: .me) }           // a name already used
        #expect(throws: ForgeError.self) { try f.putGoal(GoalInput(name: "Reach", icon: "nope"), author: .me) }
        // By name or id, on an exercise and on a step; an unknown goal is refused.
        let routine = try f.putRoutine(RoutineInput(title: "Lower", exercises: [BlockInput(exerciseID: "bridge", goals: ["climbing", grip.id, "Grip"])]), author: .me)
        #expect(try f.routine(id: routine.id)?.exercises[0].goals == [climbing.id, grip.id])
        let guide = try f.putGuide(GuideInput(title: "Stretch", sections: [.init(steps: [.init(name: "Hang", goals: ["Grip"])])]), author: .me)
        #expect(try f.guide(id: guide.id)?.sections[0].steps[0].goals == [grip.id])
        #expect(throws: ForgeError.self) { try f.putRoutine(RoutineInput(title: "X", exercises: [BlockInput(exerciseID: "bridge", goals: ["Nope"])]), author: .me) }
        // Renamed in one place; deleted, it comes off everything, and undo puts it all back.
        #expect(try f.putGoal(GoalInput(id: grip.id, note: ""), author: .me).name == "Grip")
        try f.perform([.deleteGoal(id: grip.id)], author: .claude)
        #expect(try f.routine(id: routine.id)?.exercises[0].goals == [climbing.id])
        #expect(try f.guide(id: guide.id)?.sections[0].steps[0].goals == nil)
        _ = try f.undo(author: .claude)
        #expect(try f.goals().count == 2 && f.guide(id: guide.id)?.sections[0].steps[0].goals == [grip.id])
        #expect(try f.routine(id: routine.id)?.exercises[0].goals == [climbing.id, grip.id])
    }

    @Test func aGoalKeepsOneLinePerMoveByExerciseOrStep() throws {
        let f = try Forge.inMemory()
        try f.perform([.putExercise(Exercise(id: "bridge", name: "Bridge"))], author: .me)
        var goal = try f.putGoal(GoalInput(name: "Climbing", moveNotes: ["bridge": " Hips drive the high step. ", "Step: Dead Hang": "Grip endurance."]), author: .me)
        #expect(goal.moveNotes == [Goal.key(exerciseID: "bridge"): "Hips drive the high step.", Goal.key(step: "dead hang "): "Grip endurance."])
        // By exercise name too; a move left out keeps its line, "" clears one, and the rest of the goal is untouched.
        goal = try f.putGoal(GoalInput(id: goal.id, moveNotes: ["BRIDGE": "Hip drive.", "step:dead hang": ""]), author: .claude)
        #expect(goal.moveNotes == ["bridge": "Hip drive."] && goal.name == "Climbing")
        #expect(try f.goals().first?.moveNotes == ["bridge": "Hip drive."])   // stored and read back
        #expect(throws: ForgeError.self) { try f.putGoal(GoalInput(id: goal.id, moveNotes: ["No Such Move": "x"]), author: .me) }
        #expect(throws: ForgeError.self) { try f.putGoal(GoalInput(id: goal.id, moveNotes: ["step: ": "x"]), author: .me) }
        _ = try f.undo(author: .claude)   // Claude's line comes off with one undo
        #expect(try f.goals().first?.moveNotes?["bridge"] == "Hips drive the high step.")
        #expect(try f.putGoal(GoalInput(id: goal.id, note: "Spring"), author: .me).moveNotes?["bridge"] == "Hips drive the high step.")
        // A copy that doesn't know the field still reads the goal, and a goal without it reads as none.
        struct OldGoal: Codable { var id: String; var name: String }
        #expect(try JSONDecoder().decode(OldGoal.self, from: JSONEncoder().encode(goal)).name == "Climbing")
        #expect(try JSONDecoder().decode(Goal.self, from: Data(#"{"id":"a","name":"A","icon":"flag.fill","position":0,"createdAt":0,"updatedAt":0}"#.utf8)).moveNotes == nil)
    }

    @Test func aWeekThatCanNoLongerReachItsCountIsStillJustOpen() {
        let item = PlanItem(title: "Strength", daysPerWeek: 4, routineIDs: ["r"])
        let p = item.progress(workouts: [workout("r", on: day(7))], now: day(12), calendar: calendar)   // Saturday, 1 done, 3 to go, 2 days left
        #expect(p.status == .open && p.dueToday)   // no "behind": the plan is a habit, not a grade
    }

    @Test func doneOnceTheCountIsReached() {
        let item = PlanItem(title: "Cardio", daysPerWeek: 1, weekdays: [6, 7], routineIDs: ["run"])
        let p = item.progress(workouts: [workout("run", on: day(12))], now: day(13), calendar: calendar)
        #expect(p.status == .done && !p.dueToday)
    }

    @Test func weekendLineIsOpenButNotDueOnAWeekday() {
        let item = PlanItem(title: "Cardio", daysPerWeek: 1, weekdays: [6, 7], routineIDs: ["run"])
        let p = item.progress(workouts: [], now: day(8), calendar: calendar)
        #expect(p.status == .open && !p.dueToday)
        #expect(!item.isForToday(p, now: day(8), calendar: calendar))
        let saturday = item.progress(workouts: [], now: day(12), calendar: calendar)
        #expect(saturday.dueToday && item.isForToday(saturday, now: day(12), calendar: calendar))
    }

    @Test func aWorkoutLoggedTodayCountsAndTodayIsNotOpenAgain() {
        let item = PlanItem(title: "Bodyweight", daysPerWeek: 7, routineIDs: ["bw"])
        let p = item.progress(workouts: [workout("bw", on: day(7))], now: day(7, hour: 22), calendar: calendar)
        #expect(p.doneToday && !p.dueToday && p.status == .open)
        let nextDay = item.progress(workouts: [], now: day(8), calendar: calendar)
        #expect(nextDay.status == .open && nextDay.dueToday)
    }

    @Test func aGuideLineCountsTheDaysItsGuidesWereMarkedDone() {
        let item = PlanItem(title: "Mobility", daysPerWeek: 7, partOfDay: .morning, guideIDs: ["g", "h"])
        let days = [GuideDone(guideID: "g", date: "2026-12-06"),            // last week: not counted
                    GuideDone(guideID: "g", date: "2026-12-07"), GuideDone(guideID: "h", date: "2026-12-07"),   // one day
                    GuideDone(guideID: "other", date: "2026-12-08")]      // another guide: not counted
        let p = item.progress(workouts: [], guideDays: days, now: day(8), calendar: calendar)
        #expect(p.doneDays == ["2026-12-07"] && !p.doneToday && p.dueToday && p.status == .open)
        #expect(item.isForToday(p, now: day(8), calendar: calendar))
        let marked = item.progress(workouts: [], guideDays: days + [GuideDone(guideID: "h", date: "2026-12-08")], now: day(8), calendar: calendar)
        #expect(marked.doneToday && !marked.dueToday && marked.doneCount == 2)
    }

    @Test func aCardioRoutineMarkedDoneCountsLikeAWorkoutFromIt() {
        let item = PlanItem(title: "Cardio", daysPerWeek: 1, weekdays: [6, 7], routineIDs: ["run"])
        let p = item.progress(workouts: [], guideDays: [GuideDone(guideID: "run", date: "2026-12-12")], now: day(12), calendar: calendar)
        #expect(p.doneDays == ["2026-12-12"] && p.doneToday && p.status == .done)
    }

    @Test func aLineWithWorkoutsAndGuidesCountsEitherOnce() {
        let item = PlanItem(title: "Bodyweight", daysPerWeek: 7, routineIDs: ["bw"], guideIDs: ["g"])
        let p = item.progress(workouts: [workout("bw", on: day(7))], guideDays: [GuideDone(guideID: "g", date: "2026-12-07"), GuideDone(guideID: "g", date: "2026-12-08")],
                              now: day(8), calendar: calendar)
        #expect(p.doneDays == ["2026-12-07", "2026-12-08"])
    }

    @Test func anEmptyLineIsNotTrackedButStillForToday() {
        let item = PlanItem(title: "Rest", daysPerWeek: 7)
        let p = item.progress(workouts: [], now: day(8), calendar: calendar)
        #expect(p.status == .notTracked && !p.dueToday)
        #expect(item.isForToday(p, now: day(8), calendar: calendar))
    }

    @Test func exportCarriesThePlanAndOldExportsStillRead() throws {
        let f = try Forge.inMemory()
        try f.putPlanItem(PlanItemInput(title: "Strength", daysPerWeek: 4), author: .me)
        let export = try JSONDecoder().decode(ForgeExport.self, from: try f.exportAll())
        #expect(export.plan.map(\.title) == ["Strength"])
        let old = #"{"version":1,"exportedAt":"x","exercises":[],"routines":[],"workouts":[],"bodyweight":[],"recovery":[]}"#
        #expect(try JSONDecoder().decode(ForgeExport.self, from: Data(old.utf8)).plan.isEmpty)
    }
}
