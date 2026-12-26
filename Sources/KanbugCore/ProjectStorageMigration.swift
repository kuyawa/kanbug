import Foundation

public struct ProjectDirectoryMigration: Hashable, Sendable {
    public let projectUUID: String
    public let projectName: String
    public let fromDirectoryName: String
    public let toDirectoryName: String
}

public enum KanbugProjectStorage {
    /// Renames databases still stored in the old bare-UUID directories to the
    /// readable name-uuid8 layout. No database contents or folder references
    /// are changed.
    @discardableResult
    public static func migrateLegacyDirectoryNames() throws -> [ProjectDirectoryMigration] {
        let fileManager = FileManager.default
        let records = KanbugCatalog.records()
        var plans: [ProjectDirectoryMigration] = []

        for record in records {
            let fromURL = record.databaseURL.deletingLastPathComponent()
            guard fromURL.lastPathComponent.caseInsensitiveCompare(record.meta.uuid) == .orderedSame else {
                continue
            }
            let toURL = KanbugProject.projectDirectoryURL(
                projectName: record.meta.name,
                uuid: record.meta.uuid
            )
            guard fromURL.standardizedFileURL != toURL.standardizedFileURL else { continue }
            guard !fileManager.fileExists(atPath: toURL.path) else {
                throw KanbugError.invalidInput(
                    "Cannot migrate \(record.meta.name): \(toURL.lastPathComponent) already exists."
                )
            }
            plans.append(
                ProjectDirectoryMigration(
                    projectUUID: record.meta.uuid,
                    projectName: record.meta.name,
                    fromDirectoryName: fromURL.lastPathComponent,
                    toDirectoryName: toURL.lastPathComponent
                )
            )
        }

        var completed: [ProjectDirectoryMigration] = []
        do {
            for plan in plans {
                let fromURL = KanbugProject.projectsDirectoryURL
                    .appendingPathComponent(plan.fromDirectoryName, isDirectory: true)
                let toURL = KanbugProject.projectsDirectoryURL
                    .appendingPathComponent(plan.toDirectoryName, isDirectory: true)
                try fileManager.moveItem(at: fromURL, to: toURL)
                completed.append(plan)
            }
        } catch {
            for plan in completed.reversed() {
                let fromURL = KanbugProject.projectsDirectoryURL
                    .appendingPathComponent(plan.toDirectoryName, isDirectory: true)
                let toURL = KanbugProject.projectsDirectoryURL
                    .appendingPathComponent(plan.fromDirectoryName, isDirectory: true)
                try? fileManager.moveItem(at: fromURL, to: toURL)
            }
            throw error
        }

        if !completed.isEmpty {
            _ = KanbugNotification.postProjectListChanged()
        }
        return completed
    }

    /// Removes a dangling project's database directory after the human has
    /// confirmed that the source folder is gone. Removing the directory also
    /// removes its sidebar item on the next scan. Active project databases are
    /// never deleted through this path.
    @discardableResult
    public static func deleteDanglingProject(databaseURL: URL) throws -> ProjectMeta {
        let record = try KanbugCatalog.record(at: databaseURL)
        guard !record.projectPathExists else {
            throw KanbugError.invalidInput(
                "The project folder still exists at \(record.meta.projectPath ?? "(none)"). Refusing to delete an active project database."
            )
        }

        let directoryURL = databaseURL.deletingLastPathComponent()
        guard
            databaseURL.lastPathComponent == KanbugProject.databaseFileName,
            KanbugProject.comparisonPath(for: directoryURL.deletingLastPathComponent().path)
                == KanbugProject.comparisonPath(for: KanbugProject.projectsDirectoryURL.path)
        else {
            throw KanbugError.invalidInput(
                "Refusing to delete a database that is not a direct child of Kanbug's Projects folder."
            )
        }

        try FileManager.default.removeItem(at: directoryURL)
        _ = KanbugNotification.postProjectListChanged()
        return record.meta
    }
}
