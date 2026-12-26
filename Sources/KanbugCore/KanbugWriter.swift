import Foundation
import SQLite3

public struct KanbugInitialization: Sendable {
    public let created: Bool
    public let meta: ProjectMeta
    public let databasePath: String

    public init(created: Bool, meta: ProjectMeta, databasePath: String) {
        self.created = created
        self.meta = meta
        self.databasePath = databasePath
    }
}

public final class KanbugWriter {
    public let databaseURL: URL
    public let meta: ProjectMeta

    private let connection: SQLiteConnection

    public init(databaseURL: URL) throws {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            throw KanbugError.missingDatabase(databaseURL.path)
        }

        let connection = try SQLiteConnection(
            path: databaseURL.path,
            flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        )
        try connection.execute("PRAGMA foreign_keys = ON")
        try connection.execute("PRAGMA busy_timeout = 5000")
        try KanbugSchema.validateVersion(connection)
        try connection.enablePersistentWAL()
        self.databaseURL = databaseURL
        self.connection = connection
        self.meta = try KanbugSchema.readMeta(connection)
    }

    public convenience init(projectURL: URL) throws {
        guard let record = KanbugCatalog.record(forProjectURL: projectURL) else {
            throw KanbugError.notFound(
                "No Kanbug project is registered for \(projectURL.path). Run `kanbug init --project` first or use `kanbug projects`."
            )
        }
        try self.init(databaseURL: record.databaseURL)
    }

    // MARK: - Initialization

    public static func initialize(
        projectURL: URL,
        name: String? = nil,
        prefix: String? = nil
    ) throws -> KanbugInitialization {
        let projectURL = KanbugProject.canonicalURL(for: projectURL)
        var isDirectory: ObjCBool = false
        guard
            FileManager.default.fileExists(atPath: projectURL.path, isDirectory: &isDirectory),
            isDirectory.boolValue
        else {
            throw KanbugError.invalidInput("Project folder does not exist: \(projectURL.path)")
        }

        if let existing = KanbugCatalog.record(forProjectURL: projectURL) {
            let databaseURL = existing.databaseURL
            let connection = try SQLiteConnection(
                path: databaseURL.path,
                flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
            )
            try connection.execute("PRAGMA foreign_keys = ON")
            let version = try KanbugSchema.readVersion(connection)
            if version == KanbugSchema.currentVersion {
                try connection.enablePersistentWAL()
                let meta = try KanbugSchema.readMeta(connection)
                return KanbugInitialization(created: false, meta: meta, databasePath: databaseURL.path)
            }
            throw KanbugError.unsupportedSchema(found: version, supported: KanbugSchema.currentVersion)
        }

        let uuid = UUID().uuidString.lowercased()
        let meta = try makeMeta(uuid: uuid, name: name, prefix: prefix, projectURL: projectURL)
        let projectDirectory = KanbugProject.projectDirectoryURL(
            projectName: meta.name,
            uuid: uuid
        )

        do {
            try KanbugProject.ensureStorageDirectories()
            guard !FileManager.default.fileExists(atPath: projectDirectory.path) else {
                throw KanbugError.database(
                    "A database directory named \(projectDirectory.lastPathComponent) already exists."
                )
            }
            try FileManager.default.createDirectory(
                at: projectDirectory,
                withIntermediateDirectories: true
            )
        } catch {
            throw KanbugError.database(
                "Could not create the project's Application Support directory: \(error.localizedDescription)"
            )
        }

        let databaseURL = projectDirectory.appendingPathComponent(
            KanbugProject.databaseFileName,
            isDirectory: false
        )
        let connection = try SQLiteConnection(
            path: databaseURL.path,
            flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        )
        try configureForInitialization(connection)
        try KanbugSchema.install(connection, meta: meta)
        KanbugNotification.postProjectListChanged()
        return KanbugInitialization(created: true, meta: meta, databasePath: databaseURL.path)
    }

    private static func configureForInitialization(_ connection: SQLiteConnection) throws {
        try connection.execute("PRAGMA journal_mode = WAL")
        try connection.execute("PRAGMA synchronous = NORMAL")
        try connection.execute("PRAGMA foreign_keys = ON")
        try connection.execute("PRAGMA busy_timeout = 5000")
        try connection.enablePersistentWAL()
    }

    private static func makeMeta(
        uuid: String,
        name: String?,
        prefix: String?,
        projectURL: URL
    ) throws -> ProjectMeta {
        let fallbackName = projectURL.lastPathComponent.isEmpty ? "Untitled" : projectURL.lastPathComponent
        let projectName = (name ?? fallbackName).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !projectName.isEmpty else {
            throw KanbugError.invalidInput("Project name cannot be empty.")
        }
        let keyPrefix = try normalizePrefix(prefix ?? defaultPrefix(for: projectName))
        return ProjectMeta(
            uuid: uuid,
            name: projectName,
            keyPrefix: keyPrefix,
            createdAt: KanbugTime.now(),
            projectPath: projectURL.path
        )
    }

    private static func normalizePrefix(_ raw: String) throws -> String {
        let prefix = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        guard
            (1...6).contains(prefix.count),
            prefix.unicodeScalars.allSatisfy({ allowed.contains($0) })
        else {
            throw KanbugError.invalidInput("Task key prefix must be 1–6 uppercase ASCII letters or digits.")
        }
        return prefix
    }

    private static func defaultPrefix(for name: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        var prefix = ""
        for scalar in name.uppercased().unicodeScalars where allowed.contains(scalar) {
            prefix.unicodeScalars.append(scalar)
            if prefix.count == 4 { break }
        }
        return prefix.isEmpty ? "KAN" : prefix
    }

    // MARK: - Mutations

    @discardableResult
    public func addTask(_ newTask: NewTask) throws -> Int {
        let title = newTask.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw KanbugError.invalidInput("Task title cannot be empty.")
        }
        guard newTask.status != .needsYou else {
            throw KanbugError.invalidInput(
                "A task cannot be created in needs_you. Create it in todo or working, then add a blocking question."
            )
        }

        let taskID = try connection.transaction {
            let now = KanbugTime.now()
            let completedAt = newTask.status == .done ? now : nil
            let statement = try connection.prepare(
                """
                INSERT INTO tasks
                    (kind, title, status, release, priority, body, created_at, updated_at, completed_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """
            )
            try statement.bind(newTask.kind.rawValue, at: 1)
            try statement.bind(title, at: 2)
            try statement.bind(newTask.status.rawValue, at: 3)
            try statement.bindOptional(newTask.release?.rawValue, at: 4)
            try statement.bind(newTask.priority.rawValue, at: 5)
            try statement.bind(newTask.body, at: 6)
            try statement.bind(now, at: 7)
            try statement.bind(now, at: 8)
            try statement.bindOptional(completedAt, at: 9)
            try statement.step()

            let id = connection.lastInsertRowID
            try insertEvent(
                taskID: id,
                type: "task.created",
                message: "Created as \(newTask.status.columnTitle)",
                dataJSON: jsonString([
                    "status": newTask.status.rawValue,
                    "kind": newTask.kind.rawValue
                ]),
                actor: newTask.actor,
                at: now
            )
            return id
        }
        notifyChange()
        return taskID
    }

    /// Relinks a project to its renamed or moved source folder and updates its
    /// display name. The storage directory follows the name as slug-uuid8.
    /// The caller must have the human's confirmation before using this.
    @discardableResult
    public static func relocateProject(
        databaseURL: URL,
        to newProjectURL: URL,
        name requestedName: String? = nil
    ) throws -> ProjectMeta {
        let record = try KanbugCatalog.record(at: databaseURL)
        let oldMeta = record.meta
        let canonicalURL = KanbugProject.canonicalURL(for: newProjectURL)
        var isDirectory: ObjCBool = false
        guard
            FileManager.default.fileExists(atPath: canonicalURL.path, isDirectory: &isDirectory),
            isDirectory.boolValue
        else {
            throw KanbugError.invalidInput("Project folder does not exist: \(canonicalURL.path)")
        }

        let trimmedName = requestedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedName, trimmedName.isEmpty {
            throw KanbugError.invalidInput("Project name cannot be empty.")
        }
        let newName = trimmedName ?? oldMeta.name
        let newPath = canonicalURL.path
        if let conflict = KanbugCatalog.records().first(where: {
            guard $0.meta.uuid != oldMeta.uuid, let projectPath = $0.meta.projectPath else { return false }
            return KanbugProject.comparisonPath(for: projectPath)
                == KanbugProject.comparisonPath(for: newPath)
        }) {
            throw KanbugError.invalidInput(
                "Project folder \(newPath) is already registered to \(conflict.meta.name) (\(conflict.meta.uuid))."
            )
        }

        let oldDirectory = databaseURL.deletingLastPathComponent().standardizedFileURL
        let newDirectory = KanbugProject.projectDirectoryURL(
            projectName: newName,
            uuid: oldMeta.uuid
        ).standardizedFileURL
        let samePath = oldMeta.projectPath.map {
            KanbugProject.comparisonPath(for: $0) == KanbugProject.comparisonPath(for: newPath)
        } ?? false

        if samePath, newName == oldMeta.name, oldDirectory == newDirectory {
            return oldMeta
        }

        if oldDirectory != newDirectory,
           FileManager.default.fileExists(atPath: newDirectory.path) {
            throw KanbugError.invalidInput(
                "A different database folder already exists at \(newDirectory.path)."
            )
        }

        var didMoveDirectory = false
        if oldDirectory != newDirectory {
            try FileManager.default.moveItem(at: oldDirectory, to: newDirectory)
            didMoveDirectory = true
        }

        do {
            let writer = try KanbugWriter(
                databaseURL: newDirectory.appendingPathComponent(
                    KanbugProject.databaseFileName,
                    isDirectory: false
                )
            )
            try writer.connection.transaction {
                try writer.setMetaValue(newName, forKey: "project_name")
                try writer.setMetaValue(newPath, forKey: "project_path")
            }
            _ = KanbugNotification.post(projectUUID: oldMeta.uuid)
            _ = KanbugNotification.postProjectListChanged()

            return ProjectMeta(
                uuid: oldMeta.uuid,
                name: newName,
                keyPrefix: oldMeta.keyPrefix,
                createdAt: oldMeta.createdAt,
                projectPath: newPath
            )
        } catch {
            if didMoveDirectory {
                try? FileManager.default.moveItem(at: newDirectory, to: oldDirectory)
            }
            throw error
        }
    }

    private func setMetaValue(_ value: String, forKey key: String) throws {
        let update = try connection.prepare("UPDATE meta SET value = ? WHERE key = ?")
        try update.bind(value, at: 1)
        try update.bind(key, at: 2)
        try update.step()

        if connection.changes == 0 {
            let insert = try connection.prepare("INSERT INTO meta (key, value) VALUES (?, ?)")
            try insert.bind(key, at: 1)
            try insert.bind(value, at: 2)
            try insert.step()
        }
    }

    public func moveTask(identifier: String, to target: TaskStatus, actor: String) throws {
        let id = try resolveTaskID(identifier)
        try connection.transaction {
            let current = try requireTask(id)
            guard target != .needsYou else {
                throw KanbugError.invalidTransition(
                    "Use `kanbug ask \(key(for: id)) <question> --blocking` to move a task to NEEDS YOU."
                )
            }
            guard current.status != target else {
                throw KanbugError.invalidTransition("\(key(for: id)) is already \(target.rawValue).")
            }
            guard allowedTargets(from: current.status).contains(target) else {
                if current.status == .needsYou {
                    throw KanbugError.invalidTransition(
                        "\(key(for: id)) is waiting for a human. Answer or withdraw its blocking question(s) first."
                    )
                }
                throw KanbugError.invalidTransition(
                    "Cannot move \(key(for: id)) from \(current.status.rawValue) to \(target.rawValue)."
                )
            }

            let now = KanbugTime.now()
            let completedAt = target == .done ? now : nil
            try setStatus(
                taskID: id,
                from: current.status,
                to: target,
                completedAt: completedAt,
                now: now,
                actor: actor,
                reason: nil
            )
        }
        notifyChange()
    }

    public func noteTask(id identifier: String, text: String, kind: NoteKind, actor: String) throws {
        let id = try resolveTaskID(identifier)
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else {
            throw KanbugError.invalidInput("Note text cannot be empty.")
        }

        try connection.transaction {
            _ = try requireTask(id)
            let now = KanbugTime.now()
            try insertEvent(
                taskID: id,
                type: kind == .error ? "task.error" : "task.note",
                message: message,
                dataJSON: "{}",
                actor: actor,
                at: now
            )
            try touchTask(id, at: now)
        }
        notifyChange()
    }

    @discardableResult
    public func askQuestion(
        task identifier: String,
        prompt: String,
        blocking: Bool,
        actor: String
    ) throws -> Int {
        let taskID = try resolveTaskID(identifier)
        let prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            throw KanbugError.invalidInput("Question text cannot be empty.")
        }

        let questionID = try connection.transaction {
            let current = try requireTask(taskID)
            if blocking, current.status == .done || current.status == .deferred {
                throw KanbugError.invalidTransition(
                    "A blocking question cannot be added to a \(current.status.rawValue) task. Reopen it first with `kanbug move \(key(for: taskID)) working`."
                )
            }

            let now = KanbugTime.now()
            let questionStatement = try connection.prepare(
                """
                INSERT INTO questions (task_id, prompt, blocking, created_at, withdrawn_at)
                VALUES (?, ?, ?, ?, NULL)
                """
            )
            try questionStatement.bind(taskID, at: 1)
            try questionStatement.bind(prompt, at: 2)
            try questionStatement.bind(blocking, at: 3)
            try questionStatement.bind(now, at: 4)
            try questionStatement.step()
            let questionID = connection.lastInsertRowID
            let questionKey = "Q-\(questionID)"

            try insertEvent(
                taskID: taskID,
                type: "question.asked",
                message: "\(questionKey)\(blocking ? " · blocking" : ""): \(prompt)",
                dataJSON: jsonString([
                    "question_id": questionID,
                    "blocking": blocking
                ]),
                actor: actor,
                at: now
            )

            if blocking, current.status != .needsYou {
                try setStatus(
                    taskID: taskID,
                    from: current.status,
                    to: .needsYou,
                    completedAt: nil,
                    now: now,
                    actor: actor,
                    reason: "Blocking question \(questionKey)"
                )
            } else {
                try touchTask(taskID, at: now)
            }
            return questionID
        }
        notifyChange()
        return questionID
    }

    @discardableResult
    public func answerQuestion(question identifier: String, text: String, actor: String) throws -> Int {
        let questionID = try resolveQuestionID(identifier)
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else {
            throw KanbugError.invalidInput("Answer text cannot be empty.")
        }

        let taskID = try connection.transaction {
            let question = try requireQuestion(questionID)
            if question.withdrawnAt != nil {
                throw KanbugError.invalidTransition("Q-\(questionID) was withdrawn and cannot be answered.")
            }
            if try answerExists(for: questionID) {
                throw KanbugError.invalidInput("Q-\(questionID) already has an answer.")
            }

            let now = KanbugTime.now()
            let statement = try connection.prepare(
                "INSERT INTO answers (question_id, body, author, created_at) VALUES (?, ?, ?, ?)"
            )
            try statement.bind(questionID, at: 1)
            try statement.bind(body, at: 2)
            try statement.bind(actor, at: 3)
            try statement.bind(now, at: 4)
            try statement.step()

            try insertEvent(
                taskID: question.taskID,
                type: "question.answered",
                message: "Q-\(questionID) answered by \(actor)",
                dataJSON: jsonString(["question_id": questionID]),
                actor: actor,
                at: now
            )
            try touchTask(question.taskID, at: now)
            let current = try requireTask(question.taskID)
            if question.blocking, current.status == .needsYou {
                try resolveWaitingTaskIfPossible(question.taskID, now: now, actor: actor)
            }
            return question.taskID
        }
        notifyChange()
        return taskID
    }

    public func withdrawQuestion(question identifier: String, actor: String) throws {
        let questionID = try resolveQuestionID(identifier)

        try connection.transaction {
            let question = try requireQuestion(questionID)
            if question.withdrawnAt != nil {
                throw KanbugError.invalidTransition("Q-\(questionID) is already withdrawn.")
            }
            if try answerExists(for: questionID) {
                throw KanbugError.invalidTransition("Q-\(questionID) already has an answer and cannot be withdrawn.")
            }

            let now = KanbugTime.now()
            let statement = try connection.prepare(
                "UPDATE questions SET withdrawn_at = ? WHERE id = ?"
            )
            try statement.bind(now, at: 1)
            try statement.bind(questionID, at: 2)
            try statement.step()

            try insertEvent(
                taskID: question.taskID,
                type: "question.withdrawn",
                message: "Q-\(questionID) withdrawn",
                dataJSON: jsonString(["question_id": questionID]),
                actor: actor,
                at: now
            )
            try touchTask(question.taskID, at: now)
            let current = try requireTask(question.taskID)
            if question.blocking, current.status == .needsYou {
                try resolveWaitingTaskIfPossible(question.taskID, now: now, actor: actor)
            }
        }
        notifyChange()
    }

    // MARK: - Helpers

    private struct TaskStateRow {
        let status: TaskStatus
        let updatedAt: String
    }

    private struct QuestionRow {
        let taskID: Int
        let blocking: Bool
        let withdrawnAt: String?
    }

    private func requireTask(_ id: Int) throws -> TaskStateRow {
        let statement = try connection.prepare("SELECT status, updated_at FROM tasks WHERE id = ?")
        try statement.bind(id, at: 1)
        guard try statement.step() else {
            throw KanbugError.notFound("Task \(key(for: id)) was not found.")
        }
        guard let status = TaskStatus(rawValue: statement.string(0)) else {
            throw KanbugError.database("Task \(id) has an unknown status.")
        }
        return TaskStateRow(status: status, updatedAt: statement.string(1))
    }

    private func requireQuestion(_ id: Int) throws -> QuestionRow {
        let statement = try connection.prepare(
            "SELECT task_id, blocking, withdrawn_at FROM questions WHERE id = ?"
        )
        try statement.bind(id, at: 1)
        guard try statement.step() else {
            throw KanbugError.notFound("Question Q-\(id) was not found.")
        }
        return QuestionRow(
            taskID: statement.int(0),
            blocking: statement.bool(1),
            withdrawnAt: statement.optionalString(2)
        )
    }

    private func answerExists(for questionID: Int) throws -> Bool {
        let statement = try connection.prepare("SELECT count(*) FROM answers WHERE question_id = ?")
        try statement.bind(questionID, at: 1)
        guard try statement.step() else { return false }
        return statement.int(0) > 0
    }

    private func allowedTargets(from status: TaskStatus) -> Set<TaskStatus> {
        switch status {
        case .todo:
            return [.working, .deferred]
        case .working:
            return [.todo, .error, .done, .deferred]
        case .needsYou:
            return []
        case .error:
            return [.todo, .working, .deferred]
        case .done:
            return [.working]
        case .deferred:
            return [.todo]
        }
    }

    private func setStatus(
        taskID: Int,
        from: TaskStatus,
        to: TaskStatus,
        completedAt: String?,
        now: String,
        actor: String,
        reason: String?
    ) throws {
        let statement = try connection.prepare(
            "UPDATE tasks SET status = ?, updated_at = ?, completed_at = ? WHERE id = ?"
        )
        try statement.bind(to.rawValue, at: 1)
        try statement.bind(now, at: 2)
        try statement.bindOptional(completedAt, at: 3)
        try statement.bind(taskID, at: 4)
        try statement.step()

        var data: [String: Any] = ["from": from.rawValue, "to": to.rawValue]
        if let reason {
            data["reason"] = reason
        }
        try insertEvent(
            taskID: taskID,
            type: "task.status_changed",
            message: "\(from.columnTitle) → \(to.columnTitle)",
            dataJSON: jsonString(data),
            actor: actor,
            at: now
        )
    }

    private func touchTask(_ taskID: Int, at timestamp: String) throws {
        let statement = try connection.prepare("UPDATE tasks SET updated_at = ? WHERE id = ?")
        try statement.bind(timestamp, at: 1)
        try statement.bind(taskID, at: 2)
        try statement.step()
    }

    private func resolveWaitingTaskIfPossible(_ taskID: Int, now: String, actor: String) throws {
        guard try openBlockingQuestionCount(for: taskID) == 0 else { return }
        let current = try requireTask(taskID)
        guard current.status == .needsYou else { return }
        try setStatus(
            taskID: taskID,
            from: .needsYou,
            to: .todo,
            completedAt: nil,
            now: now,
            actor: actor,
            reason: "Last blocking question resolved"
        )
    }

    private func openBlockingQuestionCount(for taskID: Int) throws -> Int {
        let statement = try connection.prepare(
            """
            SELECT count(*)
            FROM questions q
            WHERE q.task_id = ?
              AND q.blocking = 1
              AND q.withdrawn_at IS NULL
              AND NOT EXISTS (SELECT 1 FROM answers a WHERE a.question_id = q.id)
            """
        )
        try statement.bind(taskID, at: 1)
        guard try statement.step() else { return 0 }
        return statement.int(0)
    }

    private func insertEvent(
        taskID: Int,
        type: String,
        message: String,
        dataJSON: String,
        actor: String,
        at timestamp: String
    ) throws {
        let statement = try connection.prepare(
            """
            INSERT INTO events (task_id, type, message, data_json, actor, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """
        )
        try statement.bind(taskID, at: 1)
        try statement.bind(type, at: 2)
        try statement.bind(message, at: 3)
        try statement.bind(dataJSON, at: 4)
        try statement.bind(actor, at: 5)
        try statement.bind(timestamp, at: 6)
        try statement.step()
    }

    private func resolveTaskID(_ identifier: String) throws -> Int {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if let numeric = Int(trimmed), numeric > 0 {
            return numeric
        }
        let parts = trimmed.uppercased().split(separator: "-", maxSplits: 1)
        guard
            parts.count == 2,
            String(parts[0]) == meta.keyPrefix,
            let numeric = Int(parts[1]),
            numeric > 0
        else {
            throw KanbugError.invalidInput(
                "Invalid task identifier `\(identifier)`. Use a number or \(meta.keyPrefix)-<number>."
            )
        }
        return numeric
    }

    private func resolveQuestionID(_ identifier: String) throws -> Int {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let numericPart: Substring
        if trimmed.hasPrefix("Q-") {
            numericPart = trimmed.dropFirst(2)
        } else {
            numericPart = Substring(trimmed)
        }
        guard let numeric = Int(numericPart), numeric > 0 else {
            throw KanbugError.invalidInput(
                "Invalid question identifier `\(identifier)`. Use Q-<number>."
            )
        }
        return numeric
    }

    private func key(for taskID: Int) -> String {
        "\(meta.keyPrefix)-\(taskID)"
    }

    private func notifyChange() {
        _ = KanbugNotification.post(projectUUID: meta.uuid)
    }
}

private func jsonString(_ object: [String: Any]) -> String {
    guard
        let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
        let string = String(data: data, encoding: .utf8)
    else {
        return "{}"
    }
    return string
}
