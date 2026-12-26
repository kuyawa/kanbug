import Foundation
import SQLite3

public enum KanbugReader {
    public static func read(projectURL: URL) throws -> ProjectSnapshot {
        guard let record = KanbugCatalog.record(forProjectURL: projectURL) else {
            throw KanbugError.notFound(
                "No Kanbug project is registered for \(projectURL.path). Use `kanbug projects` to list projects."
            )
        }
        return try read(databaseURL: record.databaseURL)
    }

    public static func read(databaseURL: URL) throws -> ProjectSnapshot {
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
            let taskRows = try readTaskRows(connection)
            let events = try readEvents(connection)
            let answersByQuestion = try readAnswers(connection)
            let questionsByTask = try readQuestions(connection, answersByQuestion: answersByQuestion)

            let tasks = try taskRows.map { row -> KanbugTask in
                guard let kind = TaskKind(rawValue: row.kind) else {
                    throw KanbugError.database("Task \(row.id) has unknown kind \(row.kind).")
                }
                guard let status = TaskStatus(rawValue: row.status) else {
                    throw KanbugError.database("Task \(row.id) has unknown status \(row.status).")
                }
                guard let priority = Priority(rawValue: row.priority) else {
                    throw KanbugError.database("Task \(row.id) has unknown priority \(row.priority).")
                }
                let release: Release?
                if let rawRelease = row.release {
                    guard let parsedRelease = Release(rawValue: rawRelease) else {
                        throw KanbugError.database("Task \(row.id) has unknown release \(rawRelease).")
                    }
                    release = parsedRelease
                } else {
                    release = nil
                }

                return KanbugTask(
                    id: row.id,
                    key: "\(meta.keyPrefix)-\(row.id)",
                    kind: kind,
                    title: row.title,
                    status: status,
                    release: release,
                    priority: priority,
                    body: row.body,
                    createdAt: row.createdAt,
                    updatedAt: row.updatedAt,
                    completedAt: row.completedAt,
                    questions: questionsByTask[row.id] ?? [],
                    events: events[row.id] ?? []
                )
            }

            return ProjectSnapshot(
                schemaVersion: KanbugSchema.currentVersion,
                meta: meta,
                tasks: tasks
            )
        }
    }

    private struct TaskRow {
        let id: Int
        let kind: String
        let title: String
        let status: String
        let release: String?
        let priority: String
        let body: String
        let createdAt: String
        let updatedAt: String
        let completedAt: String?
    }

    private static func readTaskRows(_ connection: SQLiteConnection) throws -> [TaskRow] {
        let statement = try connection.prepare(
            """
            SELECT id, kind, title, status, release, priority, body, created_at, updated_at, completed_at
            FROM tasks
            ORDER BY id
            """
        )
        var rows: [TaskRow] = []
        while try statement.step() {
            rows.append(
                TaskRow(
                    id: statement.int(0),
                    kind: statement.string(1),
                    title: statement.string(2),
                    status: statement.string(3),
                    release: statement.optionalString(4),
                    priority: statement.string(5),
                    body: statement.string(6),
                    createdAt: statement.string(7),
                    updatedAt: statement.string(8),
                    completedAt: statement.optionalString(9)
                )
            )
        }
        return rows
    }

    private static func readEvents(_ connection: SQLiteConnection) throws -> [Int: [KanbugEvent]] {
        let statement = try connection.prepare(
            """
            SELECT id, task_id, type, message, data_json, actor, created_at
            FROM events
            ORDER BY id
            """
        )
        var grouped: [Int: [KanbugEvent]] = [:]
        while try statement.step() {
            let event = KanbugEvent(
                id: statement.int(0),
                taskID: statement.int(1),
                type: statement.string(2),
                message: statement.string(3),
                dataJSON: statement.string(4),
                actor: statement.string(5),
                createdAt: statement.string(6)
            )
            grouped[event.taskID, default: []].append(event)
        }
        return grouped
    }

    private static func readAnswers(_ connection: SQLiteConnection) throws -> [Int: KanbugAnswer] {
        let statement = try connection.prepare(
            """
            SELECT id, question_id, body, author, created_at
            FROM answers
            ORDER BY id
            """
        )
        var answers: [Int: KanbugAnswer] = [:]
        while try statement.step() {
            let answer = KanbugAnswer(
                id: statement.int(0),
                questionID: statement.int(1),
                body: statement.string(2),
                author: statement.string(3),
                createdAt: statement.string(4)
            )
            answers[answer.questionID] = answer
        }
        return answers
    }

    private static func readQuestions(
        _ connection: SQLiteConnection,
        answersByQuestion: [Int: KanbugAnswer]
    ) throws -> [Int: [KanbugQuestion]] {
        let statement = try connection.prepare(
            """
            SELECT id, task_id, prompt, blocking, created_at, withdrawn_at
            FROM questions
            ORDER BY id
            """
        )
        var grouped: [Int: [KanbugQuestion]] = [:]
        while try statement.step() {
            let id = statement.int(0)
            let question = KanbugQuestion(
                id: id,
                taskID: statement.int(1),
                prompt: statement.string(2),
                blocking: statement.bool(3),
                createdAt: statement.string(4),
                withdrawnAt: statement.optionalString(5),
                answer: answersByQuestion[id]
            )
            grouped[question.taskID, default: []].append(question)
        }
        return grouped
    }
}
