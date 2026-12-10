import Foundation
import GRDB

/// A Forge database: exercises, routines, workouts and the op log.
public final class Forge: Sendable {
    /// A pool for a file (reads run alongside a write, so the app's background reload never holds up a tap's save),
    /// a queue in memory.
    public let db: any DatabaseWriter
    public let device: String
    /// Wall-clock milliseconds; replaceable so tests can give each device its own (possibly skewed) clock.
    let clock: @Sendable () -> Int64

    init(db: any DatabaseWriter, device: String, clock: @escaping @Sendable () -> Int64 = Forge.nowMillis) throws {
        try Schema.migrator().migrate(db)
        // A database is one device for sync purposes, however many processes open it (the Mac app and the CLI share a file).
        if let stored = try db.read({ try String.fetchOne($0, sql: "SELECT value FROM meta WHERE key = 'device'") }) {
            self.device = stored
        } else {
            try db.write { try $0.execute(sql: "INSERT INTO meta (key, value) VALUES ('device', ?)", arguments: [device]) }
            self.device = device
        }
        self.db = db
        self.clock = clock
    }

    public static func open(path: String, device: String, clock: @escaping @Sendable () -> Int64 = Forge.nowMillis) throws -> Forge {
        let dir = (path as NSString).deletingLastPathComponent
        if !dir.isEmpty { try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true) }
        var config = Configuration()
        config.foreignKeysEnabled = true
        config.busyMode = .timeout(10)      // another process (the app, the CLI, the hub) may be mid-write
        config.prepareDatabase { db in
            if !db.configuration.readonly, try String.fetchOne(db, sql: "PRAGMA journal_mode") != "wal" {
                try db.execute(sql: "PRAGMA journal_mode = WAL")
            }
        }
        // Processes opening a new file at the same moment (the app, the CLI, the hub) otherwise race: switching to WAL
        // fails with "database is locked", and two migrations both create the first tables. Opening one at a time fixes both.
        let lockPath = path + ".lock"
        let lockFile = Darwin.open(lockPath, O_CREAT | O_RDWR, 0o644)
        guard lockFile >= 0 else { throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: lockPath]) }
        defer { close(lockFile) }   // closing releases the lock
        flock(lockFile, LOCK_EX)
        let pool = try DatabasePool(path: path, configuration: config)
        return try Forge(db: pool, device: device, clock: clock)
    }

    public static func inMemory(device: String = "test", clock: @escaping @Sendable () -> Int64 = Forge.nowMillis) throws -> Forge {
        var config = Configuration()
        config.foreignKeysEnabled = true
        return try Forge(db: try DatabaseQueue(configuration: config), device: device, clock: clock)
    }

    public static func nowMillis() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
}

extension Forge {
    /// Changes whenever a different connection (another process, such as the `forge` CLI) commits to the file; own writes don't change it.
    public func dataVersion() throws -> Int {
        // data_version is per connection; asked on the one that writes, so a pool's changing readers can't make it jump.
        try db.writeWithoutTransaction { try Int.fetchOne($0, sql: "PRAGMA data_version") ?? 0 }
    }
}
