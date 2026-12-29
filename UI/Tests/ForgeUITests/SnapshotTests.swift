import ForgeCore
import Foundation
import SharedUI
import SwiftUI
import Testing
@testable import ForgeUI

/// Renders screens to PNG files in $FORGE_SNAPSHOT_DIR (when set) so layouts can be looked at without a window server session.
@MainActor @Suite struct SnapshotTests {
    @Test func dashboardRendersToAnImage() throws {
        let forge = try Forge.inMemory()
        let now = ISO8601DateFormatter().date(from: "2026-10-21T15:00:00Z")!
        var ops: [Op] = [.putExercise(Exercise(id: "bench", name: "Bench Press (Barbell)", primaryMuscle: "chest")),
                         .putExercise(Exercise(id: "row", name: "Seated Cable Row", primaryMuscle: "upper_back")),
                         .putExercise(Exercise(id: "squat", name: "Squat (Barbell)", primaryMuscle: "quadriceps"))]
        for week in 0..<14 {
            for (k, ex) in ["bench", "squat", "row"].enumerated() where (week + k) % 5 != 4 {
                let day = now.addingTimeInterval(-Double(week * 7 + (2 - k) * 2) * 86_400)
                let sets = (0..<(3 + (week % 2))).map { _ in SetEntry(weightKg: 60 + Double(14 - week) * 2, reps: 6, completed: true) }
                ops.append(.putWorkout(Workout(title: ex, startedAt: Int64(day.timeIntervalSince1970 * 1000), endedAt: nil,
                                               exercises: [ExerciseBlock(exerciseID: ex, sets: sets)])))
            }
        }
        // Today (a Wednesday): Back is the day's workout and is done, with the routines to check off below it.
        let ms = Int64(now.timeIntervalSince1970 * 1000)
        ops += [.putRoutine(Routine(id: "back", title: "Back", position: 0, kind: .strength, days: [3])),
                .putRoutine(Routine(id: "legs", title: "Legs", position: 1, kind: .strength, days: [1, 4])),
                .putWorkout(Workout(title: "Back", startedAt: ms - 3_600_000, endedAt: ms - 600_000, routineID: "back",
                                    exercises: [ExerciseBlock(exerciseID: "row", sets: [SetEntry(weightKg: 60, reps: 8, completed: true)])])),
                .putGuide(Guide(id: "mobility", title: "Mobility", position: 0, sections: [GuideSection(steps: [GuideStep(name: "Hip circles")])])),
                .putGuide(Guide(id: "flexibility", title: "Flexibility", position: 1, sections: [GuideSection(steps: [GuideStep(name: "Hamstring stretch")])]))]
        try forge.perform(ops, author: .me)
        let model = AppModel(forge: forge, draftStore: nil, defaults: UserDefaults(suiteName: "snap-\(UUID().uuidString)")!)
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let view = DashboardContent(records: try DashboardStats.recentRecords(forge: forge, now: now, days: 30), now: now, calendar: calendar)
            .padding(20)
            .environment(model)
            .frame(width: 900, height: 900)
            .environment(\.colorScheme, .dark)     // ImageRenderer doesn't carry the window's preferred scheme
            .sharedTheme(.forge)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width == 900)
        if let dir = ProcessInfo.processInfo.environment["FORGE_SNAPSHOT_DIR"] {
            let rep = NSBitmapImageRep(cgImage: image)
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir).appendingPathComponent("dashboard.png"))
        }
    }

    private var sampleGuide: Guide {
        Guide(id: "g", title: "Warm-up", notes: "5 to 10 reps in each direction", sections: [
            GuideSection(title: "Arms", steps: [GuideStep(name: "Wrist circles", figure: sampleFigure), GuideStep(name: "Elbow circles", cue: "Slow, as wide as is comfortable."),
                                                GuideStep(name: "Arm swings", cue: "Demo: https://example.com/swings")]),
            GuideSection(title: "", steps: [GuideStep(name: "Ankle circles")]),
            GuideSection(title: "Empty section", steps: []),
        ], createdAt: 1, updatedAt: 1)
    }

    private var sampleFigure: Figure {
        Figure(duration: 4, parts: [
            .init(kind: .ring, points: ["c", "r"], tone: .accent), .init(kind: .line, points: ["hip", "knee", "foot"]),
            .init(kind: .curve, points: ["hip", "mid", "sh"]), .init(kind: .head, points: ["hd"]), .init(kind: .line, points: ["sh", "hand"]),
            .init(kind: .dot, points: ["hand"], tone: .accent),
        ], frames: [
            .init(points: ["c": [70, 50], "r": [8, 12], "hip": [50, 50], "knee": [50, 70], "foot": [50, 90], "mid": [50, 38], "sh": [50, 26], "hd": [50, 14], "hand": [70, 38]]),
            .init(points: ["mid": [58, 50], "sh": [60, 66], "hd": [60, 78], "hand": [70, 62]], back: [4]),
        ])
    }

    @Test func aFigureRendersAtAFixedMoment() throws {
        try png(FigureView(figure: sampleFigure, phase: 0.5).frame(width: 200, height: 200), width: 200, height: 200, name: "figure.png")
    }

    @Test func partsBehindTheBodyArePaintedFirst() {
        let order = FigureDrawing.order(sampleFigure, pose: sampleFigure.pose(at: 0.5))
        #expect(order.map(\.isBack) == [true, false, false, false, false, false])
        #expect(order.first?.part.points == ["sh", "hand"])
        #expect(FigureDrawing.order(sampleFigure, pose: sampleFigure.pose(at: 0)).map(\.part) == sampleFigure.parts)
    }

    /// Set FORGE_FIGURES_JSON to a file of `{"name": figure}` to check a set of figures and (with FORGE_SNAPSHOT_DIR) draw them
    /// as sheets, four moments of each to a row.
    @Test func aLibraryOfFiguresValidatesAndRenders() throws {
        guard let path = ProcessInfo.processInfo.environment["FORGE_FIGURES_JSON"] else { return }
        let library = try JSONDecoder().decode([String: Figure].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        let names = library.keys.sorted()
        for name in names { try library[name]!.validate() }
        let perSheet = 6
        for (sheet, start) in stride(from: 0, to: names.count, by: perSheet).enumerated() {
            let rows = Array(names[start..<min(start + perSheet, names.count)])
            let view = VStack(alignment: .leading, spacing: 6) {
                ForEach(rows, id: \.self) { name in
                    HStack(spacing: 6) {
                        Text(name).font(.caption).foregroundStyle(ThemeColor.text).frame(width: 110, alignment: .leading)
                        ForEach(0..<4, id: \.self) { i in FigureView(figure: library[name]!, phase: Double(i) / 4).frame(width: 130, height: 130) }
                    }
                }
            }.padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(ThemeColor.background)
            try png(view, width: 670, height: CGFloat(rows.count) * 136 + 16, name: "figures-\(sheet).png")
        }
    }

    /// Before and after the depth cues, for a few figures named in FORGE_FIGURE_NAMES: each row is four moments flat, then four with depth.
    @Test func figuresWithAndWithoutDepth() throws {
        guard let path = ProcessInfo.processInfo.environment["FORGE_FIGURES_JSON"],
              let names = ProcessInfo.processInfo.environment["FORGE_FIGURE_NAMES"]?.split(separator: ",").map(String.init) else { return }
        let library = try JSONDecoder().decode([String: Figure].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        func cell(_ figure: Figure, _ phase: Double, depth: Bool) -> some View {
            Canvas { context, size in FigureDrawing.draw(figure, pose: figure.pose(at: phase), in: &context, side: size.width, depth: depth) }
                .frame(width: 150, height: 150)
                .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ThemeColor.field))
        }
        let view = VStack(alignment: .leading, spacing: 10) {
            ForEach(names, id: \.self) { name in
                Text(name).font(.caption).foregroundStyle(ThemeColor.text)
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { i in cell(library[name]!, Double(i) / 4, depth: false) }
                    Rectangle().fill(ThemeColor.line).frame(width: 1, height: 150).padding(.horizontal, 6)
                    ForEach(0..<4, id: \.self) { i in cell(library[name]!, Double(i) / 4, depth: true) }
                }
            }
        }.padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(ThemeColor.background)
        try png(view, width: 1265, height: CGFloat(names.count) * 182 + 20, name: "figures-depth.png")
    }

    private func png<V: View>(_ view: V, width: CGFloat, height: CGFloat, name: String) throws {
        let renderer = ImageRenderer(content: view.frame(width: width, height: height).environment(\.colorScheme, .dark).sharedTheme(.forge))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int(width))
        if let dir = ProcessInfo.processInfo.environment["FORGE_SNAPSHOT_DIR"] {
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
        }
    }

    @Test func aWarmUpBlockRendersFoldedUnfoldedAndDone() async throws {
        let forge = try Forge.inMemory()
        try forge.perform([.putGuide(sampleGuide)], author: .me)
        let model = AppModel(forge: forge, draftStore: nil, defaults: UserDefaults(suiteName: "snap-\(UUID().uuidString)")!)
        #expect(sampleGuide.summary == "4 moves · ~2 min")
        let folded = GuideBlock(guide: sampleGuide)
        let unfolded = GuideBlock(guide: sampleGuide, isExpanded: true, shownMove: 1)
        try png(VStack(spacing: 24) { folded; unfolded }.padding(16).frame(maxHeight: .infinity, alignment: .top).environment(model),
                width: 402, height: 460, name: "warmup.png")
        await model.toggleGuideDone(sampleGuide.id)
        try png(GuideBlock(guide: sampleGuide).padding(16).frame(maxHeight: .infinity, alignment: .top).environment(model),
                width: 402, height: 110, name: "warmup-done.png")
    }

    /// A card with targets: ramp sets above the working sets, ghost numbers, one set ticked on its target, the target line in plain sentences.
    @Test func anExerciseCardWithTargetsRenders() throws {
        let forge = try Forge.inMemory()
        let day: Int64 = 86_400_000, now = Date(timeIntervalSince1970: 1_800_000_000), ms = Int64(1_800_000_000) * 1000
        try forge.perform([.putExercise(Exercise(id: "bench", name: "Bench Press (Barbell)", equipment: "barbell", primaryMuscle: "chest"))] +
            [6, 3].map { ago in .putWorkout(Workout(title: "Push", startedAt: ms - ago * day, endedAt: ms - ago * day + 3_000_000, exercises: [
                ExerciseBlock(exerciseID: "bench", sets: [SetEntry(weightKg: 60, reps: 10, completed: true), SetEntry(weightKg: 60, reps: 10, completed: true),
                                                         SetEntry(weightKg: 60, reps: ago == 3 ? 10 : 9, completed: true)])])) }, author: .me)
        let routine = Routine(id: "r", title: "Push", exercises: [ExerciseBlock(exerciseID: "bench", restSeconds: 120, repsMin: 6, repsMax: 10, sets: [
            SetEntry(type: .warmup, reps: 8, rampPercent: 0.5), SetEntry(type: .warmup, reps: 3, rampPercent: 0.7),
            SetEntry(weightKg: 60, reps: 8), SetEntry(weightKg: 60, reps: 8), SetEntry(weightKg: 60, reps: 8)])], createdAt: 1, updatedAt: 1)
        let session = try WorkoutSession.start(routine: routine, forge: forge, store: nil, now: now, weightStepKg: 2.5)
        session.toggleComplete(exercise: 0, set: 2, now: now)
        let block = session.workout.exercises[0]
        let target = try #require(session.target(exercise: 0))
        #expect(target.change == .stepUp)
        let card = ExerciseCard(session: session, blockID: session.blockIDs[0], block: block, setIDs: session.setIDs[0],
                                previous: session.previous["bench"] ?? [], alternatives: [],
                                guidance: Guidance.make(block: block, previous: session.previous["bench"] ?? [], target: target, tracking: .weightReps,
                                                        unit: .kg, offDay: false, targetsOn: true),
                                stopwatch: nil, name: "Bench Press (Barbell)", isMainLift: true, caption: "Chest · Barbell",
                                tracking: .weightReps, unit: .kg, defaultRest: 90, onSwap: {}, onReorder: nil)
        try png(card.padding(16).frame(maxHeight: .infinity, alignment: .top), width: 402, height: 560, name: "targets.png")
        // The same card with exercises that can be done instead, and a note of several lines.
        session.setNotes(exercise: 0, "Slight bend in the elbows. Squeeze for one second at the middle. Let the arms open slowly, no further than the chest allows.")
        let swap = ExerciseCard(session: session, blockID: session.blockIDs[0], block: session.workout.exercises[0], setIDs: session.setIDs[0],
                                previous: session.previous["bench"] ?? [],
                                alternatives: [Alternative(id: "a", name: "Cable Crossover"), Alternative(id: "b", name: "Push-Up")],
                                guidance: nil, stopwatch: nil, name: "Bench Press", isMainLift: true, caption: "Chest · Barbell",
                                equipmentSymbol: "figure.strengthtraining.traditional",
                                tracking: .weightReps, unit: .kg, defaultRest: 90, onSwap: {}, onReorder: nil)
        try png(swap.padding(16).frame(maxHeight: .infinity, alignment: .top), width: 402, height: 560, name: "swap.png")
    }

    /// The page a move under a goal opens: the goal's line about the move on top, then how to do it; where no line is
    /// written, a row to add one. Lists don't draw through `ImageRenderer`, so this one is drawn by a hosting view.
    @Test func aMoveUnderAGoalOpensItsPage() async throws {
        let model = AppModel(forge: try Forge.inMemory(), draftStore: nil, defaults: UserDefaults(suiteName: "snap-\(UUID().uuidString)")!)
        await model.saveGoal(GoalInput(id: "g", name: "Climbing", icon: "trophy.fill"))
        let steps = [GuideStep(name: "Dead Hang", cue: "Hang with straight arms and let the shoulders settle. Breathe slowly.", goals: ["g"]),
                     GuideStep(name: "Wrist Circles", cue: "Slow circles both ways.", goals: ["g"])]
        #expect(await model.saveGuide(Guide(id: "mob", title: "Mobility", position: 0, sections: [GuideSection(title: "", steps: steps)])))
        var goal = try #require(model.goals.first)
        var moves = model.uses(of: goal).flatMap(\.moves)
        #expect(moves.map(\.name) == ["Dead Hang", "Wrist Circles"])
        await model.saveGoal(GoalInput(id: "g", moveNotes: [moves[0].key: "Builds the grip endurance long routes ask for."]))
        goal = try #require(model.goals.first)
        moves = model.uses(of: goal).flatMap(\.moves)
        #expect(moves.map(\.goalNote) == ["Builds the grip endurance long routes ask for.", nil])
        for (move, name) in zip(moves, ["goal-move.png", "goal-move-no-line.png"]) {
            let page = NavigationStack { GoalMoveDetail(goalID: "g", move: move) }
                .environment(model).environment(\.colorScheme, .dark).sharedTheme(.forge)
            let host = NSHostingView(rootView: page)
            host.frame = CGRect(x: 0, y: 0, width: 402, height: 420)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)   // never shown
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            if let dir = ProcessInfo.processInfo.environment["FORGE_SNAPSHOT_DIR"] {
                try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
            }
        }
    }

    @Test func guideRendersToAnImage() throws {
        try png(GuideContent(guide: sampleGuide).padding(16), width: 390, height: 700, name: "guide.png")
    }

    @Test func anEmptyGuideRendersToAnImage() throws {
        try png(GuideContent(guide: Guide(title: "Empty")).padding(16), width: 390, height: 300, name: "guide-empty.png")
    }
}
