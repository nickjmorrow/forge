import Foundation
import os

/// Where Forge writes what went wrong, so `log show --predicate 'subsystem == "<bundle id>"'` can explain a failed sync
/// or save afterwards. Entries carry ids and error kinds only, never workout content.
public enum ForgeLog {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.nicholai.forge"
    /// Sending and applying changes between devices.
    public static let sync = Logger(subsystem: subsystem, category: "sync")
    /// Saving to the database and to the files beside it (the open workout, the sync setup, the Watch's routines).
    public static let store = Logger(subsystem: subsystem, category: "store")

    /// An error's kind without its message, which can quote names, titles or notes: the type, and the case or the
    /// domain and code where there is one.
    public static func kind(_ error: Error) -> String {
        if let forge = error as? ForgeError {
            switch forge {
            case .notFound: return "ForgeError.notFound"
            case .exerciseHasHistory: return "ForgeError.exerciseHasHistory"
            case .invalid: return "ForgeError.invalid"
            }
        }
        let ns = error as NSError
        return "\(type(of: error)) \(ns.domain) \(ns.code)"
    }
}
