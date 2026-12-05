import ForgeCore
import Foundation

/// The rest times offered for an exercise: Off, the app default, or a fixed time.
public enum RestOptions {
    public static let choices: [Int] = [ExerciseBlock.restOff, 0, 30, 45, 60, 90, 120, 150, 180, 240, 300]

    public static func label(for seconds: Int, defaultSeconds: Int) -> String {
        switch seconds {
        case ExerciseBlock.restOff: return "Off"
        case 0: return "Default (\(Units.clock(seconds: defaultSeconds)))"
        default: return Units.clock(seconds: seconds)
        }
    }

    /// What to show on a chip: the time itself ("1:30"), or "Off".
    public static func shortLabel(for seconds: Int, defaultSeconds: Int) -> String {
        seconds == ExerciseBlock.restOff ? "Off" : Units.clock(seconds: seconds > 0 ? seconds : defaultSeconds)
    }

    /// The shortest and longest rest the "Custom…" sheet offers, and how finely it steps.
    public static let customRange = 5...600
    public static let customStep = 5

    /// Whether `seconds` is one of the quick choices (so it needs no extra menu item of its own).
    public static func isQuickChoice(_ seconds: Int) -> Bool { choices.contains(seconds) }

    /// A custom rest snapped to the sheet's steps and range.
    public static func clampedCustom(_ seconds: Int) -> Int {
        let snapped = Int((Double(seconds) / Double(customStep)).rounded()) * customStep
        return min(customRange.upperBound, max(customRange.lowerBound, snapped))
    }

    /// The time the sheet starts on, for a rest that may be Off or the default.
    public static func customStart(for seconds: Int, defaultSeconds: Int) -> Int {
        clampedCustom(seconds > 0 ? seconds : defaultSeconds)
    }

    /// A rest this long or shorter gets no warning before it ends.
    public static let warningMinimumTotal = 15
    /// How many seconds before the end the warning comes.
    public static let warningLead = 10

    /// Whether the "rest ends soon" buzz is due: the setting is on, the rest is longer than 15 seconds, and 10 or fewer seconds are left.
    public static func warningIsDue(enabled: Bool, totalSeconds: Int, remaining: Int) -> Bool {
        enabled && totalSeconds > warningMinimumTotal && remaining > 0 && remaining <= warningLead
    }
}
