import Foundation
import SQLite3

public struct KanbugProjectRecord: Codable, Hashable, Sendable {
    public let meta: ProjectMeta
    public let databasePath: String
    public let projectPathExists: Bool

    public init(meta: ProjectMeta, databasePath: String, projectPathExists: Bool) {
        self.meta = meta
        self.databasePath = databasePath
        self.projectPathExists = projectPathExists
    }

    public var databaseURL: URL {
        URL(fileURLWithPath: databasePath, isDirectory: false)
    }

    public var projectFolderURL: URL? {
        meta.projectPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}

/// Read-only project lookup over the databases that the app discovers in
/// Application Support. There is no separate index to keep in sync.
public enum KanbugCatalog {
    public static func record(at databaseURL: URL) throws -> KanbugProjectRecord {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            throw KanbugError.missingDatabase(databaseURL.path)
        }

        let connection = try SQLiteConnection(
            path: databaseURL.path,
            flags: SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        )
        try connection.execute("PRAGMA foreign_keys = ON")

        return try connection.readTransaction {
            try KanbugSchema.validateVersion(connection)
            let meta = try KanbugSchema.readMeta(connection)
            return KanbugProjectRecord(
                meta: meta,
                databasePath: databaseURL.path,
                projectPathExists: projectPathExists(meta.projectPath)
            )
        }
    }

    public static func records() -> [KanbugProjectRecord] {
        KanbugProject.discoveredDatabaseURLs().compactMap { try? record(at: $0) }
    }

    public static func record(forProjectURL projectURL: URL) -> KanbugProjectRecord? {
        let wantedPath = KanbugProject.comparisonPath(for: projectURL.path)
        return records().first {
            guard let projectPath = $0.meta.projectPath else { return false }
            return KanbugProject.comparisonPath(for: projectPath) == wantedPath
        }
    }

    /// Selectors may be a project folder path (even if it has since moved), a
    /// database directory path, a project UUID, or a unique project name.
    public static func records(matching selector: String) -> [KanbugProjectRecord] {
        let trimmed = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let all = records()
        let selectedURL = KanbugProject.standardizedURL(for: trimmed)
        let canonicalPath = KanbugProject.comparisonPath(for: selectedURL.path)

        let pathMatches = all.filter {
            guard let projectPath = $0.meta.projectPath else { return false }
            return KanbugProject.comparisonPath(for: projectPath) == canonicalPath
        }
        if !pathMatches.isEmpty { return pathMatches }

        let directoryMatches = all.filter {
            KanbugProject.comparisonPath(
                for: URL(fileURLWithPath: $0.databasePath).deletingLastPathComponent().path
            ) == KanbugProject.comparisonPath(for: selectedURL.path)
                || KanbugProject.comparisonPath(for: $0.databasePath) == KanbugProject.comparisonPath(for: selectedURL.path)
        }
        if !directoryMatches.isEmpty { return directoryMatches }

        let uuidMatches = all.filter { $0.meta.uuid.caseInsensitiveCompare(trimmed) == .orderedSame }
        if !uuidMatches.isEmpty { return uuidMatches }

        return all.filter { $0.meta.name.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    public static func record(startingAt directory: URL) -> KanbugProjectRecord? {
        let all = records()
        var current = KanbugProject.canonicalURL(for: directory)
        while true {
            if let match = all.first(where: {
                guard let projectPath = $0.meta.projectPath else { return false }
                return KanbugProject.comparisonPath(for: projectPath)
                    == KanbugProject.comparisonPath(for: current.path)
            }) {
                return match
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { return nil }
            current = parent
        }
    }

    public static func projectPathExists(_ path: String?) -> Bool {
        guard let path, !path.isEmpty else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }
}
