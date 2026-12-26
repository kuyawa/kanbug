import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class SQLiteConnection {
    let handle: OpaquePointer

    init(path: String, flags: Int32) throws {
        var pointer: OpaquePointer?
        let result = sqlite3_open_v2(path, &pointer, flags, nil)
        guard result == SQLITE_OK, let pointer else {
            let message = pointer.map { String(cString: sqlite3_errmsg($0)) } ?? "Unknown SQLite error"
            if let pointer {
                sqlite3_close_v2(pointer)
            }
            throw KanbugError.database("Could not open \(path): \(message)")
        }
        handle = pointer
        sqlite3_busy_timeout(handle, 5_000)
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    var lastInsertRowID: Int {
        Int(sqlite3_last_insert_rowid(handle))
    }

    var changes: Int {
        Int(sqlite3_changes(handle))
    }

    func execute(_ sql: String) throws {
        var errorPointer: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(handle, sql, nil, nil, &errorPointer)
        if result != SQLITE_OK {
            let message = errorPointer.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(handle))
            if let errorPointer {
                sqlite3_free(errorPointer)
            }
            throw KanbugError.database("SQLite error: \(message)")
        }
    }

    func prepare(_ sql: String) throws -> SQLiteStatement {
        try SQLiteStatement(connection: self, sql: sql)
    }

    func scalarInt(_ sql: String) throws -> Int {
        let statement = try prepare(sql)
        guard try statement.step() else { return 0 }
        return statement.int(0)
    }

    /// Keep the WAL and SHM sidecars after the last connection closes. A read-only
    /// sandboxed reader needs those files to already exist and be readable.
    func enablePersistentWAL() throws {
        var enabled: Int32 = 1
        let result = sqlite3_file_control(
            handle,
            "main",
            SQLITE_FCNTL_PERSIST_WAL,
            &enabled
        )
        guard result == SQLITE_OK else {
            throw KanbugError.database(
                "Could not enable persistent WAL: \(String(cString: sqlite3_errmsg(handle)))"
            )
        }
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func readTransaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }
}

final class SQLiteStatement {
    private unowned let connection: SQLiteConnection
    private let handle: OpaquePointer
    private let sql: String

    init(connection: SQLiteConnection, sql: String) throws {
        self.connection = connection
        self.sql = sql
        var pointer: OpaquePointer?
        let result = sqlite3_prepare_v2(connection.handle, sql, -1, &pointer, nil)
        guard result == SQLITE_OK, let pointer else {
            throw KanbugError.database(
                "Could not prepare SQL: \(String(cString: sqlite3_errmsg(connection.handle)))"
            )
        }
        handle = pointer
    }

    deinit {
        sqlite3_finalize(handle)
    }

    @discardableResult
    func step() throws -> Bool {
        let result = sqlite3_step(handle)
        switch result {
        case SQLITE_ROW:
            return true
        case SQLITE_DONE:
            return false
        default:
            throw KanbugError.database(
                "SQLite step failed: \(String(cString: sqlite3_errmsg(connection.handle))). SQL: \(sql)"
            )
        }
    }

    func bind(_ value: String, at index: Int32) throws {
        let result = value.withCString {
            sqlite3_bind_text(handle, index, $0, -1, sqliteTransient)
        }
        try checkBind(result)
    }

    func bindOptional(_ value: String?, at index: Int32) throws {
        if let value {
            try bind(value, at: index)
        } else {
            let result = sqlite3_bind_null(handle, index)
            try checkBind(result)
        }
    }

    func bind(_ value: Int, at index: Int32) throws {
        let result = sqlite3_bind_int64(handle, index, Int64(value))
        try checkBind(result)
    }

    func bind(_ value: Bool, at index: Int32) throws {
        try bind(value ? 1 : 0, at: index)
    }

    private func checkBind(_ result: Int32) throws {
        guard result == SQLITE_OK else {
            throw KanbugError.database(
                "SQLite bind failed: \(String(cString: sqlite3_errmsg(connection.handle)))"
            )
        }
    }

    func string(_ index: Int32) -> String {
        guard let text = sqlite3_column_text(handle, index) else { return "" }
        return String(cString: text)
    }

    func optionalString(_ index: Int32) -> String? {
        guard sqlite3_column_type(handle, index) != SQLITE_NULL else { return nil }
        return string(index)
    }

    func int(_ index: Int32) -> Int {
        Int(sqlite3_column_int64(handle, index))
    }

    func bool(_ index: Int32) -> Bool {
        sqlite3_column_int64(handle, index) != 0
    }
}
