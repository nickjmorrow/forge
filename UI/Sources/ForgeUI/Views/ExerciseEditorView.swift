import ForgeCore
import SharedUI
import SwiftUI

/// Create or edit an exercise. `onSaved` receives the exercise id.
struct ExerciseEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let original: Exercise?
    private let onSaved: (String) -> Void
    @State private var name: String
    @State private var equipment: String
    @State private var muscle: String
    @State private var tracking: TrackingType
    @State private var isMainLift: Bool
    @State private var saving = false

    static let trackingChoices: [TrackingType] = [.weightReps, .repsOnly, .weightedBodyweight, .assistedBodyweight, .duration, .weightDuration, .distance, .distanceDuration]

    static func trackingName(_ tracking: TrackingType) -> String {
        switch tracking {
        case .weightReps: "Weight & reps"
        case .repsOnly: "Reps only"
        case .weightedBodyweight: "Bodyweight + weight"
        case .assistedBodyweight: "Assisted bodyweight"
        case .duration: "Duration"
        case .weightDuration: "Weight & duration"
        case .distance: "Distance"
        case .distanceDuration: "Distance & duration"
        }
    }

    static let equipmentChoices = ["barbell", "dumbbell", "machine", "cable", "kettlebell", "band", "none", "other"]

    /// `suggestedName` starts a new exercise's name, e.g. with what was typed into the search that found nothing.
    init(exercise: Exercise?, suggestedName: String = "", onSaved: @escaping (String) -> Void = { _ in }) {
        original = exercise
        self.onSaved = onSaved
        _name = State(initialValue: exercise?.name ?? suggestedName.trimmingCharacters(in: .whitespaces))
        _equipment = State(initialValue: exercise?.equipment ?? "none")
        _muscle = State(initialValue: exercise?.primaryMuscle ?? "other")
        _tracking = State(initialValue: exercise?.tracking ?? .weightReps)
        _isMainLift = State(initialValue: exercise?.isMainLift == true)
    }

    var body: some View {
        NavigationStack {
            Form {
              Section {
                TextField("Name", text: $name)
                PickerRow("Equipment", selection: $equipment,
                          options: Self.equipmentChoices + (Self.equipmentChoices.contains(equipment) ? [] : [equipment])) { Muscles.title($0) }
                PickerRow("Primary muscle", selection: $muscle, options: Muscles.all + (Muscles.all.contains(muscle) ? [] : [muscle])) { Muscles.title($0) }
                    .searchPrompt("Search muscles")
                PickerRow("Tracks", selection: $tracking, options: Self.trackingChoices) { Self.trackingName($0) }
                ToggleRow("Main lift", subtitle: "Stands out in routines and workouts", isOn: $isMainLift)
              }.listRowBackground(ThemeColor.card.view)
            }
            .formStyle(.grouped)
            .rowsInList()
            .listSurface()
            .navigationTitle(original == nil ? "New Exercise" : "Edit Exercise")
            .inlineTitle()
            .sheetActions(doneTitle: "Save", doneDisabled: saving || name.trimmingCharacters(in: .whitespaces).isEmpty,
                          onCancel: { dismiss() }, onDone: save)
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 320)
        #endif
        .sharedTheme(.forge)   // a sheet root
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !saving else { return }
        saving = true   // a second tap mustn't add the exercise twice
        Task {
            if var e = original {
                e.name = trimmed; e.equipment = equipment; e.primaryMuscle = muscle; e.tracking = tracking
                e.isMainLift = isMainLift ? true : nil
                await model.saveExercise(e)
                onSaved(e.id)
            } else {
                var e = await model.addExercise(name: trimmed, equipment: equipment, primaryMuscle: muscle, tracking: tracking)
                if isMainLift {
                    e.isMainLift = true
                    await model.saveExercise(e)
                }
                onSaved(e.id)
            }
            dismiss()
        }
    }
}
