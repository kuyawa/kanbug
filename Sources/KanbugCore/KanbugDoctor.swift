import Foundation
import SQLite3

public struct KanbugDoctorReport: Codable, Hashable, Sendable {
    public let ok: Bool
    public let project: ProjectMeta
    public let taskCount: Int
    public let questionCount: Int
    public let eventCount: Int
    public let integrity: [String]
    public let foreignKeyViolationCount: Int
    public let issues: [String]

    public init(
        ok: Bool,
        project: ProjectMeta,
        taskCount: Int,
        questionCount: Int,
        eventCount: Int,
        integrity: [String],
        foreignKeyViolationCount: Int,
        issues: [String]
    ) {
        self.ok = ok
        self.project = project
        self.taskCount = taskCount
        self.questionCount = questionCount
        self.eventCount = eventCount
        self.integrity = integrity
        self.foreignKeyViolationCount = foreignKeyViolationCount
        self.issues = issues
    }
}

public enum KanbugDoctor {
    public static func check(projectURL: URL) throws -> KanbugDoctorReport {
        guard let record = KanbugCatalog.record(forProjectURL: projectURL) else {
            throw KanbugError.notFound(
                "No Kanbug project is registered for \(projectURL.path). Use `kanbug projects` to list projects."
            )
        }
        return try check(databaseURL: record.databaseURL)
    }

    public static func check(databaseURL: URL) throws -> KanbugDoctorReport {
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

            var integrity: [String] = []
            let integrityStatement = try connection.prepare("PRAGMA integrity_check")
            while try integrityStatement.step() {
                integrity.append(integrityStatement.string(0))
            }

            let foreignKeyStatement = try connection.prepare("PRAGMA foreign_key_check")
            var foreignKeyCount = 0
            while try foreignKeyStatement.step() {
                foreignKeyCount += 1
            }

            var issues: [String] = []

            try collectIssues(
                connection,
                sql: """
                    SELECT id FROM tasks t
                    WHERE t.status = 'needs_you'
                      AND NOT EXISTS (
                          SELECT 1 FROM questions q
                          WHERE q.task_id = t.id AND q.blocking = 1 AND q.withdrawn_at IS NULL
                            AND NOT EXISTS (SELECT 1 FROM answers a WHERE a.question_id = q.id)
                      )
                    ORDER BY id
                    """,
                prefix: "\(meta.keyPrefix)-",
                message: { "\($0) is in NEEDS YOU but has no open blocking question." },
                into: &issues
            )
            try collectIssues(
                connection,
                sql: """
                    SELECT t.id FROM tasks t
                    WHERE t.status <> 'needs_you'
                      AND EXISTS (
                          SELECT 1 FROM questions q
                          WHERE q.task_id = t.id AND q.blocking = 1 AND q.withdrawn_at IS NULL
                            AND NOT EXISTS (SELECT 1 FROM answers a WHERE a.question_id = q.id)
                      )
                    ORDER BY t.id
                    """,
                prefix: "\(meta.keyPrefix)-",
                message: { "\($0) has an open blocking question but is not in NEEDS YOU." },
                into: &issues
            )
            try collectIssues(
                connection,
                sql: "SELECT id FROM tasks WHERE (status = 'done') <> (completed_at IS NOT NULL) ORDER BY id",
                prefix: "\(meta.keyPrefix)-",
                message: { "\($0) has completed_at inconsistent with its done status." },
                into: &issues
            )
            try collectIssues(
                connection,
                sql: """
                    SELECT q.id FROM questions q
                    JOIN answers a ON a.question_id = q.id
                    WHERE q.withdrawn_at IS NOT NULL
                    ORDER BY q.id
                    """,
                prefix: "Q-",
                message: { "\($0) is both answered and withdrawn." },
                into: &issues
            )

            let taskCount = try connection.scalarInt("SELECT count(*) FROM tasks")
            let questionCount = try connection.scalarInt("SELECT count(*) FROM questions")
            let eventCount = try connection.scalarInt("SELECT count(*) FROM events")

            let ok = integrity == ["ok"] && foreignKeyCount == 0 && issues.isEmpty
            return KanbugDoctorReport(
                ok: ok,
                project: meta,
                taskCount: taskCount,
                questionCount: questionCount,
                eventCount: eventCount,
                integrity: integrity,
                foreignKeyViolationCount: foreignKeyCount,
                issues: issues
            )
        }
    }

    private static func collectIssues(
        _ connection: SQLiteConnection,
        sql: String,
        prefix: String,
        message: (String) -> String,
        into issues: inout [String]
    ) throws {
        let statement = try connection.prepare(sql)
        while try statement.step() {
            let identifier = "\(prefix)\(statement.int(0))"
            issues.append(message(identifier))
        }
    }
}
