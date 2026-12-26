import Foundation

enum KanbugSchema {
    static let currentVersion = 1

    static let schemaSQL = """
    CREATE TABLE meta (
        key TEXT PRIMARY KEY NOT NULL,
        value TEXT NOT NULL
    ) WITHOUT ROWID;

    CREATE TABLE tasks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL CHECK (kind IN ('bug', 'feature', 'chore')),
        title TEXT NOT NULL CHECK (length(trim(title)) > 0),
        status TEXT NOT NULL CHECK (status IN ('todo', 'working', 'needs_you', 'error', 'done', 'deferred')),
        release TEXT CHECK (release IS NULL OR release IN ('v1', 'v2')),
        priority TEXT NOT NULL DEFAULT 'normal' CHECK (priority IN ('critical', 'high', 'normal', 'low')),
        body TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        completed_at TEXT
    );

    CREATE INDEX idx_tasks_status ON tasks(status);

    CREATE TABLE questions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
        prompt TEXT NOT NULL CHECK (length(trim(prompt)) > 0),
        blocking INTEGER NOT NULL DEFAULT 0 CHECK (blocking IN (0, 1)),
        created_at TEXT NOT NULL,
        withdrawn_at TEXT
    );

    CREATE INDEX idx_questions_task ON questions(task_id);

    CREATE TABLE answers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        question_id INTEGER NOT NULL UNIQUE REFERENCES questions(id) ON DELETE CASCADE,
        body TEXT NOT NULL CHECK (length(trim(body)) > 0),
        author TEXT NOT NULL CHECK (length(trim(author)) > 0),
        created_at TEXT NOT NULL
    );

    CREATE TABLE events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
        type TEXT NOT NULL,
        message TEXT NOT NULL,
        data_json TEXT NOT NULL DEFAULT '{}',
        actor TEXT NOT NULL,
        created_at TEXT NOT NULL
    );

    CREATE INDEX idx_events_task ON events(task_id, id);
    """

    static func readVersion(_ connection: SQLiteConnection) throws -> Int {
        try connection.scalarInt("PRAGMA user_version")
    }

    static func validateVersion(_ connection: SQLiteConnection) throws {
        let version = try readVersion(connection)
        guard version == currentVersion else {
            throw KanbugError.unsupportedSchema(found: version, supported: currentVersion)
        }
    }

    static func install(_ connection: SQLiteConnection, meta: ProjectMeta) throws {
        try connection.execute("BEGIN IMMEDIATE")
        do {
            try connection.execute(schemaSQL)
            try connection.execute("PRAGMA user_version = \(currentVersion)")
            try insertMeta(meta, into: connection)
            try connection.execute("COMMIT")
        } catch {
            try? connection.execute("ROLLBACK")
            throw error
        }
    }

    static func insertMeta(_ meta: ProjectMeta, into connection: SQLiteConnection) throws {
        var entries: [(String, String)] = [
            ("project_uuid", meta.uuid),
            ("project_name", meta.name),
            ("key_prefix", meta.keyPrefix),
            ("created_at", meta.createdAt)
        ]
        if let projectPath = meta.projectPath {
            entries.append(("project_path", projectPath))
        }
        for (key, value) in entries {
            let statement = try connection.prepare("INSERT INTO meta (key, value) VALUES (?, ?)")
            try statement.bind(key, at: 1)
            try statement.bind(value, at: 2)
            try statement.step()
        }
    }

    static func readMeta(_ connection: SQLiteConnection) throws -> ProjectMeta {
        var values: [String: String] = [:]
        let statement = try connection.prepare("SELECT key, value FROM meta")
        while try statement.step() {
            values[statement.string(0)] = statement.string(1)
        }
        guard
            let uuid = values["project_uuid"], !uuid.isEmpty,
            let name = values["project_name"], !name.isEmpty,
            let prefix = values["key_prefix"], !prefix.isEmpty,
            let createdAt = values["created_at"], !createdAt.isEmpty
        else {
            throw KanbugError.database("Database metadata is incomplete.")
        }
        let projectPath = values["project_path"].flatMap { $0.isEmpty ? nil : $0 }
        return ProjectMeta(
            uuid: uuid,
            name: name,
            keyPrefix: prefix,
            createdAt: createdAt,
            projectPath: projectPath
        )
    }

    static func hasUserTables(_ connection: SQLiteConnection) throws -> Bool {
        let statement = try connection.prepare(
            "SELECT count(*) FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
        )
        guard try statement.step() else { return false }
        return statement.int(0) > 0
    }
}
