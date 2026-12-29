import Foundation

/// Where the optional playlist tending server is. It holds a token, so it lives in its own file (mode 600) next to the database.
public struct TendingConfig: Codable, Sendable, Equatable {
    public var url: URL
    public var token: String
    /// Sent as the Host header, for a server reached by IP address; nil for a normal address.
    public var hostHeader: String?

    public init(url: URL, token: String, hostHeader: String? = nil) { self.url = url; self.token = token; self.hostHeader = hostHeader }

    public static func file(besideDatabaseAt path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).deletingLastPathComponent).appendingPathComponent("tending.json")
    }

    public static func load(besideDatabaseAt path: String) -> TendingConfig? {
        try? JSONDecoder().decode(TendingConfig.self, from: Data(contentsOf: file(besideDatabaseAt: path)))
    }

    public func save(besideDatabaseAt path: String) throws {
        let url = Self.file(besideDatabaseAt: path)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// Removes the saved setup; nothing to remove is not an error.
    public static func delete(besideDatabaseAt path: String) throws {
        do { try FileManager.default.removeItem(at: file(besideDatabaseAt: path)) } catch CocoaError.fileNoSuchFile {
            // Nothing was set up.
        }
    }

    public func client() -> HTTPPlaylistTending { HTTPPlaylistTending(baseURL: url, token: token, hostHeader: hostHeader) }
}
